import AppKit
import AVFoundation
import Foundation

struct ChatThread: Identifiable, Hashable, Codable {
    let id: String
    var title: String
    /// Whether the chat has a name of its own, rather than the start of its first message.
    var named: Bool? = nil

    /// The title as a person sees it: a chat named from the start of a prompt can carry a box or a long pair of numbers,
    /// which make a poor title, so they are taken out.
    var label: String { Self.withoutPlaces(title) }

    static func withoutPlaces(_ text: String) -> String {
        var s = text
        let patterns = [
            #"\s*\([^()]*\b(west|south|east|north|lat|lon|latitude|longitude)\b[^()]*\)?"#,
            #"\b(west|south|east|north|lat|lon)\s*[=:]?\s*-?\d{1,3}(\.\d+)?"#,
            #"-?\d{1,3}\.\d{2,}\s*,\s*-?\d{1,3}\.\d{2,}"#,
            #"-?\d{1,3}\.\d{4,}"#,
        ]
        for p in patterns { s = s.replacingOccurrences(of: p, with: "", options: [.regularExpression, .caseInsensitive]) }
        s = s.replacingOccurrences(of: #"\s{2,}"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: " ,;:(").union(.whitespaces))
        return s.isEmpty ? "Chat" : s
    }
}

struct Approval {
    let id: Any
    let message: String
}

enum Media {
    private static let lock = NSLock()
    private static var createdFolders: [URL] = []

    /// Sample a few frames from a video so a model that reads images can see it.
    static func frames(from path: String, count: Int = 6) async -> [String] {
        let asset = AVURLAsset(url: URL(fileURLWithPath: path))
        guard let duration = try? await asset.load(.duration), duration.seconds > 0 else { return [] }
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 1280, height: 1280)
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("astrohunter-frames-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        lock.withLock { createdFolders.append(folder) }
        var out: [String] = []
        for i in 0..<count {
            let time = CMTime(seconds: duration.seconds * (Double(i) + 0.5) / Double(count), preferredTimescale: 600)
            guard let frame = try? await generator.image(at: time).image,
                  let data = NSBitmapImageRep(cgImage: frame).representation(using: .jpeg, properties: [.compressionFactor: 0.8])
            else { continue }
            let file = folder.appendingPathComponent("frame-\(i + 1).jpg")
            if (try? data.write(to: file)) != nil { out.append(file.path) }
        }
        if out.isEmpty { try? FileManager.default.removeItem(at: folder) }
        return out
    }

    /// Remove temporary video-frame directories created during this session.
    static func cleanupTemporaryFrames() {
        lock.lock()
        let folders = createdFolders
        createdFolders.removeAll()
        lock.unlock()
        for folder in folders { try? FileManager.default.removeItem(at: folder) }
    }
}

/// The conversations of the open scope (a project, or the general chat) and the live state of the one on screen.
@MainActor
final class ChatModel: ObservableObject {
    @Published var threads: [ChatThread] = []
    @Published var generalThreads: [ChatThread] = []
    @Published var active: String?
    @Published var items: [ChatItem] = []
    /// The last few chats shown, so going back to one is instant.
    private var shown: [String: [ChatItem]] = [:]
    private var shownOrder: [String] = []
    private func remember(_ id: String, _ list: [ChatItem]) {
        shown[id] = list
        shownOrder.removeAll { $0 == id }
        shownOrder.append(id)
        while shownOrder.count > 8 { shown[shownOrder.removeFirst()] = nil }
    }
    @Published var running = false
    @Published var preparing = false
    @Published var loading = false
    @Published var approval: Approval?
    @Published var draft = ""
    /// A request put in the message box as an example for an app, and the app it is for. The box says so while the text
    /// is unchanged, and the text is cleared on leaving for another chat.
    @Published var example: (about: String, text: String)?
    @Published var attachments: [Attachment] = []
    /// The chats with a run in progress, and the turn each is on.
    @Published private(set) var live: [String: String] = [:]
    /// How much of each chat's context the model has used, from the engine's reports.
    @Published private(set) var usage: [String: (used: Int, window: Int?)] = [:]
    /// Chats whose goal is still being worked on.
    @Published private(set) var goals: Set<String> = []
    /// What each chat's goal asks for, as set, for the bar at the top of a chat whose goal is running.
    @Published private(set) var objectives: [String: String] = [:]
    /// The last AstroHunter tool each chat's agent called, so a run can say which stage it is on.
    @Published private(set) var lastTool: [String: String] = [:]
    /// The furthest stage of a whole search each chat has reached, so going back to cut another slice does not step it back.
    @Published private(set) var furthest: [String: Int] = [:]
    /// The share of the account's usage left, as the engine last reported it.
    @Published var usageLeft: Int?

    lazy var timed: TimedResearch = {
        let timer = TimedResearch()
        timer.request = { [weak self] method, params in
            guard let self, let engine = self.engine else { throw EngineError(message: "The engine is offline.") }
            if let thread = params["threadId"] as? String { try await self.resume(thread) }
            return try await engine.request(method, params)
        }
        timer.turn = { [weak self] in self?.live[$0] }
        timer.announce = { [weak self] id, message in
            if self?.active == id { self?.note(message) }
        }
        timer.folder = { [weak self] id in
            self?.folder(of: id) ?? (UserDefaults.standard.string(forKey: "timedThread") == id ? UserDefaults.standard.string(forKey: "timedProject") : nil)
        }
        return timer
    }()

    var engine: Engine?
    var claude: ClaudeHarness?
    var local: LocalHarness?
    var claudeBinary: () -> String? = { nil }
    var toolsBinary: () -> String = { "" }
    var agentBinary: () -> String = { "" }
    var localBaseURL: () -> String = { "" }
    var pathEnv: () -> String = { "/usr/bin:/bin" }
    var instructions: () -> String = { "" }
    var model: () -> ModelInfo? = { nil }
    var timedInstructions: () -> String = { "" }
    var modelID: () -> String? = { nil }
    var effort: () -> String? = { nil }

    nonisolated static func isClaudeThread(_ id: String) -> Bool { id.hasPrefix("claude-") }
    nonisolated static func isLocalThread(_ id: String) -> Bool { id.hasPrefix("local-") }
    nonisolated static func isExternalThread(_ id: String) -> Bool { isClaudeThread(id) || isLocalThread(id) }
    /// Called for a chat that has no name yet, with the text it began with.
    var onUntitled: ((String, String) -> Void)?
    var onToolFinished: ((String, JSON) -> Void)?

    /// A tool call's arguments, with the folder start_target actually made in place of the one asked for:
    /// a taken name gets a number, and a bare name goes in the projects folder.
    static func withMadeFolder(_ raw: JSON) -> JSON {
        var args = raw["arguments"] as? JSON ?? [:]
        guard raw["tool"] as? String == "start_target",
              let text = ((raw["result"] as? JSON)?["content"] as? [JSON])?.compactMap({ $0["text"] as? String }).first,
              let reply = (try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? JSON,
              let made = reply["project"] as? String else { return args }
        args["project"] = made
        return args
    }
    /// Called when a run in a project ends, with the project's folder and whether the person stopped it.
    var onRunEnded: ((String, String, Bool) -> Void)?
    /// Called with the folder of a project the agent made, in whichever chat.
    var onProjectMade: ((String) -> Void)?
    /// Called with the chat and the project folder when a run writes its summary.
    var onAreaSummarized: ((String, String) -> Void)?
    /// Called when a chat's goal stops being worked on, with the chat and how it ended: complete, paused, blocked,
    /// usageLimited or budgetLimited.
    var onGoalEnded: ((String, String) -> Void)?

    private(set) var project: String?
    private var turn: String?
    /// Chats whose current turn the person stopped. An interrupted turn the person did not stop (the engine moving a
    /// goal on, or a message sent mid-turn) is not written into the record as their stop.
    private var stoppedByPerson: Set<String> = []
    private var resumed: Set<String> = []
    /// Chats started since launch. The engine can take a while to list a new chat, so these are kept until it does.
    private var startedHere: Set<String> = []

    var scope: String { project ?? Paths.general.path }
    var title: String { (threads + generalThreads).first { $0.id == active }?.label ?? "New chat" }

    /// The chats saved for a project folder, open or not, for the sidebar and the project page.
    func chats(in folder: String) -> [ChatThread] { folder == project ? threads : known[folder] ?? [] }

    /// Ask the engine for a closed project's chats, when the person unfolds it in the sidebar.
    func listChats(in folder: String) async {
        guard folder != project, let mine = await list(folder) else { return }
        known[folder] = keepingNew(mine, from: known[folder] ?? [], in: folder)
        remember()
        objectWillChange.send()
    }

    /// The chats of each folder, kept between launches. The engine needs several seconds to list one folder's chats
    /// when there are thousands of Codex sessions on the Mac, so the lists show from here and are refreshed behind.
    private var known: [String: [ChatThread]] = UserDefaults.standard.data(forKey: "chatLists")
        .flatMap { try? JSONDecoder().decode([String: [ChatThread]].self, from: $0) } ?? [:]

    /// Chats moved into a project. The engine lists a chat only once it has a message of its own, and a moved chat is a
    /// copy that has none yet, so it is kept here until the engine lists it.
    private var moved: [String: [ChatThread]] = UserDefaults.standard.data(forKey: "movedChats")
        .flatMap { try? JSONDecoder().decode([String: [ChatThread]].self, from: $0) } ?? [:] {
        didSet { UserDefaults.standard.set(try? JSONEncoder().encode(moved), forKey: "movedChats") }
    }

    /// Every chat AstroHunter has listed, with its folder, for the ⌘K palette.
    var allChats: [(String, ChatThread)] {
        var lists = known
        lists[Paths.general.path] = generalThreads
        if let project { lists[project] = threads }
        return lists.sorted { $0.key < $1.key }.flatMap { folder, list in list.map { (folder, $0) } }
    }

    private var refreshTask: Task<Void, Never>?
    private var pendingDeltas: [String: String] = [:]
    private var pendingReasoningDeltas: [String: String] = [:]
    private var deltaFlushTask: Task<Void, Never>?
    private var lastDeltaFlush: Date = .distantPast
    /// Diagnostic counter incremented each time batched streaming deltas publish to `items`.
    private(set) var deltaPublishCount = 0
    /// Minimum interval between rapid streaming delta publishes (leading edge applies immediately).
    var deltaBatchInterval: TimeInterval = 0.03

    func flushPendingDeltas() {
        deltaFlushTask?.cancel()
        deltaFlushTask = nil
        guard !pendingDeltas.isEmpty || !pendingReasoningDeltas.isEmpty else { return }
        let batch = pendingDeltas
        let rBatch = pendingReasoningDeltas
        pendingDeltas.removeAll(keepingCapacity: true)
        pendingReasoningDeltas.removeAll(keepingCapacity: true)
        for (id, chunk) in batch where !chunk.isEmpty {
            if let i = items.lastIndex(where: { $0.id == id }) {
                items[i].text += chunk
            } else {
                items.append(ChatItem(id: id, kind: .agent, text: chunk))
            }
        }
        for (id, chunk) in rBatch where !chunk.isEmpty {
            if let i = items.lastIndex(where: { $0.id == id }) {
                items[i].result = (items[i].result ?? "") + chunk
            } else {
                var s = ChatItem(id: id, kind: .step, text: "Thinking", icon: "sparkles", state: .running)
                s.tool = "thinking"
                s.result = chunk
                items.append(s)
            }
        }
        lastDeltaFlush = Date()
        deltaPublishCount += 1
    }

    private func enqueueReasoningDelta(itemID: String, delta: String) {
        guard !delta.isEmpty else { return }
        let now = Date()
        if pendingDeltas.isEmpty && pendingReasoningDeltas.isEmpty && now.timeIntervalSince(lastDeltaFlush) >= deltaBatchInterval {
            if let i = items.lastIndex(where: { $0.id == itemID }) {
                items[i].result = (items[i].result ?? "") + delta
            } else {
                var s = ChatItem(id: itemID, kind: .step, text: "Thinking", icon: "sparkles", state: .running)
                s.tool = "thinking"
                s.result = delta
                items.append(s)
            }
            lastDeltaFlush = now
            deltaPublishCount += 1
            return
        }
        pendingReasoningDeltas[itemID, default: ""] += delta
        if deltaFlushTask == nil {
            let delay = max(0.005, deltaBatchInterval - now.timeIntervalSince(lastDeltaFlush))
            deltaFlushTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(delay))
                guard !Task.isCancelled else { return }
                self?.flushPendingDeltas()
            }
        }
    }

    private func enqueueDelta(itemID: String, delta: String) {
        guard !delta.isEmpty else { return }
        let now = Date()
        if pendingDeltas.isEmpty && now.timeIntervalSince(lastDeltaFlush) >= deltaBatchInterval {
            if let i = items.lastIndex(where: { $0.id == itemID }) {
                items[i].text += delta
            } else {
                items.append(ChatItem(id: itemID, kind: .agent, text: delta))
            }
            lastDeltaFlush = now
            deltaPublishCount += 1
            return
        }
        pendingDeltas[itemID, default: ""] += delta
        if deltaFlushTask == nil {
            let delay = max(0.005, deltaBatchInterval - now.timeIntervalSince(lastDeltaFlush))
            deltaFlushTask = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(delay))
                guard !Task.isCancelled else { return }
                self?.flushPendingDeltas()
            }
        }
    }

    func open(project path: String?) async {
        project = path
        newChat()
        generalThreads = known[Paths.general.path] ?? []
        threads = path.flatMap { known[$0] } ?? []
        refreshTask?.cancel()
        refreshTask = Task { @MainActor [weak self] in
            guard let self, !Task.isCancelled else { return }
            await self.refreshThreads()
        }
    }

    func refreshThreads() async {
        guard engine?.ready == true || claude?.ready == true else { return }
        let scope = project
        async let general = list(Paths.general.path)
        async let own = list(scope)
        let (fresh, mine) = await (general, own)
        // A chat that was just started may not be in the engine's list yet, so keep it.
        if let fresh { generalThreads = keepingNew(fresh, from: generalThreads) }
        if let mine, let scope {
            // The person may have moved on while the engine was listing; the answer is still worth keeping.
            if scope == project { threads = keepingNew(mine, from: threads, in: scope) } else { known[scope] = keepingNew(mine, from: known[scope] ?? [], in: scope) }
            // Once the engine lists a moved chat itself, it no longer needs keeping.
            if let kept = moved[scope], kept.contains(where: { t in mine.contains { $0.id == t.id } }) {
                moved[scope] = kept.filter { t in !mine.contains { $0.id == t.id } }
            }
        }
        remember()
    }

    private func remember() {
        known[Paths.general.path] = generalThreads
        if let project { known[project] = threads }
        UserDefaults.standard.set(try? JSONEncoder().encode(known), forKey: "chatLists")
    }

    private func keepingNew(_ fresh: [ChatThread], from old: [ChatThread], in scope: String? = nil) -> [ChatThread] {
        let keep = scope.flatMap { moved[$0] } ?? []
        var seen = Set(fresh.map(\.id))
        let missing = (keep + old).filter { t in
            (t.id == active || startedHere.contains(t.id) || keep.contains { $0.id == t.id }) && seen.insert(t.id).inserted
        }
        return missing + fresh
    }

    /// The chats stored for a folder across all harnesses (Codex, Claude Code, and local server).
    private func list(_ cwd: String?) async -> [ChatThread]? {
        guard let cwd else { return nil }
        var out: [ChatThread] = (claude?.listThreads(cwd: cwd) ?? []) + (local?.listThreads(cwd: cwd) ?? [])
        if let engine, engine.ready, let listed = try? await engine.request("thread/list", ["cwd": cwd, "limit": 40]) {
            // A chat taken back to an earlier message can be listed twice; it is one chat.
            var seen = Set<String>()
            let codexThreads: [ChatThread] = (listed["data"] as? [JSON] ?? []).compactMap { t in
                guard let id = t["id"] as? String, seen.insert(id).inserted else { return nil }
                let name = (t["name"] as? String) ?? ""
                let title = name.isEmpty ? (t["preview"] as? String) ?? "" : name
                let thread = ChatThread(id: id, title: title.isEmpty ? "New chat" : String(title.prefix(80)), named: !name.isEmpty)
                if name.isEmpty, !title.isEmpty { onUntitled?(id, title) }
                return thread
            }
            out += codexThreads
        }
        return out
    }

    /// Give a chat a name by its id, wherever it is listed.
    func setTitle(_ id: String, _ name: String) async {
        guard !name.isEmpty else { return }
        if Self.isClaudeThread(id) {
            claude?.rename(threadID: id, to: name)
        } else if Self.isLocalThread(id) {
            local?.rename(threadID: id, to: name)
        } else if let engine {
            _ = try? await engine.request("thread/name/set", ["threadId": id, "name": name])
        }
        if let i = threads.firstIndex(where: { $0.id == id }) { threads[i].title = name; threads[i].named = true }
        if let i = generalThreads.firstIndex(where: { $0.id == id }) { generalThreads[i].title = name; generalThreads[i].named = true }
        remember()
    }

    /// An example that was never changed or sent does not follow the person into another chat.
    private func dropExample() {
        if let example, draft == example.text { draft = "" }
        example = nil
    }

    func newChat() {
        flushPendingDeltas()
        lastDeltaFlush = .distantPast
        if let previous = active, !items.isEmpty { remember(previous, items) }
        dropExample()
        active = nil
        items = []
        running = false
        loading = false
        attachments = []
    }

    func select(_ thread: ChatThread) async {
        flushPendingDeltas()
        lastDeltaFlush = .distantPast
        if let previous = active, !items.isEmpty { remember(previous, items) }
        dropExample()
        active = thread.id
        if Self.isClaudeThread(thread.id) || Self.isLocalThread(thread.id) {
            if live[thread.id] != nil, let cached = shown[thread.id], !cached.isEmpty {
                items = cached
            } else if Self.isLocalThread(thread.id) {
                items = local?.readItems(threadID: thread.id) ?? shown[thread.id] ?? []
            } else {
                items = claude?.readItems(threadID: thread.id) ?? shown[thread.id] ?? []
            }
            running = live[thread.id] != nil
            turn = live[thread.id]
            loading = false
            return
        }
        guard let engine else { return }
        // A chat opened before shows at once from memory while the engine reads it again.
        items = shown[thread.id] ?? []
        running = live[thread.id] != nil
        turn = live[thread.id]
        loading = items.isEmpty
        defer { if active == thread.id { loading = false } }
        do {
            let turns = try await readTurns(thread.id, engine)
            guard active == thread.id else { return }
            items = Self.items(of: turns) { self.item(from: $0, finished: true) }
            // A goal starts its turns without a message from the person, so show it at the top.
            if let goal = (try? await engine.request("thread/goal/get", ["threadId": thread.id]))?["goal"] as? JSON,
               let objective = goal["objective"] as? String, active == thread.id {
                items.insert(ChatItem(id: "goal-" + thread.id, kind: .note, text: Self.goalNote(objective)), at: 0)
                objectives[thread.id] = objective
                if goal["status"] as? String == "active" { goals.insert(thread.id) }
            }
            loading = false
        } catch {
            guard active == thread.id else { return }
            items = [problem(error.localizedDescription)]
            return
        }
        do {
            try await resume(thread.id)
        } catch where error.localizedDescription.contains("active writer") {
            guard active == thread.id else { return }
            note("This chat is open in another app, such as Codex, so it can be read here but not continued. Close it there, then open it again here.")
        } catch {
            guard active == thread.id else { return }
            items.append(problem(error.localizedDescription))
        }
    }

    /// Older chats come back whole from `thread/read`. Newer ones are stored page by page,
    /// and the engine refuses to return their turns that way, so read those a page at a time.
    /// Read the most recent chats into memory after launch, so the first open of a long one is as quick as going back
    /// to it. Only the engine's own record is read; no model is asked anything.
    func prefetchRecent() async {
        guard let engine else { return }
        for _ in 0..<50 where generalThreads.isEmpty { try? await Task.sleep(for: .milliseconds(200)) }
        for thread in (threads.prefix(1) + generalThreads.prefix(2)) where shown[thread.id] == nil && thread.id != active {
            guard let turns = try? await readTurns(thread.id, engine) else { continue }
            remember(thread.id, Self.items(of: turns) { self.item(from: $0, finished: true) })
        }
    }

    private func readTurns(_ id: String, _ engine: Engine) async throws -> [JSON] {
        do {
            let read = try await engine.request("thread/read", ["threadId": id, "includeTurns": true])
            return (read["thread"] as? JSON)?["turns"] as? [JSON] ?? []
        } catch where error.localizedDescription.contains("paginated") {
            var turns: [JSON] = []
            var cursor: String?
            repeat {
                var params: JSON = ["threadId": id, "itemsView": "full", "sortDirection": "asc", "limit": 100]
                if let cursor { params["cursor"] = cursor }
                let page = try await engine.request("thread/turns/list", params)
                turns += page["data"] as? [JSON] ?? []
                cursor = page["nextCursor"] as? String
            } while cursor != nil
            return turns
        }
    }

    /// The engine has to load a stored chat before it can take another message.
    private func resume(_ id: String) async throws {
        guard let engine, !resumed.contains(id) else { return }
        var settings = threadSettings(["threadId": id])
        if let pinned = timed.model(for: id) {
            settings["model"] = pinned
            // A session works in the project it started in. Resumed anywhere else (the app reopened on another project),
            // the sandbox would not let it write its own records, and it stopped saying so.
            settings["cwd"] = folder(of: id) ?? Paths.general.path
            settings["developerInstructions"] = timedInstructions()
        }
        _ = try await engine.request("thread/resume", settings)
        resumed.insert(id)
    }

    /// The folder a listed chat was started in.
    func folder(of id: String) -> String? { allChats.first { $0.1.id == id }?.0 }

    func rename(_ thread: ChatThread, to name: String) async {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        if Self.isClaudeThread(thread.id) {
            claude?.rename(threadID: thread.id, to: name)
        } else if Self.isLocalThread(thread.id) {
            local?.rename(threadID: thread.id, to: name)
        } else if let engine {
            _ = try? await engine.request("thread/name/set", ["threadId": thread.id, "name": name])
        }
        if let i = threads.firstIndex(of: thread) { threads[i].title = name }
        if let i = generalThreads.firstIndex(of: thread) { generalThreads[i].title = name }
        remember()
    }

    /// A line from AstroHunter itself in the chat, such as the command list. It is not sent to the model.
    func note(_ text: String) {
        items.append(ChatItem(id: UUID().uuidString, kind: .note, text: text))
    }

    /// The usage left in the tighter of the account's two windows.
    static func left(_ limits: JSON) -> Int? {
        let used = ["primary", "secondary"].compactMap { (limits[$0] as? JSON)?["usedPercent"] as? Int }
        return used.max().map { max(0, 100 - $0) }
    }

    /// Every item of the turns read from the engine, each marked with its turn.
    static func items(of turns: [JSON], _ make: (JSON) -> ChatItem?) -> [ChatItem] {
        turns.flatMap { turn -> [ChatItem] in
            let id = turn["id"] as? String
            return (turn["items"] as? [JSON] ?? []).compactMap { raw in
                var item = make(raw)
                item?.turn = id
                return item
            }
        }
    }

    /// Copy the open chat into a new one and open it, whole or up to and including one turn.
    func fork(through turn: String? = nil) async {
        guard let active else { return }
        if Self.isClaudeThread(active) {
            let title = "Copy of " + ((threads + generalThreads).first { $0.id == active }?.title ?? "chat")
            guard let copied = claude?.duplicate(threadID: active, title: title) else {
                note("Could not copy the chat.")
                return
            }
            let copy = ChatThread(id: copied.id, title: copied.title, named: true)
            startedHere.insert(copied.id)
            if project == nil { generalThreads.insert(copy, at: 0) } else { threads.insert(copy, at: 0) }
            remember()
            await select(copy)
            note("This is a copy of the chat. What you do here leaves the original as it was.")
            return
        }
        if Self.isLocalThread(active) {
            let title = "Copy of " + ((threads + generalThreads).first { $0.id == active }?.title ?? "chat")
            guard let copied = local?.duplicate(threadID: active, title: title) else {
                note("Could not copy the chat.")
                return
            }
            let copy = ChatThread(id: copied.id, title: copied.title, named: true)
            startedHere.insert(copied.id)
            if project == nil { generalThreads.insert(copy, at: 0) } else { threads.insert(copy, at: 0) }
            remember()
            await select(copy)
            note("This is a copy of the chat. What you do here leaves the original as it was.")
            return
        }
        guard let engine else { return }
        do {
            var params: JSON = ["threadId": active]
            if let turn { params["lastTurnId"] = turn }
            let forked = try await engine.request("thread/fork", threadSettings(params))
            guard let id = (forked["thread"] as? JSON)?["id"] as? String else { throw EngineError(message: "No copy was made.") }
            let title = "Copy of " + ((threads + generalThreads).first { $0.id == active }?.title ?? "chat")
            let copy = ChatThread(id: id, title: String(title.prefix(80)), named: true)
            startedHere.insert(id)
            resumed.insert(id)
            if project == nil { generalThreads.insert(copy, at: 0) } else { threads.insert(copy, at: 0) }
            remember()
            _ = try? await engine.request("thread/name/set", ["threadId": id, "name": copy.title])
            await select(copy)
            note(turn == nil ? "This is a copy of the chat. What you do here leaves the original as it was."
                             : "This is a copy of the chat up to that message. What you do here leaves the original as it was.")
        } catch {
            note("Could not copy the chat: \(error.localizedDescription)")
        }
    }

    /// Carry a general chat into a project. The engine lists chats by the folder they started in, so the chat is
    /// copied whole into the project's folder, keeps its name, and the general one is archived. Returns the copy.
    func move(_ id: String, into path: String, projectName: String? = nil) async throws -> ChatThread {
        var title = (generalThreads + threads).first { $0.id == id }?.title ?? "Chat"
        // A chat still named after the workflow that began it ("What should I research? 4") is named for what it did.
        if let projectName, ToolGuide.workflows.contains(where: { title == $0.title || title.hasPrefix($0.title + " ") }) {
            title = "Choosing \(projectName)"
        }
        if Self.isClaudeThread(id) {
            guard let movedStored = claude?.move(threadID: id, toCwd: path, title: title) else {
                throw EngineError(message: "The Claude chat could not be moved.")
            }
            let moved = ChatThread(id: movedStored.id, title: movedStored.title, named: true)
            generalThreads.removeAll { $0.id == id }
            startedHere.insert(moved.id)
            self.moved[path, default: []].insert(moved, at: 0)
            known[path] = [moved] + (known[path] ?? []).filter { $0.id != moved.id }
            if project == path { threads = known[path] ?? [] }
            if active == id { newChat() }
            remember()
            return moved
        }
        if Self.isLocalThread(id) {
            guard let movedStored = local?.move(threadID: id, toCwd: path, title: title) else {
                throw EngineError(message: "The local chat could not be moved.")
            }
            let moved = ChatThread(id: movedStored.id, title: movedStored.title, named: true)
            generalThreads.removeAll { $0.id == id }
            startedHere.insert(moved.id)
            self.moved[path, default: []].insert(moved, at: 0)
            known[path] = [moved] + (known[path] ?? []).filter { $0.id != moved.id }
            if project == path { threads = known[path] ?? [] }
            if active == id { newChat() }
            remember()
            return moved
        }
        guard let engine else { throw EngineError(message: "The engine is not running.") }
        var settings = threadSettings(["threadId": id])
        settings["cwd"] = path
        let forked = try await engine.request("thread/fork", settings)
        guard let copy = (forked["thread"] as? JSON)?["id"] as? String else { throw EngineError(message: "The chat could not be moved.") }
        let moved = ChatThread(id: copy, title: title, named: true)
        _ = try? await engine.request("thread/name/set", ["threadId": copy, "name": title])
        _ = try? await engine.request("thread/archive", ["threadId": id])
        generalThreads.removeAll { $0.id == id }
        startedHere.insert(copy)
        self.moved[path, default: []].insert(moved, at: 0)
        known[path] = [moved] + (known[path] ?? []).filter { $0.id != copy }
        if project == path { threads = known[path] ?? [] }
        if active == id { newChat() }
        remember()
        return moved
    }

    /// Take back the last message and send it again, edited or as it was.
    /// The failure the chat ended on, if the last thing in it is one.
    var lastProblem: ChatItem? {
        guard !running, let last = items.last, last.kind == .step, last.state == .failed, last.icon == "exclamationmark.triangle" else { return nil }
        return last
    }

    /// Send the last message again after a failure. When there is no answer to take back, the failure is cleared and the message sent again.
    func retry() async {
        guard let question = items.last(where: { $0.kind == .user }) else { return }
        let text = question.result ?? question.text
        if await undo() == nil {
            if let problem = lastProblem { items.removeAll { $0.id == problem.id } }
            items.removeAll { $0.id == question.id }
        }
        await send(text)
    }

    func resend(_ text: String) async {
        guard await undo() != nil else { return }
        await send(text)
    }

    /// Take back the last message and its answer. Returns the message, so it can be edited and sent again.
    func undo() async -> String? {
        guard let active, !running else { return nil }
        if Self.isClaudeThread(active) {
            guard let text = claude?.undoLastTurn(threadID: active) else { return nil }
            items = claude?.readItems(threadID: active) ?? []
            return text
        }
        if Self.isLocalThread(active) {
            guard let text = local?.undoLastTurn(threadID: active) else { return nil }
            items = local?.readItems(threadID: active) ?? []
            return text
        }
        guard let engine else { return nil }
        let lastMessage = items.last { $0.kind == .user }
        let last = lastMessage.map { $0.result ?? $0.text }
        do {
            try await resume(active)
            // Roll back to just before the last message the person sent. Turns after it without a message of their own,
            // such as a summary made by /compact, go with it.
            let before = try await readTurns(active, engine)
            let mine = before.lastIndex { turn in (turn["items"] as? [JSON] ?? []).contains { $0["type"] as? String == "userMessage" } }
            let count = mine.map { before.count - $0 } ?? 1
            // Engines from late 2026 take the turn to go back to (thread/revert); older ones a count of turns.
            let turnID = before.isEmpty ? nil : before[mine ?? before.count - 1]["id"] as? String
            do {
                guard let turnID else { throw EngineError(message: "no turn to go back to") }
                _ = try await engine.request("thread/revert", ["threadId": active, "beforeTurnId": turnID])
            } catch {
                _ = try await engine.request("thread/rollback", ["threadId": active, "numTurns": max(1, count)])
            }
            let turns = try await readTurns(active, engine)
            guard self.active == active else { return last }
            items = Self.items(of: turns) { self.item(from: $0, finished: true) }
            return last
        } catch {
            if self.active == active {
                note("Could not take the message back: \(error.localizedDescription)")
            }
            return nil
        }
    }

    /// Ask the engine to summarise the chat so far, so a long run has room to keep going.
    func compact() async {
        guard let active else { return }
        if Self.isClaudeThread(active) {
            note("Claude Code manages its own context window automatically as the chat grows.")
            return
        }
        if Self.isLocalThread(active) {
            note("Start a new chat when you want a fresh context window on your local server.")
            return
        }
        guard let engine else { return }
        do {
            try await resume(active)
            _ = try await engine.request("thread/compact/start", ["threadId": active])
            note("Shortening this chat. The model keeps a summary of what came before and carries on from there.")
        } catch {
            note("Could not shorten the chat: \(error.localizedDescription)")
        }
    }

    /// Give the chat a goal. The engine keeps taking turns until the goal is met or it needs the person.
    /// A workflow sets its name as the title, so the chat and its note show the name rather than the instructions.
    func setGoal(_ objective: String, title: String? = nil, deadline: Date? = nil) async {
        let objective = objective.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !objective.isEmpty else { return }
        let selectedForGoal = modelID() ?? engine?.defaultModel ?? ""
        // Interactive whole searches on Claude Code or a local server run as a native multi-step tool loop.
        if deadline == nil, ModelInfo.viaClaudeHarness(selectedForGoal) || ModelInfo.viaLocalAPI(selectedForGoal)
            || (active.map(Self.isExternalThread) == true) {
            await send(objective, title: title)
            return
        }
        guard let engine else { return }
        let title = title.map(fresh)
        var selectedModel = modelID() ?? engine.defaultModel
        var goalThread = active
        do {
            if active == nil {
                var settings = threadSettings([:])
                if deadline != nil { settings["developerInstructions"] = timedInstructions() }
                let started = try await engine.request("thread/start", settings)
                guard let id = (started["thread"] as? JSON)?["id"] as? String else { throw EngineError(message: "No chat was created.") }
                active = id
                goalThread = id
                selectedModel = settings["model"] as? String ?? started["model"] as? String ?? selectedModel
                resumed.insert(id)
                startedHere.insert(id)
                let new = ChatThread(id: id, title: String((title ?? objective).prefix(80)), named: title != nil)
                if project == nil { generalThreads.insert(new, at: 0) } else { threads.insert(new, at: 0) }
                remember()
                if let title { _ = try? await engine.request("thread/name/set", ["threadId": id, "name": title]) }
                else { onUntitled?(id, objective) }
            } else if let active {
                try await resume(active)
            }
            guard let active = goalThread else { return }
            if deadline != nil && selectedModel == nil { throw EngineError(message: "Choose a model to start timed research.") }
            note(Self.goalNote(objective))
            running = true
            objectives[active] = objective
            goals.insert(active)
            if let deadline, let selectedModel { timed.start(active, model: selectedModel, deadline: deadline) }
            _ = try await engine.request("thread/goal/set", ["threadId": active, "objective": objective, "status": "active"])
        } catch {
            running = false
            if let goalThread {
                goals.remove(goalThread)
                if deadline != nil { timed.remove(goalThread) }
            }
            note("Could not set the goal: \(error.localizedDescription)")
        }
    }

    static func goalNote(_ objective: String) -> String {
        let name = ToolGuide.workflow(sentAs: objective)?.title ?? objective
        return "**Goal:** \(name)\n\nThe agent keeps working, turn after turn, until this is done or it needs you. Stop ends it."
    }

    /// A workflow names its chat, so a second chat from the same workflow gets a number and the two can be told apart.
    private func fresh(_ title: String) -> String {
        let taken = Set((project == nil ? generalThreads : threads).map(\.title))
        guard taken.contains(title) else { return title }
        var n = 2
        while taken.contains("\(title) \(n)") { n += 1 }
        return "\(title) \(n)"
    }

    /// A chat found by search or in the archive, with the folder it belongs to.
    struct Found: Identifiable {
        let thread: ChatThread
        let folder: String
        let snippet: String
        var id: String { thread.id }
    }

    /// Every AstroHunter chat with the file the engine keeps it in, listed once and kept for the next search.
    private var library: [(found: Found, path: String)] = []

    /// AstroHunter's chats whose messages contain every word typed. The engine's own search reads every Codex chat on the Mac
    /// and took over a minute here, so this lists AstroHunter's folders and reads only their chat files.
    func search(_ term: String, folders: Set<String>) async -> [Found] {
        let words = term.lowercased().split(separator: " ").map(String.init).filter { !$0.isEmpty }
        guard !words.isEmpty else { return [] }
        var claudeHits: [Found] = []
        if let claude {
            for t in claude.loadStore() where !t.archived && folders.contains(t.cwd) {
                let messages = ([t.title] + t.messages.map(\.text)).filter { !$0.isEmpty }
                let all = messages.joined(separator: "\n").lowercased()
                guard words.allSatisfy({ all.contains($0) }) else { continue }
                let hit = messages.first { m in words.contains { m.lowercased().contains($0) } } ?? t.title
                let snippet: String
                if let r = hit.lowercased().range(of: words[0]) {
                    let start = hit.index(r.lowerBound, offsetBy: -60, limitedBy: hit.startIndex) ?? hit.startIndex
                    let end = hit.index(r.upperBound, offsetBy: 100, limitedBy: hit.endIndex) ?? hit.endIndex
                    snippet = (start > hit.startIndex ? "…" : "") + hit[start..<end].replacingOccurrences(of: "\n", with: " ") + (end < hit.endIndex ? "…" : "")
                } else {
                    snippet = String(hit.prefix(160))
                }
                claudeHits.append(Found(thread: ChatThread(id: t.id, title: t.title, named: t.named), folder: t.cwd, snippet: snippet))
            }
        }
        if let local {
            for t in local.loadStore() where !t.archived && folders.contains(t.cwd) {
                let messages = ([t.title] + t.messages.map(\.text)).filter { !$0.isEmpty }
                let all = messages.joined(separator: "\n").lowercased()
                guard words.allSatisfy({ all.contains($0) }) else { continue }
                let hit = messages.first { m in words.contains { m.lowercased().contains($0) } } ?? t.title
                let snippet: String
                if let r = hit.lowercased().range(of: words[0]) {
                    let start = hit.index(r.lowerBound, offsetBy: -60, limitedBy: hit.startIndex) ?? hit.startIndex
                    let end = hit.index(r.upperBound, offsetBy: 100, limitedBy: hit.endIndex) ?? hit.endIndex
                    snippet = (start > hit.startIndex ? "…" : "") + hit[start..<end].replacingOccurrences(of: "\n", with: " ") + (end < hit.endIndex ? "…" : "")
                } else {
                    snippet = String(hit.prefix(160))
                }
                claudeHits.append(Found(thread: ChatThread(id: t.id, title: t.title, named: t.named), folder: t.cwd, snippet: snippet))
            }
        }
        guard let engine, engine.ready else { return claudeHits }
        if library.isEmpty {
            library = await withTaskGroup(of: [(found: Found, path: String)].self) { group in
                for folder in folders {
                    group.addTask { @MainActor in
                        guard let listed = try? await engine.request("thread/list", ["cwd": folder, "limit": 100]) else { return [] }
                        return (listed["data"] as? [JSON] ?? []).compactMap { t in
                            guard let path = t["path"] as? String, let f = self.makeFound(t, snippet: "", folders: folders) else { return nil }
                            return (f, path)
                        }
                    }
                }
                var all: [(found: Found, path: String)] = []
                for await part in group { all += part }
                return all
            }
        }
        let shelf = library
        let codexHits = await Task.detached {
            shelf.compactMap { entry -> Found? in
                guard let snippet = Self.match(words, in: entry.path) else { return nil }
                return Found(thread: entry.found.thread, folder: entry.found.folder, snippet: snippet)
            }
        }.value
        return claudeHits + codexHits
    }

    /// The first message in a chat file that holds every word, cut down to a line around the first word, or nil.
    nonisolated static func match(_ words: [String], in path: String) -> String? {
        guard let text = try? String(contentsOfFile: path, encoding: .utf8) else { return nil }
        var messages: [String] = []
        // Chats are written in two formats: newer ones log user_message and agent_message events, older ones item_completed events.
        for line in text.split(separator: "\n")
        where line.contains("\"user_message\"") || line.contains("\"agent_message\"") || line.contains("\"UserMessage\"") || line.contains("\"AgentMessage\"") {
            guard let data = line.data(using: .utf8), let o = try? JSONSerialization.jsonObject(with: data) as? JSON,
                  let payload = o["payload"] as? JSON else { continue }
            if let message = payload["message"] as? String, ["user_message", "agent_message"].contains(payload["type"] as? String ?? "") {
                messages.append(Mentions.visible(message))
            } else if let item = payload["item"] as? JSON, ["UserMessage", "AgentMessage"].contains(item["type"] as? String ?? "") {
                let parts = (item["content"] as? [JSON] ?? []).compactMap { $0["text"] as? String }
                if !parts.isEmpty { messages.append(Mentions.visible(parts.joined(separator: "\n"))) }
            }
        }
        let all = messages.joined(separator: "\n").lowercased()
        guard words.allSatisfy({ all.contains($0) }) else { return nil }
        let hit = messages.first { m in words.contains { m.lowercased().contains($0) } } ?? ""
        guard let r = hit.lowercased().range(of: words[0]) else { return String(hit.prefix(160)) }
        let start = hit.index(r.lowerBound, offsetBy: -60, limitedBy: hit.startIndex) ?? hit.startIndex
        let end = hit.index(r.upperBound, offsetBy: 100, limitedBy: hit.endIndex) ?? hit.endIndex
        return (start > hit.startIndex ? "…" : "") + hit[start..<end].replacingOccurrences(of: "\n", with: " ") + (end < hit.endIndex ? "…" : "")
    }

    /// AstroHunter's archived chats, newest first.
    func archived(folders: Set<String>) async -> [Found] {
        var out: [Found] = []
        if let claude {
            for folder in folders {
                out += claude.listThreads(cwd: folder, archived: true).map { Found(thread: $0, folder: folder, snippet: "") }
            }
        }
        if let local {
            for folder in folders {
                out += local.listThreads(cwd: folder, archived: true).map { Found(thread: $0, folder: folder, snippet: "") }
            }
        }
        if let engine, engine.ready {
            for folder in folders {
                guard let listed = try? await engine.request("thread/list", ["cwd": folder, "archived": true, "limit": 40]) else { continue }
                out += (listed["data"] as? [JSON] ?? []).compactMap { makeFound($0, snippet: "", folders: folders) }
            }
        }
        return out
    }

    private func makeFound(_ t: JSON, snippet: String, folders: Set<String>) -> Found? {
        guard let id = t["id"] as? String, let cwd = t["cwd"] as? String, folders.contains(cwd) else { return nil }
        let name = (t["name"] as? String) ?? ""
        let title = name.isEmpty ? Mentions.visible((t["preview"] as? String) ?? "Chat") : name
        let shown = ToolGuide.workflow(sentAs: title)?.title ?? title
        return Found(thread: ChatThread(id: id, title: String(shown.prefix(80)), named: !name.isEmpty), folder: cwd,
                     snippet: snippet.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    /// Bring an archived chat back to the sidebar.
    func unarchive(_ found: Found) async -> Bool {
        if Self.isClaudeThread(found.thread.id) {
            claude?.setArchived(threadID: found.thread.id, archived: false)
        } else if Self.isLocalThread(found.thread.id) {
            local?.setArchived(threadID: found.thread.id, archived: false)
        } else {
            guard let engine, (try? await engine.request("thread/unarchive", ["threadId": found.thread.id])) != nil else { return false }
        }
        if found.folder == scope {
            if project == nil { generalThreads.insert(found.thread, at: 0) } else { threads.insert(found.thread, at: 0) }
        } else {
            known[found.folder, default: []].insert(found.thread, at: 0)
        }
        remember()
        return true
    }

    func archive(_ thread: ChatThread) async {
        if Self.isClaudeThread(thread.id) {
            claude?.setArchived(threadID: thread.id, archived: true)
        } else if Self.isLocalThread(thread.id) {
            local?.setArchived(threadID: thread.id, archived: true)
        } else if let engine {
            _ = try? await engine.request("thread/archive", ["threadId": thread.id])
        }
        threads.removeAll { $0.id == thread.id }
        generalThreads.removeAll { $0.id == thread.id }
        remember()
        if active == thread.id { newChat() }
    }

    func attach(_ path: String) {
        guard FileManager.default.fileExists(atPath: path), !attachments.contains(where: { $0.path == path }) else { return }
        attachments.append(Attachment(path: path))
    }

    /// Send a message. A title names the chat when this message starts one.
    func send(_ text: String, title: String? = nil) async {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty || !attachments.isEmpty else { return }
        guard !preparing else { return }
        let targetThreadAtStart = active
        let sendScope = scope
        let sendProject = project
        let chosenModel = targetThreadAtStart.flatMap({ timed.model(for: $0) }) ?? modelID() ?? engine?.defaultModel ?? ""
        let useClaude = targetThreadAtStart.map(Self.isClaudeThread) ?? ModelInfo.viaClaudeHarness(chosenModel)
        let useLocal = targetThreadAtStart.map(Self.isLocalThread) ?? ModelInfo.viaLocalAPI(chosenModel)
        if !useClaude, !useLocal, engine == nil { return }
        let title = targetThreadAtStart == nil ? title.map(fresh) : title
        let sending = attachments
        attachments = []
        var shown = ChatItem(id: UUID().uuidString, kind: .user, text: Mentions.visible(text))
        if let flow = ToolGuide.workflow(sentAs: text) { shown.text = flow.title; shown.result = text }
        shown.images = sending.filter { $0.kind == .image }.map(\.path)
        shown.files = sending.filter { $0.kind != .image }.map(\.name)
        items.append(shown)

        var input: [JSON] = []
        var imagePaths: [String] = []
        var notes: [String] = []
        preparing = true
        for file in sending {
            switch file.kind {
            case .image:
                input.append(["type": "localImage", "path": file.path])
                imagePaths.append(file.path)
            case .audio:
                if model()?.hearsAudio == true { input.append(["type": "localAudio", "path": file.path]) }
                else { notes.append("Attached audio file, which this model cannot hear directly: \(file.path)") }
            case .video:
                let frames = await Media.frames(from: file.path)
                frames.forEach { input.append(["type": "localImage", "path": $0]); imagePaths.append($0) }
                notes.append(frames.isEmpty ? "Attached video file: \(file.path)"
                             : "The \(frames.count) images above are frames sampled evenly through the video \(file.name) (\(file.path)).")
            case .file:
                notes.append("Attached file: \(file.path)")
            }
        }
        preparing = false
        let full = ([text] + notes).filter { !$0.isEmpty }.joined(separator: "\n\n")
        if !full.isEmpty { input.append(["type": "text", "text": full]) }

        if useClaude {
            guard let claude, let bin = claudeBinary(), claude.ready else {
                if active == targetThreadAtStart {
                    items.append(problem("Claude Code is not signed in. Press Sign in with Claude in Settings, Account and models."))
                }
                return
            }
            let claudeModel = ModelInfo.viaClaudeHarness(chosenModel) ? chosenModel : (claude.thread(id: targetThreadAtStart ?? "")?.model ?? "claude/sonnet")
            var resolvedThreadID = targetThreadAtStart
            if resolvedThreadID == nil {
                let stored = claude.createThread(cwd: sendScope, title: title ?? String((text.isEmpty ? sending.first?.name ?? "Chat" : text).prefix(80)), named: title != nil, model: claudeModel)
                resolvedThreadID = stored.id
                if active == nil && project == sendProject { active = stored.id }
                startedHere.insert(stored.id)
                let new = ChatThread(id: stored.id, title: stored.title, named: stored.named)
                if sendProject == nil { generalThreads.insert(new, at: 0) } else if project == sendProject { threads.insert(new, at: 0) }
                remember()
            }
            guard let threadID = resolvedThreadID else { return }
            if active == threadID { running = true }
            claude.sendTurn(
                threadID: threadID, cwd: sendScope, model: claudeModel, effort: effort(),
                instructions: instructions(), text: full, imagePaths: imagePaths,
                claudeBinary: bin, toolsBinary: toolsBinary(), pathEnv: pathEnv()
            )
            return
        }

        if useLocal {
            let bin = agentBinary()
            let base = localBaseURL()
            guard let local, !bin.isEmpty, FileManager.default.isExecutableFile(atPath: bin), !base.isEmpty else {
                if active == targetThreadAtStart {
                    items.append(problem("Local model is not ready. Check Settings, Account and models (Local model) and Tools."))
                }
                return
            }
            let localModel = ModelInfo.viaLocalAPI(chosenModel) ? chosenModel : (local.thread(id: targetThreadAtStart ?? "")?.model ?? chosenModel)
            var resolvedThreadID = targetThreadAtStart
            if resolvedThreadID == nil {
                let stored = local.createThread(cwd: sendScope, title: title ?? String((text.isEmpty ? sending.first?.name ?? "Chat" : text).prefix(80)), named: title != nil, model: localModel)
                resolvedThreadID = stored.id
                if active == nil && project == sendProject { active = stored.id }
                startedHere.insert(stored.id)
                let new = ChatThread(id: stored.id, title: stored.title, named: stored.named)
                if sendProject == nil { generalThreads.insert(new, at: 0) } else if project == sendProject { threads.insert(new, at: 0) }
                remember()
            }
            guard let threadID = resolvedThreadID else { return }
            if active == threadID { running = true }
            local.sendTurn(
                threadID: threadID, cwd: sendScope, model: localModel, effort: effort() ?? model()?.defaultEffort,
                instructions: instructions(), text: full, imagePaths: imagePaths,
                agentBinary: bin, localBaseURL: base, pathEnv: pathEnv()
            )
            return
        }

        guard let engine else { return }
        var resolvedThreadID = targetThreadAtStart

        do {
            if let existing = resolvedThreadID { try await resume(existing) }
            if let existing = resolvedThreadID, let liveTurn = live[existing], !liveTurn.isEmpty {
                _ = try await engine.request("turn/steer", ["threadId": existing, "expectedTurnId": liveTurn, "input": input])
                return
            }
            if resolvedThreadID == nil {
                let started = try await engine.request("thread/start", threadSettings(["cwd": sendScope]))
                guard let id = (started["thread"] as? JSON)?["id"] as? String else { throw EngineError(message: "No chat was created.") }
                resolvedThreadID = id
                if active == nil && project == sendProject { active = id }
                resumed.insert(id)
                startedHere.insert(id)
                let new = ChatThread(id: id, title: title ?? String((text.isEmpty ? sending.first?.name ?? "Chat" : text).prefix(80)), named: title != nil)
                if sendProject == nil { generalThreads.insert(new, at: 0) } else if project == sendProject { threads.insert(new, at: 0) }
                remember()
                if let title { _ = try? await engine.request("thread/name/set", ["threadId": id, "name": title]) }
                else if !text.isEmpty { onUntitled?(id, Mentions.visible(text)) }
            }
            guard let threadID = resolvedThreadID else { return }
            if active == threadID { running = true }
            var params: JSON = ["threadId": threadID, "input": input]
            if let model = timed.model(for: threadID) ?? modelID() { params["model"] = model }
            if let effort = effort() { params["effort"] = effort }
            _ = try await engine.request("turn/start", params)
        } catch {
            if active == resolvedThreadID {
                running = false
                items.append(problem(error.localizedDescription))
            }
        }
    }

    func stop() async {
        guard let active else { return }
        stoppedByPerson.insert(active)
        if Self.isClaudeThread(active) {
            claude?.interrupt(active)
            return
        }
        if Self.isLocalThread(active) {
            local?.interrupt(active)
            return
        }
        guard let engine, let turn else { return }
        timed.remove(active)
        // A chat with a goal would start its next turn on its own, so pause the goal first.
        if goals.contains(active) { _ = try? await engine.request("thread/goal/set", ["threadId": active, "status": "paused"]) }
        _ = try? await engine.request("turn/interrupt", ["threadId": active, "turnId": turn])
    }

    /// Stop the goal in the chat on screen: pause it so no next turn starts, and end the turn running now, if any.
    func stopGoal() async {
        guard let active else { return }
        if Self.isClaudeThread(active) {
            stoppedByPerson.insert(active)
            claude?.interrupt(active)
            return
        }
        if Self.isLocalThread(active) {
            stoppedByPerson.insert(active)
            local?.interrupt(active)
            return
        }
        guard let engine else { return }
        stoppedByPerson.insert(active)
        timed.remove(active)
        _ = try? await engine.request("thread/goal/set", ["threadId": active, "status": "paused"])
        goals.remove(active)
        if let turn = live[active], !turn.isEmpty { _ = try? await engine.request("turn/interrupt", ["threadId": active, "turnId": turn]) }
    }

    /// Stop the run in one chat, whichever chat is on screen.
    func stop(chat thread: String) async {
        stoppedByPerson.insert(thread)
        if Self.isClaudeThread(thread) {
            claude?.interrupt(thread)
            return
        }
        if Self.isLocalThread(thread) {
            local?.interrupt(thread)
            return
        }
        guard let engine else { return }
        let hadTimer = timed.model(for: thread) != nil
        let currentTurn = live[thread]
        timed.remove(thread)
        if hadTimer || goals.contains(thread) {
            _ = try? await engine.request("thread/goal/set", ["threadId": thread, "status": "paused"])
        }
        if let currentTurn, !currentTurn.isEmpty {
            _ = try? await engine.request("turn/interrupt", ["threadId": thread, "turnId": currentTurn])
        }
    }

    func stopAll() async {
        for thread in Set(live.keys).union(goals).union(timed.threadIDs) { await stop(chat: thread) }
    }

    /// Clear Codex-specific live/resumed state when the Codex engine stops or crashes (leaving Claude and local threads intact).
    func handleCodexEnded() {
        flushPendingDeltas()
        resumed.removeAll()
        for id in Array(live.keys) where !Self.isExternalThread(id) {
            live.removeValue(forKey: id)
        }
        for id in Array(goals) where !Self.isExternalThread(id) {
            goals.remove(id)
        }
        if let active, !Self.isExternalThread(active) {
            running = false
            turn = nil
        }
        approval = nil
        approvalQueue.removeAll()
    }

    private var approvalQueue: [Approval] = []

    func answer(_ allow: Bool) {
        guard let current = approval else { return }
        engine?.respond(to: current.id, result: ["action": allow ? "accept" : "decline", "content": [:] as JSON])
        self.approval = approvalQueue.isEmpty ? nil : approvalQueue.removeFirst()
    }

    private func threadSettings(_ extra: JSON) -> JSON {
        var settings: JSON = [
            "cwd": scope,
            "approvalPolicy": "never",
            "serviceName": "AstroHunter",
            "developerInstructions": instructions(),
        ]
        settings.merge(engine?.sandboxParams(readOnly: false) ?? ["sandbox": "workspace-write"]) { _, new in new }
        if let model = modelID() { settings["model"] = model }
        return settings.merging(extra) { _, new in new }
    }

    private func problem(_ text: String) -> ChatItem {
        ChatItem(id: UUID().uuidString, kind: .step, text: EngineError.plain(text), icon: "exclamationmark.triangle", state: .failed)
    }

    // MARK: what the engine tells us

    func handle(_ method: String, _ params: JSON) {
        if Perf.on { Perf.label = "engine message " + method }
        if method == "account/rateLimits/updated", let limits = params["rateLimits"] as? JSON {
            usageLeft = Self.left(limits)
            if let left = usageLeft, left < TimedResearch.usageFloor { timed.closeForUsage(left: left) }
        }
        guard let thread = params["threadId"] as? String else { return }
        // Runs carry on while another chat is on screen, so keep track of every chat's turn.
        if method == "turn/started" { live[thread] = (params["turn"] as? JSON)?["id"] as? String ?? "" }
        if method == "turn/completed" {
            live[thread] = nil
            // The chat on screen belongs to the open project; a run elsewhere is found by the list its chat is in.
            let folder = thread == active ? project : known.first { $0.value.contains { $0.id == thread } }?.key
            if let folder, folder != Paths.general.path {
                onRunEnded?(thread, folder, ((params["turn"] as? JSON)?["status"] as? String) == "interrupted" && stoppedByPerson.contains(thread))
            }
            stoppedByPerson.remove(thread)
        }
        if method == "item/started", let item = params["item"] as? JSON, item["type"] as? String == "mcpToolCall",
           item["server"] as? String == "astrohunter", let tool = item["tool"] as? String {
            lastTool[thread] = tool
            if let reached = ToolGuide.stages.firstIndex(where: { $0.tools.contains(tool) }) { furthest[thread] = max(furthest[thread] ?? 0, reached) }
        }
        if method == "thread/tokenUsage/updated", let use = params["tokenUsage"] as? JSON {
            let used = (use["last"] as? JSON)?["totalTokens"] as? Int ?? (use["total"] as? JSON)?["totalTokens"] as? Int ?? 0
            usage[thread] = (used, use["modelContextWindow"] as? Int)
        }
        if method == "thread/goal/updated" {
            let goal = params["goal"] as? JSON
            let status = goal?["status"] as? String ?? ""
            if let objective = goal?["objective"] as? String { objectives[thread] = objective }
            timed.goalChanged(thread, status: status)
            if status == "active" { goals.insert(thread) } else {
                goals.remove(thread)
                onGoalEnded?(thread, status)
            }
        }
        if method == "thread/goal/cleared" { timed.remove(thread); goals.remove(thread) }
        // A project made in any chat joins the list, including one a timed session makes while another page is showing.
        if method == "item/completed", let raw = params["item"] as? JSON, raw["type"] as? String == "mcpToolCall",
           raw["server"] as? String == "astrohunter", raw["tool"] as? String == "start_target",
           let path = Self.withMadeFolder(raw)["project"] as? String {
            onProjectMade?(path)
        }
        // An area's summary written in any chat: a timed session in the background gets its second opinions area by area.
        if method == "item/completed", let raw = params["item"] as? JSON, raw["type"] as? String == "mcpToolCall",
           raw["server"] as? String == "astrohunter", raw["tool"] as? String == "write_summary",
           let path = (raw["arguments"] as? JSON)?["project"] as? String {
            onAreaSummarized?(thread, path)
        }
        if method == "turn/completed" {
            if let failure = (params["turn"] as? JSON)?["error"] as? JSON {
                timed.failed(thread, error: failure)
            } else if ((params["turn"] as? JSON)?["status"] as? String) == "completed" {
                timed.noteTurnSucceeded(thread)
            }
        }
        guard thread == active else {
            // Keep cached items up to date for background live threads so switching back never drops streamed output.
            if var bg = shown[thread] {
                switch method {
                case "item/started":
                    if let raw = params["item"] as? JSON, raw["type"] as? String != "userMessage",
                       var new = item(from: raw, finished: false) {
                        new.turn = params["turnId"] as? String
                        if let i = bg.lastIndex(where: { $0.id == new.id }) { bg[i] = new } else { bg.append(new) }
                        shown[thread] = bg
                    }
                case "item/agentMessage/delta":
                    if let id = params["itemId"] as? String {
                        let delta = params["delta"] as? String ?? ""
                        if let i = bg.lastIndex(where: { $0.id == id }) {
                            bg[i].text += delta
                        } else if !delta.isEmpty {
                            bg.append(ChatItem(id: id, kind: .agent, text: delta))
                        }
                        shown[thread] = bg
                    }
                case "item/reasoning/delta", "item/reasoning/summaryTextDelta":
                    if let id = params["itemId"] as? String {
                        let delta = params["delta"] as? String ?? ""
                        if let i = bg.lastIndex(where: { $0.id == id }) {
                            bg[i].result = (bg[i].result ?? "") + delta
                        } else if !delta.isEmpty {
                            var s = ChatItem(id: id, kind: .step, text: "Thinking", icon: "sparkles", state: .running)
                            s.tool = "thinking"
                            s.result = delta
                            bg.append(s)
                        }
                        shown[thread] = bg
                    }
                case "item/completed":
                    if let raw = params["item"] as? JSON, raw["type"] as? String != "userMessage" {
                        if var done = item(from: raw, finished: true) {
                            done.turn = params["turnId"] as? String
                            if let i = bg.lastIndex(where: { $0.id == done.id }) { bg[i] = done } else { bg.append(done) }
                        } else {
                            bg.removeAll { $0.id == raw["id"] as? String }
                        }
                        shown[thread] = bg
                    }
                default:
                    break
                }
            }
            return
        }
        switch method {
        case "turn/started":
            running = true
            turn = (params["turn"] as? JSON)?["id"] as? String
        case "turn/plan/updated":
            var card = ChatItem(id: "plan-" + (params["turnId"] as? String ?? ""), kind: .plan, text: params["explanation"] as? String ?? "")
            card.plan = (params["plan"] as? [JSON] ?? []).map { PlanStep(text: $0["step"] as? String ?? "", status: $0["status"] as? String ?? "") }
            if let i = items.lastIndex(where: { $0.id == card.id }) { items[i] = card } else { items.append(card) }
        case "item/started":
            flushPendingDeltas()
            guard let raw = params["item"] as? JSON, raw["type"] as? String != "userMessage",
                  var new = item(from: raw, finished: false) else { return }
            new.turn = params["turnId"] as? String
            if let i = items.lastIndex(where: { $0.id == new.id }) { items[i] = new } else { items.append(new) }
        case "item/agentMessage/delta":
            guard let id = params["itemId"] as? String else { return }
            enqueueDelta(itemID: id, delta: params["delta"] as? String ?? "")
        case "item/reasoning/delta", "item/reasoning/summaryTextDelta":
            guard let id = params["itemId"] as? String else { return }
            enqueueReasoningDelta(itemID: id, delta: params["delta"] as? String ?? "")
        case "item/completed":
            flushPendingDeltas()
            guard let raw = params["item"] as? JSON, raw["type"] as? String != "userMessage" else { return }
            guard var done = item(from: raw, finished: true) else {
                items.removeAll { $0.id == raw["id"] as? String }
                return
            }
            done.turn = params["turnId"] as? String
            if let i = items.lastIndex(where: { $0.id == done.id }) { items[i] = done } else { items.append(done) }
            if raw["type"] as? String == "mcpToolCall", raw["server"] as? String == "astrohunter", done.state != .failed {
                onToolFinished?(raw["tool"] as? String ?? "", Self.withMadeFolder(raw))
            }
        case "turn/completed":
            flushPendingDeltas()
            running = false
            turn = nil
            // A step still open when the turn ends will not finish: say so if the person stopped it, otherwise just close it.
            let stopped = ((params["turn"] as? JSON)?["status"] as? String) == "interrupted"
            for i in items.indices where items[i].state == .running {
                items[i].state = stopped ? .failed : .done
                if stopped { items[i].text += " (stopped)" }
            }
            if let failure = ((params["turn"] as? JSON)?["error"] as? JSON)?["message"] as? String {
                items.append(problem(failure))
            }
            Task { @MainActor in await refreshThreads() }
        default:
            break
        }
    }

    func handleRequest(_ id: Any, _ method: String, _ params: JSON) {
        guard method == "mcpServer/elicitation/request" else {
            engine?.refuse(id, "AstroHunter does not grant this kind of request yet.")
            return
        }
        if params["serverName"] as? String == "astrohunter" {
            engine?.respond(to: id, result: ["action": "accept", "content": [:] as JSON])  // the app's own tools
        } else {
            let next = Approval(id: id, message: params["message"] as? String ?? "A tool is asking for permission.")
            if approval == nil { approval = next } else { approvalQueue.append(next) }
        }
    }


    /// A tool's reply as kept in the chat: a source read in full can be hundreds of thousands of characters, which the
    /// chat never shows and which slows every update of the list, so only the start is kept. The agent has the rest.
    static func shortened(_ text: String) -> String {
        // Measured in bytes, which a Swift string knows at once; counting characters walks the whole text.
        let limit = 40_000
        guard text.utf8.count > limit else { return text }
        let end = text.unicodeScalars.index(text.unicodeScalars.startIndex, offsetBy: limit, limitedBy: text.unicodeScalars.endIndex) ?? text.endIndex
        return String(text.unicodeScalars[..<end]) + "\n\n… \(text.utf8.count / 1000) KB in all; the rest is not shown here."
    }

    /// A plain name for a shell command the agent ran, from its first program and the files it names.
    static func describe(command: String) -> String {
        let words = command.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        guard let program = words.first.map({ URL(fileURLWithPath: $0).lastPathComponent }) else { return "Ran a command" }
        // A file is a path, or a name with a short lettered extension (RESEARCH.md); "1.46," and "C-003." are not.
        let files = words.dropFirst().map { $0.trimmingCharacters(in: CharacterSet(charactersIn: ";|&),\"'")) }
            .filter { !$0.hasPrefix("-") && !$0.contains("'") && ($0.contains("/") || $0.range(of: #"^[\w.-]+\.[A-Za-z][A-Za-z0-9]{0,4}$"#, options: .regularExpression) != nil) }
            .map { URL(fileURLWithPath: $0).lastPathComponent }
        let named = files.prefix(2).joined(separator: ", ")
        switch program {
        case "cat", "sed", "head", "tail", "less", "nl": return named.isEmpty ? "Read a file" : "Read \(named)"
        case "ls", "find", "tree": return "Looked through the project folder"
        case "rg", "grep": return named.isEmpty ? "Searched the files" : "Searched \(named)"
        case "wc": return named.isEmpty ? "Counted lines" : "Counted lines in \(named)"
        case "python", "python3", "uv": return "Ran a Python script"
        case "curl", "wget": return "Fetched a web address"
        default: return "Ran a command"
        }
    }

    private func item(from raw: JSON, finished: Bool) -> ChatItem? {
        guard let id = raw["id"] as? String, let type = raw["type"] as? String else { return nil }
        let status = raw["status"] as? String ?? ""
        let failed = status == "failed" || raw["error"] is JSON || (raw["exitCode"] as? Int ?? 0) != 0
        let state: ChatItem.State = failed ? .failed : (finished ? .done : .running)
        func step(_ icon: String, _ text: String, tool: String? = nil) -> ChatItem {
            var s = ChatItem(id: id, kind: .step, text: text, icon: icon, state: state)
            s.tool = tool
            return s
        }
        switch type {
        case "userMessage":
            let content = raw["content"] as? [JSON] ?? []
            var shown = ChatItem(id: id, kind: .user, text: Mentions.visible(content.compactMap { $0["text"] as? String }.joined(separator: "\n")))
            if let flow = ToolGuide.workflow(sentAs: shown.text) { shown.result = shown.text; shown.text = flow.title }
            shown.images = content.compactMap { $0["path"] as? String }
            return shown
        case "agentMessage":
            return ChatItem(id: id, kind: .agent, text: raw["text"] as? String ?? "")
        case "reasoning":
            let summary = (raw["summary"] as? [String] ?? []).joined(separator: "\n\n").trimmingCharacters(in: .whitespacesAndNewlines)
            if finished, summary.isEmpty { return nil }
            var s = step("sparkles", finished ? "Thought it through" : "Thinking", tool: "thinking")
            s.result = summary
            return s
        case "mcpToolCall":
            let tool = raw["tool"] as? String ?? "", args = raw["arguments"] as? JSON ?? [:]
            let ours = raw["server"] as? String == "astrohunter"
            let (icon, text) = ours ? ToolGuide.describe(tool, args) : ("puzzlepiece.extension", "\(raw["server"] as? String ?? "tool"): \(tool)")
            var s = step(icon, text, tool: tool)
            s.details = args.filter { $0.key != "project" }.sorted { $0.key < $1.key }.map { "\($0.key): \($0.value)" }
            let content = (raw["result"] as? JSON)?["content"] as? [JSON] ?? []
            s.result = Self.shortened(content.compactMap { $0["text"] as? String }.joined(separator: "\n"))
            if let failure = (raw["error"] as? JSON)?["message"] as? String { s.result = failure }
            if ours, finished, !failed {
                if tool == "start_target" { s.projectPath = Self.withMadeFolder(raw)["project"] as? String }
            }
            return s
        case "commandExecution":
            var command = raw["command"] as? String ?? "a command"
            if let wrapped = command.range(of: " -lc ") {
                command = String(command[wrapped.upperBound...]).trimmingCharacters(in: CharacterSet(charactersIn: "'\""))
            }
            var s = step("terminal", Self.describe(command: command), tool: "shell")
            s.details = [command]
            s.result = (raw["aggregatedOutput"] as? String).map(Self.shortened)
            return s
        case "fileChange":
            let changes = raw["changes"] as? [JSON] ?? []
            var s = step("doc.text", "Edited \(max(changes.count, 1)) file\(changes.count > 1 ? "s" : "")", tool: "edit")
            s.details = changes.compactMap { $0["path"] as? String }.map { URL(fileURLWithPath: $0).lastPathComponent }
            return s
        case "webSearch":
            return step("globe", "Searched the web: \(raw["query"] as? String ?? "")", tool: "web")
        case "imageView":
            var s = step("photo", "Looked at an image", tool: "image")
            if let path = raw["path"] as? String { s.images = [path] }
            return s
        case "collabAgentToolCall":
            let states = raw["agentsStates"] as? [String: JSON] ?? [:]
            switch raw["tool"] as? String ?? "" {
            case "spawnAgent":
                var s = step("person.badge.plus", "Started a helper agent", tool: "sub-agent")
                s.details = [raw["model"] as? String ?? "", raw["prompt"] as? String ?? ""].filter { !$0.isEmpty }
                return s
            case "wait":
                var s = step("person.2", "Waited for \(max(states.count, 1)) helper agent\(states.count > 1 ? "s" : "")", tool: "sub-agent")
                s.result = states.values.compactMap { $0["message"] as? String }.joined(separator: "\n\n")
                return s
            default:
                return step("person.2", "Worked with helper agents", tool: "sub-agent")
            }
        case "contextCompaction":
            return step("arrow.triangle.2.circlepath", "Summarized the conversation so far")
        default:
            return nil
        }
    }
}
