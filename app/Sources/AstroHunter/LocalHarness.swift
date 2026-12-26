import Darwin
import Foundation

/// Local OpenAI-compatible harness inside AstroHunter (Ollama, LM Studio, MLX).
///
/// Runs AstroHunter's bundled `astrohunter-agent` CLI in `--jsonl` mode against the user's configured
/// loopback server (`local_base_url` / `local_model`), translating events into the exact same notifications
/// `ChatModel` consumes for Codex and Claude Code so live tool cards, Sky updates and `RESEARCH.md` work identically.
@MainActor
final class LocalHarness: ObservableObject {
    var onNotification: ((String, JSON) -> Void)?

    struct StoredMessage: Codable, Equatable {
        let id: String
        let role: String   // "user" or "assistant"
        let text: String
        let images: [String]
    }

    struct StoredThread: Codable, Equatable {
        var id: String
        var cwd: String
        var title: String
        var named: Bool
        var model: String
        var archived: Bool
        var updatedAt: Double
        var messages: [StoredMessage]
        /// Compact summary of recent completed tool calls so follow-up turns remember what was already run.
        var toolLog: [String]? = nil
    }

    private var activeProcesses: [String: (turnID: String, process: Process)] = [:]
    private var interruptedTurns: Set<String> = []
    private var cachedThreads: [StoredThread]?
    private var cachedStoreURL: URL?
    /// Optional directory override used by unit tests so tests never touch Application Support.
    var directoryOverride: URL? {
        didSet {
            cachedThreads = nil
            cachedStoreURL = nil
        }
    }
    private var baseDir: URL {
        let dir = directoryOverride ?? Paths.support.appendingPathComponent("Local")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }
    private var storeURL: URL { baseDir.appendingPathComponent("threads.json") }

    // MARK: - Local thread index

    func loadStore(from url: URL? = nil) -> [StoredThread] {
        let target = url ?? storeURL
        if url == nil, cachedStoreURL == target, let cached = cachedThreads {
            return cached
        }
        guard let data = try? Data(contentsOf: target) else {
            if url == nil { cachedStoreURL = target; cachedThreads = [] }
            return []
        }
        if let list = try? JSONDecoder().decode([StoredThread].self, from: data) {
            if url == nil { cachedStoreURL = target; cachedThreads = list }
            return list
        }
        if !data.isEmpty {
            let backup = target.appendingPathExtension("corrupt")
            if !FileManager.default.fileExists(atPath: backup.path) {
                try? data.write(to: backup, options: .atomic)
            }
        }
        if url == nil { cachedStoreURL = target; cachedThreads = [] }
        return []
    }

    func saveStore(_ list: [StoredThread], to url: URL? = nil) {
        let target = url ?? storeURL
        if url == nil {
            cachedStoreURL = target
            cachedThreads = list
        }
        guard let data = try? JSONEncoder().encode(list) else { return }
        try? data.write(to: target, options: .atomic)
    }

    func listThreads(cwd: String, archived: Bool = false) -> [ChatThread] {
        loadStore()
            .filter { $0.cwd == cwd && $0.archived == archived }
            .sorted { $0.updatedAt > $1.updatedAt }
            .map { ChatThread(id: $0.id, title: $0.title, named: $0.named) }
    }

    func createThread(cwd: String, title: String, named: Bool, model: String) -> StoredThread {
        var all = loadStore()
        let t = StoredThread(
            id: "local-" + UUID().uuidString.lowercased(),
            cwd: cwd,
            title: title.isEmpty ? "New chat" : String(title.prefix(80)),
            named: named,
            model: model,
            archived: false,
            updatedAt: Date().timeIntervalSince1970,
            messages: []
        )
        all.insert(t, at: 0)
        saveStore(all)
        return t
    }

    func thread(id: String) -> StoredThread? { loadStore().first { $0.id == id } }

    func readItems(threadID: String) -> [ChatItem] {
        guard let t = thread(id: threadID) else { return [] }
        return t.messages.map { m in
            var item = ChatItem(id: m.id, kind: m.role == "user" ? .user : .agent, text: m.text)
            item.images = m.images
            return item
        }
    }

    func rename(threadID: String, to title: String) {
        var all = loadStore()
        guard let i = all.firstIndex(where: { $0.id == threadID }) else { return }
        all[i].title = title
        all[i].named = true
        saveStore(all)
    }

    func setArchived(threadID: String, archived: Bool) {
        var all = loadStore()
        guard let i = all.firstIndex(where: { $0.id == threadID }) else { return }
        all[i].archived = archived
        saveStore(all)
    }

    func duplicate(threadID: String, title: String) -> StoredThread? {
        var all = loadStore()
        guard let source = all.first(where: { $0.id == threadID }) else { return nil }
        let copy = StoredThread(
            id: "local-" + UUID().uuidString.lowercased(),
            cwd: source.cwd,
            title: String(title.prefix(80)),
            named: true,
            model: source.model,
            archived: false,
            updatedAt: Date().timeIntervalSince1970,
            messages: source.messages
        )
        all.insert(copy, at: 0)
        saveStore(all)
        return copy
    }

    func move(threadID: String, toCwd: String, title: String) -> StoredThread? {
        var all = loadStore()
        guard let i = all.firstIndex(where: { $0.id == threadID }) else { return nil }
        all[i].cwd = toCwd
        all[i].title = String(title.prefix(80))
        all[i].named = true
        all[i].updatedAt = Date().timeIntervalSince1970
        let moved = all[i]
        saveStore(all)
        return moved
    }

    func undoLastTurn(threadID: String) -> String? {
        var all = loadStore()
        guard let i = all.firstIndex(where: { $0.id == threadID }),
              let lastUser = all[i].messages.lastIndex(where: { $0.role == "user" }) else { return nil }
        let text = all[i].messages[lastUser].text
        all[i].messages.removeSubrange(lastUser...)
        all[i].updatedAt = Date().timeIntervalSince1970
        saveStore(all)
        return text
    }

    private func updateThread(_ id: String, _ mutate: (inout StoredThread) -> Void) {
        var all = loadStore()
        guard let i = all.firstIndex(where: { $0.id == id }) else { return }
        mutate(&all[i])
        all[i].updatedAt = Date().timeIntervalSince1970
        saveStore(all)
    }

    // MARK: - Event translation from `astrohunter-agent --jsonl`

    nonisolated static func translateAgentJSON(
        _ line: JSON,
        threadID: String,
        turnID: String,
        assistantItemID: String,
        toolMeta: inout [String: (tool: String, args: JSON)]
    ) -> (events: [(String, JSON)], assistantText: String?, doneStatus: String?, error: String?) {
        let type = line["type"] as? String ?? ""
        var events: [(String, JSON)] = []
        var assistantText: String?
        var doneStatus: String?
        var errorMessage: String?

        switch type {
        case "reasoning_delta":
            let chunk = line["delta"] as? String ?? ""
            if !chunk.isEmpty {
                events.append(("item/reasoning/delta", ["threadId": threadID, "itemId": assistantItemID, "delta": chunk]))
            }
        case "reasoning_done":
            let text = (line["text"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            events.append(("item/completed", [
                "threadId": threadID,
                "turnId": turnID,
                "item": ["id": assistantItemID, "type": "reasoning", "status": "completed", "summary": text.isEmpty ? [] : [text]],
            ]))
        case "assistant_delta":
            let chunk = line["delta"] as? String ?? ""
            if !chunk.isEmpty {
                events.append(("item/agentMessage/delta", ["threadId": threadID, "itemId": assistantItemID, "delta": chunk]))
            }
        case "tool_call":
            let id = (line["call_id"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? UUID().uuidString
            let tool = line["name"] as? String ?? "tool"
            let args = line["arguments"] as? JSON ?? [:]
            toolMeta[id] = (tool, args)
            events.append(("item/started", [
                "threadId": threadID,
                "turnId": turnID,
                "item": [
                    "id": id,
                    "type": "mcpToolCall",
                    "server": "astrohunter",
                    "tool": tool,
                    "arguments": args,
                    "status": "inProgress",
                ],
            ]))
        case "tool_result":
            let id = (line["call_id"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? ""
            let meta = toolMeta[id]
            let tool = meta?.tool ?? (line["name"] as? String ?? "tool")
            let args = meta?.args ?? [:]
            let isErr = line["is_error"] as? Bool == true
            let text = line["text"] as? String ?? ""
            var item: JSON = [
                "id": id.isEmpty ? UUID().uuidString : id,
                "type": "mcpToolCall",
                "server": "astrohunter",
                "tool": tool,
                "arguments": args,
                "status": isErr ? "failed" : "completed",
                "result": ["content": [["type": "text", "text": text]]],
            ]
            if isErr { item["error"] = ["message": text] }
            events.append(("item/completed", ["threadId": threadID, "turnId": turnID, "item": item]))
        case "assistant_text":
            let text = (line["text"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let alreadyStreamed = line["streamed"] as? Bool == true
            if !text.isEmpty {
                assistantText = text
                if !alreadyStreamed {
                    events.append(("item/started", [
                        "threadId": threadID,
                        "turnId": turnID,
                        "item": ["id": assistantItemID, "type": "agentMessage", "text": ""],
                    ]))
                }
                events.append(("item/completed", [
                    "threadId": threadID,
                    "turnId": turnID,
                    "item": ["id": assistantItemID, "type": "agentMessage", "text": text],
                ]))
            }
        case "spend":
            if let turnUsage = line["turn_usage"] as? JSON {
                let total = (turnUsage["input_tokens"] as? Int ?? 0) + (turnUsage["output_tokens"] as? Int ?? 0)
                if total > 0 {
                    events.append(("thread/tokenUsage/updated", [
                        "threadId": threadID,
                        "tokenUsage": ["last": ["totalTokens": total]],
                    ]))
                }
            }
        case "done":
            doneStatus = line["status"] as? String
            if let reason = line["reason"] as? String, !reason.isEmpty {
                errorMessage = reason
            }
        default:
            break
        }
        return (events, assistantText, doneStatus, errorMessage)
    }

    nonisolated private static func drainNonBlocking(_ handle: FileHandle, into target: inout Data, maxBytes: Int? = nil) {
        let fd = handle.fileDescriptor
        guard fd >= 0 else { return }
        let oldFlags = fcntl(fd, F_GETFL)
        if oldFlags >= 0 { _ = fcntl(fd, F_SETFL, oldFlags | O_NONBLOCK) }
        defer { if oldFlags >= 0 { _ = fcntl(fd, F_SETFL, oldFlags) } }
        var chunk = [UInt8](repeating: 0, count: 16_384)
        while true {
            let n = Darwin.read(fd, &chunk, chunk.count)
            if n > 0 {
                if let maxBytes {
                    let room = maxBytes - target.count
                    if room > 0 { target.append(contentsOf: chunk[0..<min(n, room)]) }
                } else {
                    target.append(contentsOf: chunk[0..<n])
                }
            } else {
                break
            }
        }
    }

    // MARK: - Interactive turn over `astrohunter-agent --jsonl`

    func sendTurn(
        threadID: String,
        cwd: String,
        model: String,
        effort: String?,
        instructions: String,
        text: String,
        imagePaths: [String],
        agentBinary: String,
        localBaseURL: String,
        pathEnv: String
    ) {
        interrupt(threadID)
        let turnID = "lturn-" + UUID().uuidString.lowercased()
        let baseMsgID = "lmsg-" + UUID().uuidString.lowercased()
        var priorHistory: [[String: String]] = (thread(id: threadID)?.messages ?? []).map {
            ["role": $0.role, "content": $0.text]
        }
        if let log = thread(id: threadID)?.toolLog, !log.isEmpty {
            let summary = "Tools already run in earlier turns of this chat:\n- " + log.suffix(15).joined(separator: "\n- ")
            priorHistory.append(["role": "assistant", "content": summary])
        }

        updateThread(threadID) { t in
            t.model = model
            t.messages.append(StoredMessage(id: UUID().uuidString, role: "user", text: text, images: imagePaths))
        }

        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("astrohunter-local-\(turnID)")
        try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        let promptURL = tempDir.appendingPathComponent("prompt.txt")
        let historyURL = tempDir.appendingPathComponent("history.json")
        let systemURL = tempDir.appendingPathComponent("system.txt")

        try? text.write(to: promptURL, atomically: true, encoding: .utf8)
        if !priorHistory.isEmpty, let hData = try? JSONSerialization.data(withJSONObject: priorHistory) {
            try? hData.write(to: historyURL, options: .atomic)
        }
        if !instructions.isEmpty {
            try? instructions.write(to: systemURL, atomically: true, encoding: .utf8)
        }

        var args = [
            "--model", model,
            "--prompt-file", promptURL.path,
            "--max-turns", "40",
            "--jsonl",
        ]
        if cwd != Paths.general.path {
            args += ["--project", cwd]
        }
        if !priorHistory.isEmpty {
            args += ["--history-file", historyURL.path]
        }
        if !instructions.isEmpty {
            args += ["--system-file", systemURL.path]
        }
        if let effort, !effort.isEmpty {
            args += ["--effort", effort]
        }
        for img in imagePaths {
            args += ["--image", img]
        }

        let p = Process()
        p.executableURL = URL(fileURLWithPath: agentBinary)
        p.arguments = args
        p.currentDirectoryURL = URL(fileURLWithPath: cwd)
        var env = ProcessInfo.processInfo.environment
        if !pathEnv.isEmpty { env["PATH"] = pathEnv }
        env.removeValue(forKey: "OPENAI_BASE_URL")
        env.removeValue(forKey: "ANTHROPIC_BASE_URL")
        env["PYTHONUNBUFFERED"] = "1"
        env["ASTROHUNTER_PROJECTS_HOME"] = Paths.projectsHome.path
        env["ASTROHUNTER_GITHUB_HOME"] = Paths.githubHome.path
        env["ASTROHUNTER_KEYS"] = Keys.file.path
        if !localBaseURL.isEmpty { env["ASTROHUNTER_LOCAL_URL"] = localBaseURL }
        if model.hasPrefix("local/") { env["ASTROHUNTER_LOCAL_MODEL"] = String(model.dropFirst("local/".count)) }
        p.environment = env

        let stdout = Pipe(), stderr = Pipe()
        p.standardInput = FileHandle.nullDevice
        p.standardOutput = stdout
        p.standardError = stderr

        onNotification?("turn/started", ["threadId": threadID, "turn": ["id": turnID, "status": "inProgress"]])

        let ioQueue = DispatchQueue(label: "astrohunter.local.stream.\(turnID)")
        final class PipeBuffers: @unchecked Sendable {
            var stdout = Data()
            var stderr = Data()
            static let maxStderrBytes = 65_536
        }
        let pipes = PipeBuffers()

        final class TurnAccumulator: @unchecked Sendable {
            var toolMeta: [String: (tool: String, args: JSON)] = [:]
            var segmentIndex = 0
            var reasoningIndex = 0
            var activeReasoningID: String?
            var activeAssistantID: String?
            var doneStatus: String?
            var errorMessage: String?

            func openReasoning(_ base: String) -> (id: String, isNew: Bool) {
                if let existing = activeReasoningID { return (existing, false) }
                let id = "\(base)-think-\(reasoningIndex)"
                reasoningIndex += 1
                activeReasoningID = id
                return (id, true)
            }

            func openAssistant(_ base: String) -> (id: String, isNew: Bool) {
                if let existing = activeAssistantID { return (existing, false) }
                let id = "\(base)-\(segmentIndex)"
                segmentIndex += 1
                activeAssistantID = id
                return (id, true)
            }
        }
        let acc = TurnAccumulator()

        @MainActor func processLines(_ lines: [JSON]) {
            guard !self.interruptedTurns.contains(turnID), self.activeProcesses[threadID]?.turnID == turnID else { return }
            for obj in lines {
                let type = obj["type"] as? String ?? ""
                let itemID: String
                switch type {
                case "reasoning_delta":
                    let opened = acc.openReasoning(baseMsgID)
                    itemID = opened.id
                    if opened.isNew {
                        self.onNotification?("item/started", [
                            "threadId": threadID,
                            "turnId": turnID,
                            "item": ["id": itemID, "type": "reasoning", "status": "inProgress", "summary": [] as [String]],
                        ])
                    }
                case "reasoning_done":
                    guard let rid = acc.activeReasoningID else { continue }
                    itemID = rid
                    acc.activeReasoningID = nil
                case "assistant_delta":
                    let opened = acc.openAssistant(baseMsgID)
                    itemID = opened.id
                    if opened.isNew {
                        self.onNotification?("item/started", [
                            "threadId": threadID,
                            "turnId": turnID,
                            "item": ["id": itemID, "type": "agentMessage", "text": ""],
                        ])
                    }
                case "assistant_text":
                    if let existing = acc.activeAssistantID {
                        itemID = existing
                        acc.activeAssistantID = nil
                    } else {
                        let opened = acc.openAssistant(baseMsgID)
                        itemID = opened.id
                        acc.activeAssistantID = nil
                    }
                default:
                    itemID = "\(baseMsgID)-\(acc.segmentIndex)"
                }
                let out = Self.translateAgentJSON(obj, threadID: threadID, turnID: turnID, assistantItemID: itemID, toolMeta: &acc.toolMeta)
                if type == "tool_result", let name = obj["name"] as? String, !name.isEmpty {
                    let isErr = obj["is_error"] as? Bool == true
                    let preview = (obj["text"] as? String ?? "")
                        .replacingOccurrences(of: "\n", with: " ")
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    let entry = "\(name) (\(isErr ? "failed" : "ok")): \(String(preview.prefix(160)))"
                    self.updateThread(threadID) { t in
                        var log = t.toolLog ?? []
                        log.append(entry)
                        if log.count > 25 { log = Array(log.suffix(25)) }
                        t.toolLog = log
                    }
                }
                if let text = out.assistantText, !text.isEmpty {
                    self.updateThread(threadID) { $0.messages.append(StoredMessage(id: itemID, role: "assistant", text: text, images: [])) }
                }
                if let st = out.doneStatus { acc.doneStatus = st }
                if let err = out.error { acc.errorMessage = err }
                for (method, params) in out.events {
                    self.onNotification?(method, params)
                }
            }
        }

        stderr.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            guard !data.isEmpty else {
                handle.readabilityHandler = nil
                return
            }
            ioQueue.async {
                let room = PipeBuffers.maxStderrBytes - pipes.stderr.count
                if room > 0 { pipes.stderr.append(data.prefix(room)) }
            }
        }
        stdout.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty else {
                handle.readabilityHandler = nil
                return
            }
            ioQueue.async {
                pipes.stdout.append(data)
                let lines = ClaudeHarness.drainLines(from: &pipes.stdout, flushFinal: false)
                guard !lines.isEmpty else { return }
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        guard self != nil else { return }
                        processLines(lines)
                    }
                }
            }
        }
        p.terminationHandler = { [weak self] proc in
            stdout.fileHandleForReading.readabilityHandler = nil
            stderr.fileHandleForReading.readabilityHandler = nil
            ioQueue.async {
                Self.drainNonBlocking(stdout.fileHandleForReading, into: &pipes.stdout)
                Self.drainNonBlocking(stderr.fileHandleForReading, into: &pipes.stderr, maxBytes: PipeBuffers.maxStderrBytes)
                try? stdout.fileHandleForReading.close()
                try? stderr.fileHandleForReading.close()
                try? FileManager.default.removeItem(at: tempDir)
                let finalLines = ClaudeHarness.drainLines(from: &pipes.stdout, flushFinal: true)
                let stderrText = String(decoding: pipes.stderr, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
                let status = proc.terminationStatus
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        guard let self else { return }
                        let wasInterrupted = self.interruptedTurns.remove(turnID) != nil
                        if let current = self.activeProcesses[threadID], current.turnID != turnID {
                            return
                        }
                        if !wasInterrupted, !finalLines.isEmpty { processLines(finalLines) }
                        if self.activeProcesses[threadID]?.turnID == turnID {
                            self.activeProcesses.removeValue(forKey: threadID)
                        }
                        let ok = status == 0 && acc.errorMessage == nil
                        var turnObj: JSON = ["id": turnID, "status": wasInterrupted ? "interrupted" : (ok ? "completed" : "failed")]
                        if !wasInterrupted, !ok {
                            let lastErrLine = stderrText.split(whereSeparator: \.isNewline).last.map(String.init) ?? ""
                            let detail = acc.errorMessage ?? (lastErrLine.isEmpty ? "Local model exited with status \(status)." : lastErrLine)
                            turnObj["error"] = ["message": String(detail.prefix(300))]
                        }
                        self.onNotification?("turn/completed", ["threadId": threadID, "turn": turnObj])
                    }
                }
            }
        }

        do {
            try p.run()
            activeProcesses[threadID] = (turnID, p)
        } catch {
            stdout.fileHandleForReading.readabilityHandler = nil
            stderr.fileHandleForReading.readabilityHandler = nil
            try? stdout.fileHandleForReading.close()
            try? stderr.fileHandleForReading.close()
            try? FileManager.default.removeItem(at: tempDir)
            onNotification?("turn/completed", ["threadId": threadID, "turn": [
                "id": turnID,
                "status": "failed",
                "error": ["message": "Could not start local agent: \(error.localizedDescription)"],
            ]])
        }
    }

    func interrupt(_ threadID: String) {
        guard let entry = activeProcesses.removeValue(forKey: threadID) else { return }
        interruptedTurns.insert(entry.turnID)
        if entry.process.isRunning { entry.process.terminate() }
    }

    func stopAll() {
        let running = activeProcesses
        activeProcesses = [:]
        for (_, entry) in running {
            interruptedTurns.insert(entry.turnID)
            if entry.process.isRunning { entry.process.terminate() }
        }
    }
}
