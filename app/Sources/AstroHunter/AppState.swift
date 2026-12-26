import SwiftUI

/// The one thing the window is showing.
enum Route: Equatable {
    case home, chat, newProject, toolbox, settings
}

enum PaneLayout: String, CaseIterable {
    case chat, split, workspace

    static let names: [PaneLayout: String] = [.chat: "Chat only", .split: "Chat and workspace", .workspace: "Workspace only"]
    var icon: String { self == .chat ? "bubble.left" : self == .split ? "rectangle.split.2x1" : "map" }
}

enum WorkTab: String, CaseIterable {
    case map = "Sky", records = "Records", notes = "Notes", sources = "Sources", data = "Data"
}

enum SettingsSection: String, CaseIterable {
    case account = "Account and models", data = "Data and keys", look = "How it looks", tools = "Tools", runs = "How it runs", about = "About"
}

@MainActor
final class AppState: ObservableObject {
    let setup = Setup()
    let engine = Engine()
    let claude = ClaudeHarness()
    let local = LocalHarness()
    let store = ProjectStore()
    let chat = ChatModel()

    @Published var route = Route.home
    @Published var onboarded = UserDefaults.standard.bool(forKey: "onboarded")
    @Published var showWelcome = false
    @Published var textSize = UserDefaults.standard.string(forKey: "textSize") ?? "standard" {
        didSet {
            UserDefaults.standard.set(textSize, forKey: "textSize")
            TextScale.shared.value = TextSize.scale(textSize)
        }
    }
    /// The text size just chosen from the keyboard, shown for a moment at the top of the window.
    @Published var sizeNote: String?
    /// A slash command asking the message box to open the model list or the effort slider.
    @Published var pickerRequest: PickerRequest?
    /// A slash command asking the sidebar to rename a chat.
    @Published var renameRequest: ChatThread?
    /// Publishing a project: its folder and the step it is on, shown on that project's overview.
    @Published var publishing: (path: String, step: PublishStep)?
    /// Whether the "Find a chat" sheet is open.
    @Published var findingChat = false
    @Published var jumping = false
    /// A way to start that is on show before it runs: what the agent will do, and Start.
    @Published var previewing: ToolGuide.Workflow?
    /// Claude Code has AstroHunter's tools, so a person with Claude alone can search from there and decide here.
    @Published var searchesFromClaude = UserDefaults.standard.bool(forKey: "searchesFromClaude") {
        didSet { UserDefaults.standard.set(searchesFromClaude, forKey: "searchesFromClaude") }
    }
    /// Official provider API keys kept in keys.json (mode 600), used for direct second opinions.
    @Published var hasOpenAIKey = Keys.has("openai_api_key")
    @Published var hasAnthropicKey = Keys.has("anthropic_api_key")
    /// Optional local OpenAI-compatible vision server (Ollama, LM Studio, MLX) for free offline second opinions.
    @Published var localBaseURL = Keys.read("local_base_url")
    @Published var localModel = Keys.read("local_model")
    var hasLocalModel: Bool { Keys.allowedLocalURL(localBaseURL) != nil && !localModel.isEmpty }
    /// Per-project dollar cap for direct API calls (second opinions and agent runs); 0 means no cap (SAFE_LOOP S5).
    @Published var spendCapUSD: Double = UserDefaults.standard.object(forKey: "spendCapUSD") as? Double ?? 5.0 {
        didSet {
            UserDefaults.standard.set(spendCapUSD, forKey: "spendCapUSD")
            Keys.write("spend_cap_usd", spendCapUSD > 0 ? String(format: "%.2f", spendCapUSD) : "")
        }
    }
    nonisolated static let spendCapChoices: [(value: Double, title: String)] = [
        (1, "$1"), (2, "$2"), (5, "$5"), (10, "$10"), (25, "$25"), (0, "No cap"),
    ]

    func refreshAPIKeys() {
        hasOpenAIKey = Keys.has("openai_api_key")
        hasAnthropicKey = Keys.has("anthropic_api_key")
        localBaseURL = Keys.read("local_base_url")
        localModel = Keys.read("local_model")
        if spendCapUSD > 0, !Keys.has("spend_cap_usd") {
            Keys.write("spend_cap_usd", String(format: "%.2f", spendCapUSD))
        }
        reconcileModels()
    }
    /// Launch-time archive reachability issues: any public archive that could not be reached and why.
    struct ArchiveIssue: Identifiable, Equatable {
        let name: String
        let reason: String
        let degraded: Bool
        var id: String { name }
    }

    enum ArchiveProbe {
        static func reason(statusCode: Int) -> String {
            switch statusCode {
            case 401: return "HTTP 401 (sign-in required)"
            case 403: return "HTTP 403 (access refused)"
            case 404: return "HTTP 404 (not found)"
            case 429: return "HTTP 429 (rate limited)"
            case 500...599: return "HTTP \(statusCode) (archive error)"
            default: return "HTTP \(statusCode)"
            }
        }

        static func reason(error: Error) -> String {
            let ns = error as NSError
            if ns.domain == NSURLErrorDomain {
                switch ns.code {
                case NSURLErrorTimedOut: return "Timed out"
                case NSURLErrorNotConnectedToInternet: return "This Mac is offline"
                case NSURLErrorCannotFindHost, NSURLErrorDNSLookupFailed: return "Host not found"
                case NSURLErrorCannotConnectToHost, NSURLErrorNetworkConnectionLost: return "Could not connect"
                default: return ns.localizedDescription
                }
            }
            return error.localizedDescription
        }

        static func probe(_ address: String) async -> (ok: Bool, reason: String) {
            guard let url = URL(string: address) else { return (false, "Invalid address") }
            var request = URLRequest(url: url)
            request.timeoutInterval = 15
            request.setValue("AstroHunter/0.5 (https://github.com/chrissotraidis/astrohunter)", forHTTPHeaderField: "User-Agent")
            for attempt in 0..<2 {
                do {
                    let (_, response) = try await URLSession.shared.data(for: request)
                    let code = (response as? HTTPURLResponse)?.statusCode ?? 0
                    if (200..<400).contains(code) { return (true, "") }
                    return (false, reason(statusCode: code))
                } catch {
                    let ns = error as NSError
                    let transient = ns.domain == NSURLErrorDomain && (ns.code == NSURLErrorTimedOut || ns.code == NSURLErrorNetworkConnectionLost)
                    if transient, attempt == 0 {
                        try? await Task.sleep(for: .milliseconds(400))
                        continue
                    }
                    return (false, reason(error: error))
                }
            }
            return (false, "Timed out")
        }
    }

    @Published var archiveIssues: [ArchiveIssue] = []
    @Published var checkingArchives = false
    @Published var archiveCheckedAt: Date?
    @Published var archiveStatusDismissed = false

    func checkArchives() async {
        guard !checkingArchives else { return }
        checkingArchives = true
        defer { checkingArchives = false }
        var issues: [ArchiveIssue] = []
        await withTaskGroup(of: ArchiveIssue?.self) { group in
            for source in ToolGuide.allSources {
                group.addTask {
                    var mainOK = false
                    var lastReason = "Did not answer"
                    for address in [source.probe] + source.mirrors where !mainOK {
                        let res = await ArchiveProbe.probe(address)
                        if res.ok { mainOK = true } else { lastReason = res.reason }
                    }
                    if !mainOK {
                        return ArchiveIssue(name: source.name, reason: lastReason, degraded: false)
                    }
                    if !source.alsoProbe.isEmpty {
                        var secondOK = false
                        var secondReason = source.alsoNote
                        for address in source.alsoProbe where !secondOK {
                            let res = await ArchiveProbe.probe(address)
                            if res.ok { secondOK = true } else if secondReason.isEmpty { secondReason = res.reason }
                        }
                        if !secondOK {
                            return ArchiveIssue(name: source.name, reason: secondReason.isEmpty ? "Secondary service unreachable" : secondReason, degraded: true)
                        }
                    }
                    return nil
                }
            }
            for await issue in group {
                if let issue { issues.append(issue) }
            }
        }
        archiveIssues = issues.sorted { $0.name < $1.name }
        archiveCheckedAt = Date()
        if issues.isEmpty { archiveStatusDismissed = false }
    }

    /// Whole searches under way ("Find and report back"): the chat each runs in, and its project's folder.
    @Published var investigating: [String: String] = [:]
    /// The search report on show, as a file, or nil.
    @Published var reportShown: String?
    /// The list of known sites for a blind test is open.
    @Published var testPicking = false
    @Published var batchPicking = false
    /// Raised to scroll a star's Sky page to its decision.
    @Published var scrollToDecision = 0
    @Published var practicing = false
    /// A place typed on Home that is being looked up for a whole search, and what went wrong if it could not be found.
    @Published var placeBusy: String?
    @Published var placeProblem: String?
    /// The project whose report waits for its second looks to come back. The strip says so while it waits.
    @Published private(set) var reportAfterLooks: String?
    @Published var startingExample: String?
    @Published var exampleProblem: String?
    @Published var notesPart = "record"
    /// A file to show first in the Notes tab, such as PROJECT.md from the project's folder list.
    @Published var notesFile: String?
    /// The window's size, so sheets fit inside it.
    /// The window's size, kept outside AppState (WindowSize) so a resize does not redraw every page.
    var windowSize: CGSize {
        get { WindowSize.shared.value }
        set { if WindowSize.shared.value != newValue { WindowSize.shared.value = newValue } }
    }
    /// Whether the one-at-a-time review of candidates is open.
    @Published var reviewing = false
    @Published var starting = true
    @Published var sidebarVisible = true
    @Published var sidebarPeek = false
    @Published var tab = WorkTab.map
    @Published var settingsSection = SettingsSection.account
    @Published var draftProject = StartingPoints.own
    @Published var layout = PaneLayout(rawValue: UserDefaults.standard.string(forKey: "layout") ?? "") ?? .split {
        didSet { UserDefaults.standard.set(layout.rawValue, forKey: "layout") }
    }
    @Published var chatWidth = UserDefaults.standard.object(forKey: "chatWidth") as? Double ?? 440 {
        didSet { UserDefaults.standard.set(chatWidth, forKey: "chatWidth") }
    }
    @Published var look = Look(rawValue: UserDefaults.standard.string(forKey: "look") ?? "") ?? .night {
        didSet {
            UserDefaults.standard.set(look.rawValue, forKey: "look")
            Theme.palette = look.palette
        }
    }
    /// The page shown in a project's Sources tab. It follows what the agent opens.
    @Published var browserURL: URL?
    /// The data source open in the Toolbox's Open data tab, or nil for the list.
    @Published var toolboxDetail: String?
    @Published var sidebarWidth = UserDefaults.standard.object(forKey: "sidebarWidth") as? Double ?? 256 {
        didSet { UserDefaults.standard.set(sidebarWidth, forKey: "sidebarWidth") }
    }
    @Published var modelID: String? = UserDefaults.standard.string(forKey: "model") {
        didSet {
            UserDefaults.standard.set(modelID, forKey: "model")
            if let modelID {
                recentModels = Array(([modelID] + recentModels.filter { $0 != modelID }).prefix(5))
                if modelID != oldValue { modelNotice = nil }
            }
        }
    }
    /// The last models picked, newest first, so switching back to a cheaper one is one click.
    @Published var recentModels: [String] = UserDefaults.standard.stringArray(forKey: "recentModels") ?? [] {
        didSet { UserDefaults.standard.set(recentModels, forKey: "recentModels") }
    }
    @Published var secondModelID: String? = UserDefaults.standard.string(forKey: "secondModel") {
        didSet {
            UserDefaults.standard.set(secondModelID, forKey: "secondModel")
            // A notice about the last change no longer holds once the model changes again; reconcileModels sets a
            // new one after this when it made the change itself.
            if secondModelID != oldValue { secondModelRefusal = nil; modelNotice = nil }
        }
    }
    /// The second model's provider refused the last request (an account or access problem, not a passing one): the model
    /// and the reason, so Home, the project and Settings can say so instead of offering a step that will fail again.
    @Published var secondModelRefusal: [String: String]? = UserDefaults.standard.dictionary(forKey: "secondModelRefused") as? [String: String] {
        didSet { UserDefaults.standard.set(secondModelRefusal, forKey: "secondModelRefused") }
    }
    /// The refusal, when it is for the second model chosen now.
    var refusedSecondModel: String? {
        guard let r = secondModelRefusal, r["model"] == secondModelID else { return nil }
        return r["reason"]
    }
    /// Said once when a saved model was no longer offered and AstroHunter chose another, until the person picks one.
    @Published var modelNotice: String? = UserDefaults.standard.string(forKey: "modelNotice") {
        didSet { UserDefaults.standard.set(modelNotice, forKey: "modelNotice") }
    }
    /// Second-opinion models that failed during this run of the app, so the next find goes straight to one that works.
    @Published var secondFailed: [String: String] = [:]
    /// The last check of each second-opinion model from Settings: whether it answered, and what it said.
    @Published var modelCheck: [String: (ok: Bool, text: String)] = [:]
    private var checkJobs: [String: String] = [:]

    /// Ask a model what one NEOWISE picture shows, in a throwaway chat or via direct API, to see that it answers and can read images.
    func checkModel(_ id: String) {
        guard let picture = Bundle.main.resourceURL?.appendingPathComponent("tour/wise0855-s1.jpg").path else { return }
        if ModelInfo.viaDirectAPI(id) {
            modelCheck[id] = (true, "Asking…")
            Task { @MainActor in modelCheck[id] = await DirectAPI.describe(model: id, picture: picture) }
            return
        }
        guard engine.ready else { return }
        modelCheck[id] = (true, "Asking…")
        Task { @MainActor in
            var startedThread: String?
            do {
                var params: JSON = ["cwd": Paths.general.path, "ephemeral": true, "approvalPolicy": "never", "model": id]
                params.merge(engine.sandboxParams(readOnly: true)) { _, new in new }
                let started = try await engine.request("thread/start", params)
                guard let thread = (started["thread"] as? JSON)?["id"] as? String else { throw EngineError(message: "No chat was created.") }
                startedThread = thread
                checkJobs[thread] = id
                _ = try await engine.request("turn/start", ["threadId": thread, "model": id, "input": [
                    ["type": "text", "text": "This is a NEOWISE infrared picture of a patch of sky. In one short sentence, what does it show? Use no tools."],
                    ["type": "localImage", "path": picture]]])
            } catch {
                if let startedThread { checkJobs.removeValue(forKey: startedThread) }
                modelCheck[id] = (false, error.localizedDescription)
            }
        }
    }

    /// The models a second opinion is asked of, in order: the person's choice, then AstroHunter's order, keeping only
    /// models on offer that read images and have not failed this run.
    /// Every model a second opinion can be asked of: direct official APIs (Anthropic, OpenAI), an optional local vision
    /// server, and Codex's own OpenAI models only when an OpenAI API key is configured (because `ask_sky_opinion`
    /// sends requests straight to official APIs or a local server and never uses a consumer ChatGPT subscription).
    static func opinionChoices(
        hasAnthropicKey: Bool,
        hasOpenAIKey: Bool,
        hasLocalModel: Bool,
        localModel: String,
        codexSignedIn: Bool,
        codexModels: [ModelInfo]
    ) -> [ModelInfo] {
        (hasAnthropicKey ? ModelInfo.anthropicAPI : [])
            + (hasOpenAIKey ? ModelInfo.openAIAPI : [])
            + (hasLocalModel ? [ModelInfo.localModel(localModel)] : [])
            + (hasOpenAIKey && codexSignedIn ? codexModels.filter(\.readsImages) : [])
    }

    var opinionChoices: [ModelInfo] {
        Self.opinionChoices(
            hasAnthropicKey: hasAnthropicKey,
            hasOpenAIKey: hasOpenAIKey,
            hasLocalModel: hasLocalModel,
            localModel: localModel,
            codexSignedIn: engine.account != nil,
            codexModels: engine.models
        )
    }

    var secondOpinionModels: [String] {
        let offered = Set(opinionChoices.map(\.id))
        var seen = Set<String>()
        let chosen = ([secondModelID].compactMap { $0 } + ModelInfo.secondOpinionOrder)
            .filter { offered.contains($0) && secondFailed[$0] == nil && seen.insert($0).inserted }
        if !chosen.isEmpty { return chosen }
        // Only fall back to Codex's own OpenAI models when an OpenAI API key is saved for direct API calls.
        guard hasOpenAIKey, engine.account != nil else { return [] }
        return engine.models.filter { $0.readsImages && $0.id != (modelID ?? engine.defaultModel) && secondFailed[$0.id] == nil }
            .map(\.id).prefix(2).map { $0 }
    }

    /// A second model's name as the record keeps it: from the same maker as the agent's, when no other maker is on offer.
    func secondOpinionLabel(_ id: String) -> String {
        let name = opinionChoices.first { $0.id == id }?.name ?? id
        let same = ModelInfo.maker(id) == ModelInfo.maker(modelID ?? engine.defaultModel ?? "")
        return same ? name + " (same maker as the agent)" : name
    }

    /// After the model list or API keys change: silently replace any saved model that is no longer offered or came
    /// from a deprecated proxy or CLI wrapper (SAFE_LOOP S1, S2, S7).
    func reconcileModels() {
        let offered = Set(availableModels.map(\.id))
        if !availableModels.isEmpty, let id = modelID, !offered.contains(id) || (!ModelInfo.viaClaudeHarness(id) && !ModelInfo.viaLocalAPI(id) && ModelInfo.unsupported(id)) {
            modelID = nil
        }
        let validSecond = secondModelID.map { id in
            opinionChoices.contains(where: { $0.id == id }) && (!ModelInfo.unsupported(id) || ModelInfo.viaDirectAPI(id))
        } ?? false
        if !validSecond {
            if let next = ModelInfo.secondOpinionOrder.first(where: { id in opinionChoices.contains { $0.id == id && $0.readsImages } })
                ?? opinionChoices.first(where: { $0.readsImages && $0.id != (model?.id ?? engine.defaultModel) })?.id
                ?? opinionChoices.first(where: \.readsImages)?.id {
                secondModelID = next
            } else if secondModelID != nil {
                secondModelID = nil
            }
        }
        if !availableModels.isEmpty {
            recentModels.removeAll { !offered.contains($0) || (!ModelInfo.viaClaudeHarness($0) && !ModelInfo.viaLocalAPI($0) && ModelInfo.unsupported($0)) }
        }
        modelNotice = nil
    }
    @Published var effort: String? = UserDefaults.standard.string(forKey: "effort") {
        didSet { UserDefaults.standard.set(effort, forKey: "effort") }
    }
    @Published var userName = UserDefaults.standard.string(forKey: "userName") ?? NSFullUserName() {
        didSet { UserDefaults.standard.set(userName, forKey: "userName") }
    }
    /// The name to greet the person by: the first word of their name, or nothing.
    var firstName: String { userName.split(separator: " ").first.map(String.init) ?? "" }
    @Published var toolServers: [ToolServer] = (UserDefaults.standard.data(forKey: "toolServers"))
        .flatMap { try? JSONDecoder().decode([ToolServer].self, from: $0) } ?? [] {
        didSet { UserDefaults.standard.set(try? JSONEncoder().encode(toolServers), forKey: "toolServers") }
    }

    private var titleQueue: [(chat: String, text: String)] = []
    private var titleJobs: [String: String] = [:]
    private var titleReplies: [String: String] = [:]
    private var titled: Set<String> = []


    /// Every interactive search model available right now, across whichever official harnesses are signed in
    /// (OpenAI Codex, Anthropic Claude Code) plus any configured local OpenAI-compatible server.
    var availableModels: [ModelInfo] {
        (engine.account != nil ? engine.models : [])
            + (claude.loggedIn ? ModelInfo.claudeHarness : [])
            + (hasLocalModel ? [ModelInfo.localModel(localModel)] : [])
    }

    var model: ModelInfo? {
        let all = availableModels
        if let id = modelID, let found = all.first(where: { $0.id == id }) { return found }
        if let def = engine.defaultModel, let found = all.first(where: { $0.id == def }) { return found }
        return all.first
    }
    var modelName: String { model?.name ?? modelID ?? engine.defaultModel ?? "Default model" }
    /// The official harness running the currently selected search model ("Codex" or "Claude Code").
    var activeHarnessName: String { ModelInfo.harnessName(model?.id ?? modelID ?? "") }
    var secondModelName: String { opinionChoices.first { $0.id == secondModelID }?.name ?? "Choose a model" }
    var activeEffort: String? {
        guard let model, !model.efforts.isEmpty else { return nil }
        if let effort, model.efforts.contains(effort) { return effort }
        return model.defaultEffort ?? model.efforts.first
    }

    init(startEngine: Bool = true) {
        route = store.current == nil ? .home : .chat
        chat.engine = engine
        chat.claude = claude
        chat.local = local
        chat.claudeBinary = { [weak self] in self?.setup.claude }
        chat.toolsBinary = { [weak self] in self?.setup.toolsBinary ?? "" }
        chat.agentBinary = { [weak self] in self?.setup.agentBinary ?? "" }
        chat.localBaseURL = { [weak self] in self?.localBaseURL ?? "" }
        chat.pathEnv = { [weak self] in self?.setup.path ?? "/usr/bin:/bin" }
        chat.model = { [weak self] in self?.model }
        chat.modelID = { [weak self] in self?.model?.id ?? self?.modelID }
        claude.onNotification = { [weak self] method, params in self?.chat.handle(method, params) }
        local.onNotification = { [weak self] method, params in self?.chat.handle(method, params) }
        chat.onUntitled = { [weak self] chat, text in self?.nameLater(chat, text) }
        // A run that ends, however it ends, leaves the research record up to date. No model is used.
        // When the person stopped it, the record also says which stage it was on.
        chat.onRunEnded = { [weak self] thread, folder, stopped in
            guard let self else { return }
            let stage = stopped ? self.stage(of: thread).title : nil
            Task { @MainActor in
                await self.updateRecord(of: folder, stoppedDuring: stage)
            }
        }
        chat.onGoalEnded = { [weak self] thread, status in
            Task { @MainActor in await self?.searchEnded(thread, status) }
        }
        chat.onProjectMade = { [weak self] path in self?.store.register(path: path) }
        chat.onAreaSummarized = { [weak self] thread, path in
            // During a timed session each star gets its second opinion when its summary is written, not when the session ends.
            guard let self, thread == UserDefaults.standard.string(forKey: "timedThread") else { return }
            self.askSkyOpinions(in: [path])
        }
        chat.effort = { [weak self] in
            guard let self, let effort = self.effort, self.model?.efforts.contains(effort) == true else { return nil }
            return effort
        }
        chat.instructions = { [weak self] in
            guard let self else { return "" }
            let shared = "Keep replies short and plain. Keep a plan for anything with more than two stages."
            if let project = self.store.current {
                return self.setup.skill + "\n\nYou are running inside the AstroHunter app. The open project folder is \(project.path). "
                    + "Pass that path as the project argument to every astrohunter tool. "
                + "Write the search report (write_report) only in a whole search, when asked to report back; after a single step, "
                + "end with write_summary. "
                    + "The person sees the Sky page, the case record and the notes beside this chat, so do not paste images or file contents. "
                    + "Do not record a second opinion yourself: the person asks a different model for it from the record. " + shared
            }
            return self.setup.skill + "\n\nYou are running inside the AstroHunter app and no project is open. Help the person choose "
                + "a star or field to look at, or answer their question: find_target looks a target up, target_coverage says which "
                + "TESS sectors and NEOWISE seasons hold it, and suggest_two_dip_targets lists published two-dip stars worth testing. "
                + "Once the person has chosen a target, make its project with start_target; it goes inside \(Paths.projectsHome.path) "
                + "and appears in the sidebar. Only if the person says they want to work out of their GitHub folder, pass that folder. " + shared
        }
        chat.timedInstructions = { [weak self] in
            (self?.setup.skill ?? "") + "\nThis is a timed research session. It starts in the project of its first star: \(self?.store.current?.path ?? "the open project"). Each star has a project of its own: make the next one with start_target, and pass each star's own folder as the project argument to every astrohunter tool about it. End each star with write_summary in its project."
                + " Do not record a second opinion yourself: AstroHunter asks a different model about each star once you write its summary."
                + " Continue independently through the deadline. A check you cannot finish is noted as open, never a reason to stop. Never decide: a person decides every star."
        }
        chat.onToolFinished = { [weak self] tool, args in
            guard let self else { return }
            self.store.reloadIfChanged()
            // Follow the agent to web pages it reads. A page the person saved is a file name, so it stays put.
            if tool == "read_source", let url = (args["url"] as? String).flatMap(URL.init),
               ["http", "https"].contains(url.scheme?.lowercased() ?? "") { self.browserURL = url }
        }
        engine.onEnded = { [weak self] in
            guard let self else { return }
            self.chat.handleCodexEnded()
            self.titleJobs.removeAll()
            self.titling = false
            self.checkJobs.removeAll()
        }
        engine.onNotification = { [weak self] method, params in
            guard let self else { return }
            if let thread = params["threadId"] as? String, let model = self.checkJobs[thread] {
                if method == "item/completed", let item = params["item"] as? JSON, item["type"] as? String == "agentMessage" {
                    self.modelCheck[model] = (true, String((item["text"] as? String ?? "").prefix(160)))
                } else if method == "turn/completed" {
                    self.checkJobs[thread] = nil
                    if let failure = ((params["turn"] as? JSON)?["error"] as? JSON)?["message"] as? String {
                        self.modelCheck[model] = (false, ProjectOverview.shortReason(EngineError.plain(failure)))
                        self.secondFailed[model] = failure
                    } else if self.modelCheck[model]?.text == "Asking…" {
                        self.modelCheck[model] = (false, "It finished without a reply.")
                    } else {
                        self.secondFailed[model] = nil
                    }
                }
                return
            }
            if let thread = params["threadId"] as? String, let chat = self.titleJobs[thread] {
                if method == "item/completed", let item = params["item"] as? JSON, item["type"] as? String == "agentMessage" {
                    self.titleReplies[thread] = item["text"] as? String
                } else if method == "turn/completed" {
                    self.titleJobs[thread] = nil
                    let name = Self.cleanTitle(self.titleReplies.removeValue(forKey: thread) ?? "")
                    Task { @MainActor in
                        if !name.isEmpty { await self.chat.setTitle(chat, name) }
                        self.nextTitle()
                    }
                }
                return
            }
            self.chat.handle(method, params)
        }
        engine.onServerRequest = { [weak self] id, method, params in
            guard let self else { return }
            self.chat.handleRequest(id, method, params)
        }
        if startEngine { Task { await boot() } }
    }

    /// True when the app can open its main screens: either Codex is up or direct tools + Claude Code are ready.
    var appReady: Bool { engine.ready || (engine.toolsReady && (claude.ready || searchesFromClaude || hasLocalModel)) }

    private var bootTask: Task<Void, Never>?

    /// Find the engine and the tools, then start the direct tools server and (when present) Codex.
    func boot() async {
        if let existing = bootTask {
            await existing.value
            return
        }
        let task = Task { @MainActor in
            await self.bootNow()
        }
        bootTask = task
        await task.value
        if bootTask == task { bootTask = nil }
    }

    private func bootNow() async {
        Task { await Updates.shared.check() }
        Task { await checkArchives() }
        Perf.rehearseNotice()
        starting = true
        let launched = Date()
        Perf.startWatching()
        Perf.label = "launch"
        let quick = setup.restore()
        if !quick { await setup.detect() }
        // After an update the tools may need new parts. Fetch them without asking, since nothing else works until then.
        if onboarded, !setup.toolsReady, setup.uv != nil, setup.toolsSource != nil { await setup.prepareTools() }
        await claude.refreshAuth(claude: setup.claude)
        if setup.toolsReady {
            await engine.startTools(toolsBinary: setup.toolsBinary, path: setup.path)
        }
        if let codex = setup.codex, setup.toolsReady {
            await engine.start(codex: codex, toolsBinary: setup.toolsBinary, path: setup.path, extraServers: toolServers)
        }
        refreshAPIKeys()
        if appReady {
            reconcileModels()
            if engine.ready {
                if let read = try? await engine.request("account/rateLimits/read"), let limits = read["rateLimits"] as? JSON {
                    chat.usageLeft = ChatModel.left(limits)
                }
            }
            // After a restart, come back to the chat that was open.
            let open = (chat.threads + chat.generalThreads).first { $0.id == chat.active }
            await chat.open(project: store.current?.path)
            if let project = store.current { store.open(project) }
            if let open { await chat.select(open) }
            if engine.ready { chat.timed.restore() }
            Perf.log("launch: tools and chats ready in \(Int(Date().timeIntervalSince(launched) * 1000)) ms")
            Perf.label = "idle"
            if engine.ready { Task { @MainActor in await chat.prefetchRecent() } }
            if Perf.tour { Task { @MainActor in await measureTour() } }
            // For checks: open AstroHunter.app --args -openProject <folder> -openTab Notes opens that project on that tab.
            let arguments = UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)
            if let folder = arguments["openProject"] as? String {
                store.register(path: folder)
                if let project = store.project(at: folder) {
                    self.open(project)
                    if let name = arguments["openTab"] as? String, let tab = WorkTab(rawValue: name) { self.tab = tab }
                    // For checks: -openDecide YES opens the star's decision on its Sky page.
                    if (arguments["openDecide"] as? String) == "YES" { self.openDecide() }
                }
            }
            // For checks: -openPage settings (or toolbox, new, home, welcome, scorecard) opens that page at launch, -settingsPart "Data and keys"
            // picks the part of Settings, -hideSidebar YES hides the sidebar, and -windowSize 1440x900 sizes the window.
            if let part = (arguments["settingsPart"] as? String).flatMap(SettingsSection.init(rawValue:)) { settingsSection = part }
            if (arguments["hideSidebar"] as? String) == "YES" { sidebarVisible = false }
            switch arguments["openPage"] as? String {
            case "settings": show(.settings)
            case "toolbox": show(.toolbox)
            case "new": startProject()
            case "lookup": whatIs(arguments["target"] as? String ?? "TIC 1504460")
            case "home": goHome()
            case "chat": newChat()
            case "welcome": showWelcome = true
            case "scorecard": goHome(); testPicking = true
            default: break
            }
            if let size = (arguments["windowSize"] as? String)?.split(separator: "x").compactMap({ Double($0) }), size.count == 2,
               let window = NSApp.windows.first(where: { $0.isVisible && $0.canBecomeMain }) {
                let top = Double(window.screen?.visibleFrame.maxY ?? 900)
                window.setFrame(NSRect(x: 0, y: top - size[1], width: size[0], height: size[1]), display: true)
            }
            // A scripted run (open AstroHunter.app --args -startTimedResearch 120) starts a timed session on its own.
            // The argument lives only for this launch, so nothing is saved.
            let minutes = UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)["startTimedResearch"]
            if let minutes = (minutes as? String).flatMap(Int.init) ?? minutes as? Int, minutes > 0 { startTimedResearch(minutes: minutes) }
        }
        starting = false
        // Started from what the last check found: check again now, for the next start and for Settings.
        if quick {
            await setup.detect()
            await claude.refreshAuth(claude: setup.claude)
            refreshAPIKeys()
        }
    }

    // MARK: moving around

    func goHome() {
        sidebarPeek = false
        store.close()
        route = .home
        Task { @MainActor in await chat.open(project: nil) }
    }

    /// Open a project, and with a chat given, show that chat once the project's chat list is open.
    func open(_ project: ProjectRef, showing thread: ChatThread? = nil) {
        sidebarPeek = false
        if route == .home { chat.draft = "" }   // what was typed on Home was for Home, not for this project's chat
        store.open(project)
        route = .chat
        tab = .map
        Task { @MainActor in
            await chat.open(project: project.path)
            if let thread { await chat.select(thread) }
        }
        // Bring the research record up to date (and give an older project its method and history). No model is used.
        Task { @MainActor in await updateRecord(of: project.path) }
    }

    /// Rebuild a project's research record through the tools.
    func updateRecord(of path: String, stoppedDuring stage: String? = nil) async {
        var arguments: JSON = ["project": path]
        if let stage { arguments["stopped_during"] = stage }
        guard engine.toolsReady, (try? await engine.callTool("document_project", arguments)) != nil else { return }
        if store.current?.path == path { MarkdownText.warm(path + "/RESEARCH.md") }
    }

    func showNotes(_ part: String, file: String? = nil) {
        notesPart = part
        notesFile = file
        tab = .notes
        route = .chat
        if layout == .chat { layout = .split }
    }

    func openChat(_ thread: ChatThread, in project: ProjectRef?) {
        sidebarPeek = false
        if layout == .workspace { layout = .split }
        route = .chat
        // Coming back to the chat that is already open keeps what is on screen, including a run in progress.
        if thread.id == chat.active, project?.path == store.current?.path { return }
        Task { @MainActor in
            if project?.path != store.current?.path {
                if let project { store.open(project) } else { store.close() }
                await chat.open(project: project?.path)
            }
            await chat.select(thread)
        }
    }

    /// New chat in the sidebar, the menu and the command list starts a chat in no project, wherever you are. A project's
    /// own row (and /new inside it) starts one in that project; the composer's Project menu moves an empty chat either way.
    func newChat(inProject: Bool = false) {
        sidebarPeek = false
        if layout == .workspace { layout = .split }
        if !inProject, store.current != nil {
            store.close()
            Task { @MainActor in await chat.open(project: nil) }
        } else {
            chat.newChat()
        }
        route = .chat
    }

    /// Where Settings was opened from, so the gear pressed again (or Escape) goes back there.
    private var beforeSettings: Route = .home

    /// The Settings gear: opens Settings, and pressed again goes back where you were.
    func toggleSettings() {
        if route == .settings { closeSettings() } else { show(.settings) }
    }

    func closeSettings() {
        guard route == .settings else { return }
        route = beforeSettings == .settings ? .home : beforeSettings
    }

    func show(_ page: Route) {
        sidebarPeek = false
        if page == .settings, route != .settings { beforeSettings = route }
        // Toolbox in the sidebar always lands on a tab's first page, so it is a way back from any detail.
        if page == .toolbox { toolboxDetail = nil }
        route = page
    }

    func showRecords() {
        tab = .records
        route = .chat
        if layout == .chat { layout = .split }
    }

    /// Whether a model can answer: Codex is signed in, Claude Code is signed in, or a local model server is configured.
    var modelReady: Bool { (engine.ready && engine.account != nil) || (claude.ready && setup.toolsReady) || (hasLocalModel && setup.toolsReady) }

    /// On a first run, fetch what is missing without a press: the engine, then the tools, then start the engine so a
    /// sign-in can follow. A step that failed waits for its Try again in the checklist.
    func getReady() async {
        // The check of this Mac at launch has to finish first: before it has, the engine only looks missing.
        while starting { try? await Task.sleep(for: .milliseconds(200)) }
        if setup.codex == nil, !setup.engineBusy, setup.engineProblem == nil { await setup.installEngine() }
        if !setup.toolsReady, !setup.toolsBusy, setup.uv != nil, setup.toolsSource != nil, setup.toolsProblem == nil {
            await setup.prepareTools()
        }
        if setup.toolsReady, !starting, (!engine.directToolsReady || (setup.codex != nil && !engine.running)) { await boot() }
    }

    func finishOnboarding() {
        onboarded = true
        showWelcome = false
        UserDefaults.standard.set(true, forKey: "onboarded")
    }

    // MARK: projects

    func startProject(from point: StartingPoint = StartingPoints.own) {
        sidebarPeek = false
        draftProject = point
        route = .newProject
    }

    /// The folder a new project of this name would get: in ~/AstroHunter, or in the GitHub folder when the person asked,
    /// with a number added if the name is taken. A folder already there is never reused.
    static func folder(for name: String, inGitHub: Bool) -> String {
        let base = inGitHub ? Paths.githubHome : Paths.projectsHome
        let slug = name.lowercased().map { $0.isLetter || $0.isNumber ? String($0) : "-" }.joined()
            .split(separator: "-").joined(separator: "-")
        let stem = slug.isEmpty ? "project" : slug
        var path = base.appendingPathComponent(stem).path
        var n = 2
        while FileManager.default.fileExists(atPath: path) {
            path = base.appendingPathComponent("\(stem)-\(n)").path
            n += 1
        }
        return path
    }

    /// Move a general chat into a project and open the project with the chat on screen. Returns whether it moved.
    @discardableResult
    func carry(_ source: String, into path: String) async -> Bool {
        store.register(path: path)
        let path = store.project(at: path)?.path ?? path
        var moved: ChatThread?
        var problem: String?
        let name = store.project(at: path)?.name
        do { moved = try await chat.move(source, into: path, projectName: name) } catch { problem = error.localizedDescription }
        if let project = store.project(at: path) {
            sidebarPeek = false
            store.open(project)
            route = .chat
            tab = .map
            await chat.open(project: path)
            if let moved { await chat.select(moved) }
            Task { @MainActor in await updateRecord(of: path) }
        }
        if let problem {
            chat.note("The project is ready, but the chat could not be moved into it: \(problem). It is still under Chats.")
        }
        return moved != nil
    }

    /// Bring the general chat on screen into a project it made (the agent's start_target), with the chat as its first record.
    func bringChat(into path: String) {
        guard store.current == nil, let id = chat.active else {
            store.register(path: path)
            if let project = store.project(at: path) { open(project) }
            return
        }
        let title = chat.generalThreads.first { $0.id == id }?.title ?? "Chat"
        let conversation = ChatTranscript.conversation(chat.items)
        Task { @MainActor in
            _ = try? await engine.callTool("start_from_chat", ["project": path, "chat_title": title, "conversation": conversation])
            await carry(id, into: path)
        }
    }

    /// Start a project on a star or position typed or clicked elsewhere: New project opens with it looked up.
    func startProject(at place: String) {
        let name = place.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        startProject(from: StartingPoint(id: "typed-" + name, search: name))
    }

    /// Make a project from the general chat on screen. A chat that already made one moves into it; otherwise the agent
    /// is asked to make the project for the target the chat settled. An empty chat just opens New project.
    func makeProject() {
        guard store.current == nil else { return }
        guard chat.active != nil, chat.items.contains(where: { $0.kind == .user }) else { startProject(); return }
        if let made = chat.items.last(where: { $0.projectPath != nil })?.projectPath,
           FileManager.default.fileExists(atPath: made + "/PROJECT.md") {
            bringChat(into: made)
            return
        }
        ask("Make this chat's target a project: call start_target with the star we settled and the question. If the target is not settled yet, ask me for it.")
    }

    func chooseProjectFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.message = "Choose an AstroHunter project folder (one that contains PROJECT.md)."
        if panel.runModal() == .OK, let url = panel.url {
            store.register(path: url.path)
            if let project = store.project(at: url.path) { open(project) }
        }
    }

    /// Save a project as a zip to hand to someone else: its records, notes, sources, reports and history, without the
    /// downloaded data or anything under private/. The research record is brought up to date first.
    /// Returns what happened in plain words, or nil when the person cancelled. Unless quiet, a failure is shown in an alert.
    @discardableResult
    func exportProject(_ project: ProjectRef? = nil, quiet: Bool = false) async -> String? {
        guard let project = project ?? store.current else { return nil }
        let folder = URL(fileURLWithPath: project.path)
        let name = folder.lastPathComponent
        let panel = NSSavePanel()
        panel.nameFieldStringValue = name + ".zip"
        panel.allowedContentTypes = [.zip]
        panel.message = "The case record, notes and reports, with the archive files, so it can be checked offline."
        guard panel.runModal() == .OK, let out = panel.url else { return nil }
        if engine.toolsReady { _ = try? await engine.callTool("document_project", ["project": project.path]) }
        try? FileManager.default.removeItem(at: out)
        // The case goes with its archive files, so a colleague can check every measurement offline against its SHA-256.
        // The files are public and a position is the target's name, so nothing there is private.
        let leaveOut = ["\(name)/private/*", "\(name)/data/stacks-*", "*.DS_Store"]
        let zip = await Shell.run("/usr/bin/zip", ["-r", "-q", out.path, name, "-x"] + leaveOut,
                                  in: folder.deletingLastPathComponent().path)
        if zip.code == 0 {
            NSWorkspace.shared.selectFile(out.path, inFileViewerRootedAtPath: "")
            return "Saved \(out.lastPathComponent): the case record, notes, reports and history, with the archive files it measured, and nothing from private/."
        }
        let problem = "Could not make the zip. \(zip.out.trimmingCharacters(in: .whitespacesAndNewlines))"
        if !quiet {
            let alert = NSAlert()
            alert.messageText = "The project was not exported"
            alert.informativeText = problem
            alert.runModal()
        }
        return problem
    }

    /// Where publishing the open project stands. It shows as a panel on the project's overview, one step at a time.
    enum PublishStep: Equatable {
        case checking, blocked([String]), confirm(name: String), working(String), done(String), failed(String)
    }

    /// Publish the open project to a private GitHub repository, only ever on the person's press. This checks that no
    /// location would leave this Mac and then asks, in the overview's panel. A project already published just pushes.
    func beginPublish() async {
        guard let project = store.current else { return }
        let path = project.path
        publishing = (path, .checking)
        func set(_ step: PublishStep) { if publishing?.path == path { publishing = (path, step) } }
        guard engine.toolsReady, (try? await engine.callTool("document_project", ["project": path])) != nil,
              let reply = try? await engine.callTool("check_before_publishing", ["project": path]),
              let info = (try? JSONSerialization.jsonObject(with: Data(reply.utf8))) as? JSON else {
            return set(.failed("AstroHunter could not check the project first. Try again once the engine is running."))
        }
        let problems = info["problems"] as? [String] ?? []
        guard problems.isEmpty else { return set(.blocked(problems)) }
        if let remote = info["remote"] as? String, !remote.isEmpty {
            set(.working("Sending the new history to GitHub"))
            let push = await Shell.run("/usr/bin/git", ["push", "-q", "origin", "HEAD"], env: publishEnv, in: path)
            return set(push.code == 0 ? .done("The new history is on GitHub. private/ and data/ stayed on this Mac.")
                                      : .failed(push.out.trimmingCharacters(in: .whitespacesAndNewlines)))
        }
        guard let gh = githubTool else {
            return set(.failed("Publishing needs GitHub's command-line tool, gh. Install it from cli.github.com, then run "
                               + "\"gh auth login\" in Terminal once."))
        }
        // Signed in, and a name not already used on the account, so the confirmation names the repository it will make.
        let user = await Shell.run(gh, ["api", "user", "--jq", ".login"], env: publishEnv)
        let login = user.out.trimmingCharacters(in: .whitespacesAndNewlines)
        guard user.code == 0, !login.isEmpty, !login.contains(" ") else {
            return set(.failed("gh is not signed in to GitHub on this Mac. Run \"gh auth login\" in Terminal once, then press Publish again."))
        }
        let base = URL(fileURLWithPath: path).lastPathComponent
        var name = base, n = 2
        while n < 50, await Shell.run(gh, ["repo", "view", "\(login)/\(name)", "--json", "name"], env: publishEnv).code == 0 {
            name = "\(base)-\(n)"
            n += 1
        }
        set(.confirm(name: name))
    }

    /// Open the project's overview, where publishing shows its panel, and start: from /publish or the sidebar.
    func showPublishing() {
        guard store.current != nil else { return }
        route = .chat
        if layout == .workspace { layout = .split }
        if chat.active != nil { chat.newChat() }
        Task { @MainActor in await beginPublish() }
    }

    /// The person pressed Publish privately in the panel.
    func confirmPublish() async {
        guard let (path, step) = publishing, case .confirm(let name) = step, let gh = githubTool else { return }
        publishing = (path, .working("Making the private repository"))
        let made = await Shell.run(gh, ["repo", "create", name, "--private", "--source", path, "--remote", "origin", "--push"],
                                   env: publishEnv, in: path)
        guard publishing?.path == path else { return }
        publishing = (path, made.code == 0 ? .done("Published privately. Only you can see it until you change that on GitHub.")
                                           : .failed(made.out.trimmingCharacters(in: .whitespacesAndNewlines)))
    }

    private var githubTool: String? {
        ["/opt/homebrew/bin/gh", "/usr/local/bin/gh", Paths.home + "/.local/bin/gh"].first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    private var publishEnv: [String: String] { ProcessInfo.processInfo.environment.merging(["PATH": setup.path]) { _, new in new } }

    // MARK: workflows

    /// Whether a workflow can run now, and a short note on where it stands.
    func state(of flow: ToolGuide.Workflow) -> (ready: Bool, note: String) {
        guard flow.scope == .project else { return (true, "") }
        guard store.current != nil else { return (false, "Needs a project") }
        if flow.id == "full", runningSearch != nil { return (false, "Running now") }
        // A star's project keeps its own record in case/; its steps are always open, and the Sky page shows where it stands.
        return (flow.id != "second", flow.id == "second" ? "From the Sky page" : "")
    }

    /// From a card: show what a way to start will do, so nothing begins until Start is pressed. The map needs no asking.
    func preview(_ flow: ToolGuide.Workflow) {
        guard state(of: flow).ready else { return }
        if flow.id == "choose" { run(flow) } else { previewing = flow }
    }

    func run(_ flow: ToolGuide.Workflow) {
        guard state(of: flow).ready else { return }
        // Choosing a place is done on the map, not in a chat.
        if flow.id == "timed-research" { previewing = flow; return }
        if flow.id == "choose" { startProject(); return }
        if flow.scope == .general, store.current != nil { store.close() }
        if flow.scope == .general, chat.project != nil || route != .chat {
            // From a project, or from Home, the Toolbox or Settings, a workflow that needs no project starts a chat of its own.
            route = .chat
            Task { @MainActor in
                await chat.open(project: nil)
                await chat.send(flow.prompt, title: flow.title)
            }
        } else if flow.id == "full" {
            // A whole search runs as a goal, so the engine keeps taking turns until the report is written.
            route = .chat
            if layout == .workspace { layout = .split }
            chat.newChat()
            let path = store.current?.path
            Task { @MainActor in
                await chat.setGoal(flow.prompt, title: flow.title)
                if let id = chat.active, let path, chat.running { investigating[id] = path }
            }
        } else {
            ask(flow.prompt, title: flow.title)
        }
    }

    /// Unattended multi-hour Find something sessions require Codex signed in with a pay-as-you-go OpenAI API key
    /// so consumer ChatGPT subscriptions stay strictly interactive (SAFE_LOOP S4).
    nonisolated static func canRunTimedResearch(isAPIKey: Bool) -> Bool { isAPIKey }
    var timedResearchAllowed: Bool { Self.canRunTimedResearch(isAPIKey: engine.isAPIKey) }
    /// True when the top second-opinion model runs over a direct official API or local server rather than a ChatGPT plan.
    var hasDirectSecondOpinion: Bool { secondOpinionModels.first.map(ModelInfo.viaDirectAPI) == true }

    /// A timed session works inside one project of its own: made here, empty, then named by the agent after the region
    /// it chooses, with every area it searches added to it. Its chat lives in that project.
    func startTimedResearch(minutes: Int) {
        guard minutes > 0, let flow = ToolGuide.workflows.first(where: { $0.id == "timed-research" }) else { return }
        guard timedResearchAllowed else {
            previewing = nil
            route = .chat
            chat.note("Unattended multi-hour sessions require Codex to be signed in with an OpenAI API key, not a consumer ChatGPT subscription. Open Settings, Account and models to sign in with a key, or run an interactive search while you watch.")
            return
        }
        if let left = chat.usageLeft, left < TimedResearch.usageFloor {
            previewing = nil
            route = .chat
            chat.note("Only \(left)% of the account's usage is left, so a session would stop almost at once. Try again after it resets.")
            return
        }
        previewing = nil
        route = .chat
        if layout == .workspace { layout = .split }
        let end = Date().addingTimeInterval(TimeInterval(minutes) * 60)
        Task {
            // The session starts on the first published two-dip star that has no project here yet; the agent moves on from it.
            let path: String
            do {
                let listed = Engine.rows(try await engine.callTool("suggest_two_dip_targets", ["count": 20]))
                let known = Set(store.projects.map { URL(fileURLWithPath: $0.path).lastPathComponent })
                let stars = ((listed.first?["targets"] as? [JSON]) ?? []).compactMap { $0["tic"] as? String }
                guard let tic = stars.first(where: { !known.contains("tic-" + $0) }) ?? stars.first else {
                    chat.note("No star to start from: the published list came back empty.")
                    return
                }
                let made = Engine.rows(try await engine.callTool("start_target", [
                    "query": "TIC " + tic, "question": "Does a later TESS sector show a dip one of its orbits predicts?",
                ]))
                guard let folder = made.first?["project"] as? String else {
                    chat.note("The session's project could not be made: \(made.first?["detail"] as? String ?? "the star was not found")")
                    return
                }
                path = folder
            } catch {
                let tools = error.localizedDescription.lowercased().contains("mcp")
                chat.note(tools ? "The astronomy tools did not start, so the session could not begin. Restart AstroHunter; if it happens again, Settings shows what went wrong."
                                : "The session's project could not be made: \(error.localizedDescription)")
                return
            }
            store.register(path: path)
            guard let project = store.project(at: path) else { return }
            store.open(project)
            tab = .map
            await chat.open(project: path)
            let objective = flow.prompt + " The deadline is " + ISO8601DateFormatter().string(from: end)
                + ". Save progress after every pass, including the next action and the strongest competing star. Use the existing session records after any interruption."
            await chat.setGoal(objective, title: flow.title, deadline: end)
            if let id = chat.active {
                UserDefaults.standard.set(id, forKey: "timedThread")
                UserDefaults.standard.set(path, forKey: "timedProject")
                UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: "timedStart")
            }
        }
    }

    // MARK: find and report back

    /// The whole search running in the open project, if there is one: the chat it runs in.
    var runningSearch: String? {
        guard let path = store.current?.path else { return nil }
        // A goal takes turn after turn, so it counts as running between turns too.
        return investigating.first { $0.value == path && (chat.goals.contains($0.key) || chat.live[$0.key] != nil) }?.key
    }

    /// The stage a run is on: from the last tool its agent called, or else from what the project still lacks.
    func stage(of thread: String) -> (number: Int, title: String, icon: String) {
        // The furthest stage the run's tools have reached says where it is.
        let index = min(chat.furthest[thread] ?? 0, ToolGuide.stages.count - 1)
        return (index + 1, ToolGuide.stages[index].title, ToolGuide.stages[index].icon)
    }

    /// The newest search report in the open project.
    var latestReport: String? {
        guard let root = store.current?.path else { return nil }
        let files = ((try? FileManager.default.contentsOfDirectory(atPath: root + "/reports")) ?? []).filter { $0.hasSuffix("-search-report.md") }
        return files.sorted().last.map { root + "/reports/" + $0 }
    }

    /// A whole search's goal has stopped being worked on. Unless the person stopped it, report what there is.
    private func searchEnded(_ thread: String, _ status: String) async {
        // A timed session that is over (its timer gone, its goal no longer worked on): every find it made gets a second
        // opinion, since the agent may not record one itself and the person should not have to ask project by project.
        if thread == UserDefaults.standard.string(forKey: "timedThread"), status != "active", chat.timed.model(for: thread) == nil {
            UserDefaults.standard.removeObject(forKey: "timedThread")
            UserDefaults.standard.removeObject(forKey: "timedProject")
            let start = Date(timeIntervalSince1970: UserDefaults.standard.double(forKey: "timedStart"))
            let touched = store.projects.map(\.path).filter { path in
                (FileInfo.modified(path + "/case/reveals") ?? .distantPast) >= start
            }
            if !touched.isEmpty {
                chat.note("The session is over. AstroHunter is asking a second model about the \(touched.count) star\(touched.count == 1 ? "" : "s") it revealed.")
                Notify.say("The session is over", "It worked on \(touched.count) star\(touched.count == 1 ? "" : "s"). Second opinions are being asked for.")
                askSkyOpinions(in: touched)
            }
            return
        }
        guard let path = investigating.removeValue(forKey: thread), status != "paused" else { return }
        if status != "complete", chat.active == thread {
            let why = ["usageLimited": "the account's usage ran out", "budgetLimited": "it reached its limit"][status] ?? "the agent could not go on"
            chat.note("The search stopped before it finished: \(why). The report covers what was done up to here.")
        }
        store.reloadIfChanged()
        // AstroHunter asks a different model about the revealed find itself, then writes the report.
        // Consumer ChatGPT plans are not auto-flooded with background second opinions without a direct API key or local server (SAFE_LOOP S4).
        if !secondOpinionModels.isEmpty, (!engine.isChatGPTSubscription || hasDirectSecondOpinion), SkyCase.read(path)?.reveals.isEmpty == false {
            reportAfterLooks = path
            if let problem = await askSkyOpinion(path) { chat.note(problem + ". The report says what is missing.") }
            reportAfterLooks = nil
        }
        await writeReport(path)
    }

    /// Ask the second-opinion models in Settings, in order, until one that did not make the star's prediction answers.
    /// Returns what went wrong, or nil when an opinion was recorded.
    /// Second opinions on the stars a timed session revealed, one after another, each with its record brought up to date.
    func askSkyOpinions(in paths: [String]) {
        guard !secondOpinionModels.isEmpty, !engine.isChatGPTSubscription || hasDirectSecondOpinion else { return }
        let unique = paths.filter { !opinionInFlight.contains($0) }
        guard !unique.isEmpty else { return }
        unique.forEach { opinionInFlight.insert($0) }
        Task { @MainActor in
            defer { unique.forEach { opinionInFlight.remove($0) } }
            for path in unique where SkyCase.read(path)?.reveals.isEmpty == false {
                if let problem = await askSkyOpinion(path) { chat.note(problem) }
                await updateRecord(of: path)
            }
        }
    }

    @Published private var activeOpinions = 0
    private var opinionInFlight: Set<String> = []

    func askSkyOpinion(_ root: String) async -> String? {
        activeOpinions += 1
        defer { activeOpinions -= 1 }
        let models = secondOpinionModels.map { "\($0)=\(secondOpinionLabel($0))" }.joined(separator: "|")
        do {
            let reply = try await engine.callTool("ask_sky_opinion", ["project": root, "models": models])
            let parsed = (try? JSONSerialization.jsonObject(with: Data(reply.utf8))) as? JSON
            guard parsed?["opinion"] is NSNull || parsed?["opinion"] == nil else { return nil }
            let why = ((parsed?["tried"] as? [JSON]) ?? []).compactMap { $0["reason"] as? String }.first ?? "no model answered"
            return "No second opinion: \(why)"
        } catch { return "The second opinion was not asked: \(error.localizedDescription)" }
    }

    /// Rebuild the search report from the project's records and show it, when its project is the one open.
    /// The agent's own advice in it is kept.
    func writeReport(_ path: String) async {
        guard engine.toolsReady, let reply = try? await engine.callTool("write_report", ["project": path]),
              let info = (try? JSONSerialization.jsonObject(with: Data(reply.utf8))) as? JSON, let file = info["written"] as? String else { return }
        Notify.say("The search report is ready", store.projects.first { $0.path == path }?.name ?? "A project")
        store.reloadIfChanged()
        if store.current?.path == path {
            tab = .map
            reportShown = path + "/" + file
        }
    }

    /// Put a request in the message box of a new chat, for the person to change or send.
    /// The chat belongs to the open project when there is one, since most requests are about it.
    /// An example says what it is ("A request to try with Gmail"): the message box then says so, and the text does not
    /// follow the person into another chat.
    func draft(_ text: String, about: String? = nil) {
        sidebarPeek = false
        route = .chat
        if layout == .workspace { layout = .split }
        Task { @MainActor in
            if store.current == nil { await chat.open(project: nil) } else { chat.newChat() }
            chat.draft = text
            chat.example = about.map { ($0, text) }
        }
    }

    /// Ask a question that belongs to no project, in a new general chat.
    func askGeneral(_ text: String) {
        sidebarPeek = false
        route = .chat
        Task { @MainActor in
            if store.current != nil { store.close() }
            await chat.open(project: nil)
            await chat.send(text)
        }
    }

    /// Send a message to the agent, making sure the chat is on screen.
    func ask(_ text: String, title: String? = nil) {
        sidebarPeek = false
        route = .chat
        if layout == .workspace { layout = .split }
        Task { @MainActor in await chat.send(text, title: title) }
    }

    /// Open Decide, on one find when it is given.
    /// A star is decided on its Sky page, with its windows, pixels and reasons in view.
    func openDecide() {
        showDecision()
    }

    func showDecision() {
        reviewing = false
        route = .chat
        tab = .map
        if layout == .chat { layout = .split }
        scrollToDecision += 1
    }

    /// A short Decide session: the strongest twenty finds that need a person.

    /// Open a project on its Sky page's decision.
    func decide(in project: ProjectRef) {
        open(project)
        showDecision()
    }

    /// Finds whose close views are being drawn now, so each is asked for once.

    /// Projects whose finds the agent was already asked to suggest decisions for, this session.

    /// The usage left below which second opinions billed to this account wait (EASE_LOOP E1).
    static let opinionFloor = 20

    /// Why second opinions are waiting, when the account they are billed to is nearly used up.
    @Published private(set) var opinionsWaiting: String?

    /// Whether a model draws on the Codex sign-in (rather than a direct Anthropic, OpenAI or local endpoint).
    func onThisAccount(_ model: String) -> Bool { !ModelInfo.viaDirectAPI(model) }

    private var titling = false

    /// Queue a chat for a short name, written by the agent model from the message it began with.
    func nameLater(_ chat: String, _ text: String) {
        guard !titled.contains(chat) else { return }
        titled.insert(chat)
        titleQueue.append((chat, text))
        if !titling && titleJobs.isEmpty { nextTitle() }
    }

    /// Name one chat at a time, so a list of old chats does not send a burst of requests.
    private func nextTitle() {
        guard !titling, titleJobs.isEmpty, !titleQueue.isEmpty else { return }
        let job = titleQueue.removeFirst()
        // Never route Claude or local threads through Codex.
        if ChatModel.isClaudeThread(job.chat) || ChatModel.isLocalThread(job.chat) {
            nextTitle()
            return
        }
        titling = true
        Task { @MainActor in
            var startedID: String?
            for _ in 0..<60 where !engine.ready && starting { try? await Task.sleep(for: .seconds(1)) }
            guard engine.ready, engine.account != nil,
                  let model = engine.models.first(where: { $0.id == self.modelID })
                    ?? engine.models.first(where: { $0.id == engine.defaultModel })
                    ?? engine.models.first else {
                titling = false
                titleQueue.removeAll()
                return
            }
            do {
                var titleParams: JSON = [
                    "cwd": Paths.general.path, "ephemeral": true, "approvalPolicy": "never", "model": model.id,
                ]
                titleParams.merge(engine.sandboxParams(readOnly: true)) { _, new in new }
                let started = try await engine.request("thread/start", titleParams)
                guard let id = (started["thread"] as? JSON)?["id"] as? String else { throw EngineError(message: "No chat was created.") }
                startedID = id
                titleJobs[id] = job.chat
                let prompt = "Write a title of two to five words for a chat that begins with the message below. Use plain words "
                    + "in sentence case (a capital only for the first word and for names), no quotes and no full stop. Reply with the title only and use no tools.\n\nMessage:\n"
                    + String(job.text.prefix(600))
                var params: JSON = ["threadId": id, "model": model.id, "input": [["type": "text", "text": prompt]]]
                if let low = ["minimal", "low"].first(where: model.efforts.contains) { params["effort"] = low }
                _ = try await engine.request("turn/start", params)
                titling = false
            } catch {
                if let startedID { titleJobs.removeValue(forKey: startedID) }
                titling = false
                nextTitle()
            }
        }
    }

    /// Cleanly terminate all child harnesses and MCP server processes on app quit.
    func shutdown() {
        claude.stopAll()
        local.stopAll()
        engine.stop()
        engine.stopTools()
        Media.cleanupTemporaryFrames()
    }

    /// The first line of a model's reply, without quotes or a full stop, at most six words.
    static func cleanTitle(_ reply: String) -> String {
        let line = reply.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
        let bare = line.trimmingCharacters(in: CharacterSet(charactersIn: " \"'*#.`“”‘’"))
        return bare.split(separator: " ").prefix(6).joined(separator: " ")
    }



    /// Work a person may leave running: an agent's turn or goal, or a second opinion being asked.
    var working: Bool { !chat.live.isEmpty || !chat.goals.isEmpty || reportAfterLooks != nil || activeOpinions > 0 }

    /// Show the running timed session's chat.
    func showTimedSession() {
        guard let id = UserDefaults.standard.string(forKey: "timedThread") else { return }
        // A session started since sessions got projects of their own runs in its project.
        if let path = UserDefaults.standard.string(forKey: "timedProject"), let project = store.project(at: path) {
            let thread = chat.chats(in: path).first { $0.id == id } ?? ChatThread(id: id, title: "Find something")
            openChat(thread, in: project)
            return
        }
        store.close()
        route = .chat
        Task { @MainActor in
            await chat.open(project: nil)
            for _ in 0..<50 where !chat.generalThreads.contains(where: { $0.id == id }) { try? await Task.sleep(for: .milliseconds(100)) }
            if let thread = chat.generalThreads.first(where: { $0.id == id }) { await chat.select(thread) }
        }
    }

}

extension View {
    func withApp(_ app: AppState) -> some View {
        self.environmentObject(app)
            .environmentObject(app.setup)
            .environmentObject(app.engine)
            .environmentObject(app.claude)
            .environmentObject(app.local)
            .environmentObject(app.store)
            .environmentObject(app.chat)
    }
}

/// Receives files dropped on the Dock icon or opened with AstroHunter, however many arrive at once.
final class AppDelegate: NSObject, NSApplicationDelegate {
    var openFiles: (([URL]) -> Void)?
    var onTerminate: (() -> Void)?

    func application(_ application: NSApplication, open urls: [URL]) { openFiles?(urls.filter(\.isFileURL)) }

    func applicationWillTerminate(_ notification: Notification) { onTerminate?() }

    /// The window comes back where it was closed, on whichever screen. AppKit keeps its frame under "main", but the
    /// SwiftUI window opened on the main screen whatever was kept. A frame on a screen no longer attached is left alone.
    func applicationDidFinishLaunching(_ notification: Notification) {
        DispatchQueue.main.async {
            guard let window = NSApp.windows.first(where: { $0.frameAutosaveName == "main" }),
                  let kept = UserDefaults.standard.string(forKey: "NSWindow Frame main") else { return }
            let numbers = kept.split(separator: " ").compactMap { Double($0) }
            guard numbers.count >= 4 else { return }
            let frame = NSRect(x: numbers[0], y: numbers[1], width: numbers[2], height: numbers[3])
            guard NSScreen.screens.contains(where: { $0.frame.contains(NSPoint(x: frame.midX, y: frame.midY)) }) else { return }
            window.setFrame(frame, display: true)
        }
    }
}

@main
struct AstroHunterApp: App {
    @StateObject private var app = AppState()
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    /// A file dropped on the Dock icon, or opened with AstroHunter, is attached to the message being written.
    private func attach(_ files: [URL]) {
        files.filter(\.isFileURL).forEach { app.chat.attach($0.path) }
        if app.route != .home, app.route != .chat { app.route = .chat }
    }

    var body: some Scene {
        Window("AstroHunter", id: "main") {
            RootView()
                .withApp(app)
                // Set once, on the window. Sheets and popovers take it from the window; set again on each sheet, it
                // made the whole window update when a sheet opened and closed.
                .preferredColorScheme(.dark)
                .frame(minWidth: 560, maxWidth: .infinity, minHeight: 520, maxHeight: .infinity)
                .onOpenURL { attach([$0]) }
                .onAppear {
                    delegate.openFiles = attach
                    let state = app
                    delegate.onTerminate = { [weak state] in state?.shutdown() }
                }
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentMinSize)
        .defaultSize(width: 1380, height: 880)
        .commands {
            CommandGroup(replacing: .appSettings) {
                Button("Settings…") { app.toggleSettings() }.keyboardShortcut(",")
            }
            CommandGroup(replacing: .newItem) {
                Button("New Chat") { app.newChat() }.keyboardShortcut("n")
                Button("New Project…") { app.startProject() }.keyboardShortcut("n", modifiers: [.command, .shift])
                Divider()
                Button("Open Project Folder…") { app.chooseProjectFolder() }.keyboardShortcut("o")
                FileMenuExport(app: app, store: app.store)
            }
            CommandGroup(after: .sidebar) { ViewMenu(app: app) }
            CommandMenu("Project") { ProjectMenu(app: app, store: app.store, chat: app.chat) }
            CommandGroup(replacing: .help) {
                Button("Welcome Guide") { app.showWelcome = true }
                // The first project is TIC 1504460, set up and ready to reveal, as Home's first-visit tile offers.
                Button("Start Your First Project") { app.goHome(); Task { await app.startExample("tic-1504460") } }
                Button("Commands and Shortcuts") { app.route = .chat; app.chat.note(SlashCommands.help) }.keyboardShortcut("/")
                Button("How a Search Works") { UserDefaults.standard.set(ToolboxView.Tab.how.rawValue, forKey: "toolboxPart"); app.show(.toolbox) }
                Divider()
                Link("AstroHunter on GitHub", destination: URL(string: "https://github.com/chrissotraidis/astrohunter")!)
            }
        }
    }
}

// MARK: - The menu bar

/// File › Export Project. A view of its own so it follows the open project.
private struct FileMenuExport: View {
    @ObservedObject var app: AppState
    @ObservedObject var store: ProjectStore

    var body: some View {
        Button { Task { await app.exportProject() } } label: {
            Text("Export Project…")
            if store.current == nil { Text("Open a project first") }
        }
        .keyboardShortcut("e", modifiers: [.command, .shift]).disabled(store.current == nil)
    }
}

/// View: the three layouts, the sidebar, the two ways to find things, the two pages, and text size.
private struct ViewMenu: View {
    @ObservedObject var app: AppState

    var body: some View {
        ForEach(Array(PaneLayout.allCases.enumerated()), id: \.element) { index, layout in
            Toggle((PaneLayout.names[layout] ?? "").titleCased, isOn: Binding(get: { app.layout == layout }, set: { _ in app.layout = layout }))
                .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")))
        }
        Divider()
        Button(app.sidebarVisible ? "Hide Sidebar" : "Show Sidebar") { app.sidebarVisible.toggle() }
            .keyboardShortcut("s", modifiers: [.command, .control])
        Divider()
        Button("Jump To…") { app.jumping = true }.keyboardShortcut("k")
        Button("Find a Chat…") { app.findingChat = true }.keyboardShortcut("f", modifiers: [.command, .shift])
        Divider()
        Button("Home") { app.goHome() }.keyboardShortcut("0")
        Button("Toolbox") { app.show(.toolbox) }.keyboardShortcut("t")
        Divider()
        Button("Bigger Text") { step(1) }.keyboardShortcut("+").disabled(app.textSize == TextSize.all.last?.id)
        Button("Smaller Text") { step(-1) }.keyboardShortcut("-").disabled(app.textSize == TextSize.all.first?.id)
        Picker("Text Size", selection: $app.textSize) {
            ForEach(TextSize.all, id: \.id) { size in Text(size.name).tag(size.id) }
        }
        Divider()
    }

    private func step(_ by: Int) {
        let i = (TextSize.all.firstIndex { $0.id == app.textSize } ?? 1) + by
        guard TextSize.all.indices.contains(i) else { return }
        app.textSize = TextSize.all[i].id
        // Say which size it is, briefly, since the change itself can be small.
        let note = "Text size: \(TextSize.all[i].name)"
        app.sizeNote = note
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1.4))
            if app.sizeNote == note { app.sizeNote = nil }
        }
    }
}

/// Project: each part of a search, the review, the research record, and the folder. An item that cannot run says why.
private struct ProjectMenu: View {
    @ObservedObject var app: AppState
    @ObservedObject var store: ProjectStore
    @ObservedObject var chat: ChatModel

    var body: some View {
        let none = store.current == nil
        ForEach(ToolGuide.workflows.filter { $0.scope == .project }) { flow in
            let state = app.state(of: flow)
            Button { app.run(flow) } label: {
                Text(flow.title.titleCased)
                if !state.ready { Text(state.note == "Done" ? "Nothing left to do" : state.note.isEmpty ? "Not ready yet" : state.note) }
            }
            .disabled(!state.ready)
        }
        Divider()
        Button { app.showDecision() } label: { Text("Decide…") }
            .keyboardShortcut("r").disabled(store.current == nil)
        Button { app.showNotes("record") } label: {
            Text("Research Record")
            if none { Text("Needs a project") }
        }
        .keyboardShortcut("r", modifiers: [.command, .shift]).disabled(none)
        Button { app.reportShown = app.latestReport } label: {
            Text("Search Report")
            if app.latestReport == nil { Text(none ? "Needs a project" : "No report yet") }
        }
        .disabled(app.latestReport == nil)
        Divider()
        Button { if let path = store.current?.path { NSWorkspace.shared.selectFile(nil, inFileViewerRootedAtPath: path) } } label: {
            Text("Show in Finder")
            if none { Text("Needs a project") }
        }
        .disabled(none)
        Divider()
        Button { Task { await chat.stop() } } label: {
            Text("Stop the Run")
            if !chat.running { Text("Nothing is running") }
        }
        .keyboardShortcut(".").disabled(!chat.running)
    }
}

extension String {
    /// Menu-bar capitals: "Run the whole search" becomes "Run the Whole Search".
    var titleCased: String {
        let small: Set<String> = ["a", "an", "the", "and", "or", "of", "to", "in", "on", "for", "by", "at"]
        let words = split(separator: " ").map(String.init)
        return words.enumerated().map { i, word in
            i > 0 && i < words.count - 1 && small.contains(word) ? word : word.prefix(1).uppercased() + word.dropFirst()
        }.joined(separator: " ")
    }
}

struct RootView: View {
    @EnvironmentObject var app: AppState

    var body: some View {
        ZStack {
            Theme.bg.ignoresSafeArea()
            if !app.onboarded || app.showWelcome {
                WelcomeView()
            } else {
                MainView()
            }
        }
        .foregroundStyle(Theme.text)
        .tint(Theme.accent)
        .overlay(alignment: .top) {
            if let note = app.sizeNote {
                Text(note).font(.system(size: 12.5, weight: .medium)).foregroundStyle(Theme.text)
                    .padding(.horizontal, 14).frame(height: 30)
                    .background(Capsule().fill(Theme.pop).shadow(color: .black.opacity(0.35), radius: 10, y: 3))
                    .overlay(Capsule().strokeBorder(Theme.line))
                    .padding(.top, 58)   // aligns under the title bar
                    .transition(.opacity.combined(with: .offset(y: -6)))
                    .accessibilityAddTraits(.updatesFrequently)
            }
        }
        .animation(Motion.ease(0.18), value: app.sizeNote)
    }
}
