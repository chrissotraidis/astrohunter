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
    /// The first-project tutorial: whether its bar is showing, the project it made, how far past the automatic steps
    /// the person has got (4, 5 or 6), and whether it has been finished. Kept between launches.
    @Published var tutorialOn = UserDefaults.standard.bool(forKey: "tutorialOn") {
        didSet { UserDefaults.standard.set(tutorialOn, forKey: "tutorialOn") }
    }
    /// The worked example being set up from Home, while its data downloads.
    @Published var startingExample: String?
    @Published var exampleProblem: String?
    @Published var tutorialProject = UserDefaults.standard.string(forKey: "tutorialProject") {
        didSet { UserDefaults.standard.set(tutorialProject, forKey: "tutorialProject") }
    }
    @Published var tutorialReached = UserDefaults.standard.integer(forKey: "tutorialReached") {
        didSet { UserDefaults.standard.set(tutorialReached, forKey: "tutorialReached") }
    }
    @Published var tutorialDone = UserDefaults.standard.bool(forKey: "tutorialDone") {
        didSet { UserDefaults.standard.set(tutorialDone, forKey: "tutorialDone") }
    }
    /// Which part of the Notes tab is showing: record, runs, method or log.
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
    /// The find Decide opens on, when it is opened from that find's record.
    @Published var decideFocus: String?
    /// How many finds a Decide session holds, when it is a short one.
    @Published var decideLimit: Int?
    @Published var starting = true
    @Published var sidebarVisible = true
    @Published var sidebarPeek = false
    @Published var tab = WorkTab.map
    @Published var settingsSection = SettingsSection.account
    @Published var draftProject = StartingPoints.own
    @Published var surveys: [Survey] = []
    @Published var surveysLoading = false
    @Published var surveysProblem: String?
    @Published var secondLookBusy: String?
    @Published var secondLookProblem: [String: String] = [:]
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
            if let modelID { recentModels = Array(([modelID] + recentModels.filter { $0 != modelID }).prefix(5)) }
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

    /// Ask a model what one lidar picture shows, in a throwaway chat, to see that it answers and can read images.
    func checkModel(_ id: String) {
        guard let picture = Bundle.main.resourceURL?.appendingPathComponent("tour/wise0855-s1.jpg").path else { return }
        if ModelInfo.viaClaudeCode(id), let claude = setup.claude {
            modelCheck[id] = (true, "Asking…")
            Task { @MainActor in modelCheck[id] = await ClaudeCode.describe(claude, model: id, picture: picture) }
            return
        }
        guard engine.ready else { return }
        modelCheck[id] = (true, "Asking…")
        Task { @MainActor in
            do {
                let started = try await engine.request("thread/start", ["ephemeral": true, "approvalPolicy": "never", "sandbox": "read-only", "model": id])
                guard let thread = (started["thread"] as? JSON)?["id"] as? String else { throw EngineError(message: "No chat was created.") }
                checkJobs[thread] = id
                _ = try await engine.request("turn/start", ["threadId": thread, "model": id, "input": [
                    ["type": "text", "text": "This is a NEOWISE infrared picture of a patch of sky. In one short sentence, what does it show? Use no tools."],
                    ["type": "localImage", "path": picture]]])
            } catch {
                modelCheck[id] = (false, error.localizedDescription)
            }
        }
    }

    /// The models a second opinion is asked of, in order: the person's choice, then AstroHunter's order, keeping only
    /// models on offer that read images and have not failed this run.
    /// Every model a second opinion can be asked of: the engine's that read images, and Claude through Claude Code.
    var opinionChoices: [ModelInfo] { engine.models.filter(\.readsImages) + (setup.claude != nil ? ModelInfo.claudeCode : []) }

    var secondOpinionModels: [String] {
        let offered = Set(opinionChoices.map(\.id))
        var seen = Set<String>()
        let chosen = ([secondModelID].compactMap { $0 } + ModelInfo.secondOpinionOrder)
            .filter { offered.contains($0) && secondFailed[$0] == nil && seen.insert($0).inserted }
        if !chosen.isEmpty { return chosen }
        // With only a ChatGPT sign-in (no OpenCodex), every model comes from one maker: ask a different one than the
        // agent's, and say on the record that it is from the same maker.
        return engine.models.filter { $0.readsImages && $0.id != (modelID ?? engine.defaultModel) && secondFailed[$0.id] == nil }
            .map(\.id).prefix(2).map { $0 }
    }

    /// A second model's name as the record keeps it: from the same maker as the agent's, when no other maker is on offer.
    func secondOpinionLabel(_ id: String) -> String {
        let name = opinionChoices.first { $0.id == id }?.name ?? id
        let same = ModelInfo.maker(id) == ModelInfo.maker(modelID ?? engine.defaultModel ?? "")
        return same ? name + " (same maker as the agent)" : name
    }

    /// After the model list loads: a saved model that is no longer offered (Google's, for one) is replaced.
    func reconcileModels() {
        guard !engine.models.isEmpty else { return }
        let offered = Set(engine.models.map(\.id))
        var notes: [String] = []
        if let id = modelID, !offered.contains(id) || ModelInfo.unsupported(id) {
            modelID = nil
            notes.append("The agent model \(id) is no longer offered, so the default model runs searches now.")
        }
        // Once, for those who had the old default (Sonnet, then GLM and Kimi): second opinions move to the economical model.
        if !UserDefaults.standard.bool(forKey: "secondDefaultEase1") {
            UserDefaults.standard.set(true, forKey: "secondDefaultEase1")
            if let id = secondModelID, ["anthropic/claude-sonnet-5-5", "opencode-go-secondary/glm-5.3", "opencode-go/kimi-k3"].contains(id),
               let next = ModelInfo.secondOpinionOrder.first(where: { id in engine.models.contains { $0.id == id && $0.readsImages } }) {
                secondModelID = next
                notes.append("Second opinions now use \(secondModelName) on your ChatGPT account, so testing does not use up another account. Sonnet finds more of the known features; you can choose it here.")
            }
        }
        // Once, for those on the economical default: second opinions move to Claude Sonnet when OpenCodex offers it, so the
        // opinion comes from a different maker than the agent's.
        if !UserDefaults.standard.bool(forKey: "secondDefaultSonnet1") {
            UserDefaults.standard.set(true, forKey: "secondDefaultSonnet1")
            if let id = secondModelID, ["primary/gpt-6-luna", "gpt-6-luna"].contains(id),
               let next = ModelInfo.secondOpinionOrder.first(where: { id in engine.models.contains { $0.id == id && $0.readsImages } }),
               next != id {
                secondModelID = next
                notes.append("Second opinions now use \(secondModelName) through OpenCodex, a different maker from the agent's. You can change it here.")
            }
        }
        if secondModelID == nil || !opinionChoices.contains(where: { $0.id == secondModelID }) || ModelInfo.unsupported(secondModelID ?? "") {
            let old = secondModelID
            if let next = ModelInfo.secondOpinionOrder.first(where: { id in engine.models.contains { $0.id == id && $0.readsImages } }) {
                secondModelID = next
                // A first choice on a new Mac is the default, not news; only a model that went away is said.
                if let old { notes.append("The second opinion model \(old) is no longer offered, so AstroHunter chose \(secondModelName). You can change it here.") }
            }
        }
        recentModels.removeAll { !offered.contains($0) || ModelInfo.unsupported($0) }
        if !notes.isEmpty { modelNotice = notes.joined(separator: " ") }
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

    private var secondLooks: [String: String] = [:]
    /// The model each second-opinion chat was started on.
    private var secondLookModel: [String: String] = [:]
    private var secondLookOf: [String: SecondLookItem] = [:]
    @Published private(set) var secondLookQueue: [String] = []

    var model: ModelInfo? {
        let id = modelID ?? engine.defaultModel
        return engine.models.first { $0.id == id }
    }
    var modelName: String { model?.name ?? modelID ?? engine.defaultModel ?? "Default model" }
    var secondModelName: String { opinionChoices.first { $0.id == secondModelID }?.name ?? "Choose a model" }
    var activeEffort: String? {
        guard let model, !model.efforts.isEmpty else { return nil }
        if let effort, model.efforts.contains(effort) { return effort }
        return model.defaultEffort ?? model.efforts.first
    }

    init() {
        route = store.current == nil ? .home : .chat
        chat.engine = engine
        chat.model = { [weak self] in self?.model }
        chat.modelID = { [weak self] in self?.modelID }
        chat.onUntitled = { [weak self] chat, text in self?.nameLater(chat, text) }
        // A run that ends, however it ends, leaves the research record up to date. No model is used.
        // When the person stopped it, the record also says which stage it was on.
        chat.onRunEnded = { [weak self] thread, folder, stopped in
            guard let self else { return }
            let stage = stopped ? self.stage(of: thread).title : nil
            Task { @MainActor in
                await self.updateRecord(of: folder, stoppedDuring: stage)
                if !stopped { self.suggestWhereMissing(folder) }
            }
        }
        chat.onGoalEnded = { [weak self] thread, status in
            Task { @MainActor in await self?.searchEnded(thread, status) }
        }
        chat.onProjectMade = { [weak self] path in self?.store.register(path: path) }
        chat.onAreaSummarized = { [weak self] thread, path in
            // During a timed session each finished area gets its second opinions now, not when the session ends.
            guard let self, thread == UserDefaults.standard.string(forKey: "timedThread"),
                  !FileManager.default.fileExists(atPath: path + "/private/state/test.json") else { return }
            self.askSecondOpinions(in: [path])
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
                + "where to look, or answer their question. Once the chat has settled a place and a question, call suggest_project, "
                + "with what the chat read and the places it ruled out and why: "
                + "the person gets a Make this a project card, and pressing it makes the project and moves this chat into it. "
                + "Projects go in \(Paths.projectsHome.path). Only if the person says they want to work out of their GitHub folder, "
                + "set work_in_github and tell them the folder the reply names; never choose it yourself. "
                + "If the person asked you to search a place or find things there, set search_now, so one press makes the project "
                + "and runs the whole search; size the place up first (survey_area) so the box has open data. "
                + "Call init_project yourself only when the person asks you to create the project; pass a new folder name and it "
                + "goes inside \(Paths.projectsHome.path), then tell the person to open it from the card in the chat. " + shared
        }
        chat.timedInstructions = { [weak self] in
            (self?.setup.skill ?? "") + "\nThis is a timed research session, and its home is one project: \(self?.store.current?.path ?? "the open project"). Pass that path as the project argument to every astrohunter tool. Name the project after the region you choose (name_project, with the region's box) before calibrating, and add every area you search to it with fetch_terrain and a short area name. Make no other search project; start_calibration makes its blind test as a project of its own, which is expected. Keep the session's record in this project: a run summary (write_summary) for each area."
                + " Do not record a second opinion yourself: AstroHunter asks a different model for each area once you write its summary."
                + " Continue independently through the deadline. A check you cannot finish is noted as open, never a reason to stop. Before you leave an area, call suggest_decision on each find run_status lists under to_suggest (finds kept on the map need none), so a person only confirms or corrects. Record which decisions need a person."
        }
        chat.onToolFinished = { [weak self] tool, args in
            guard let self else { return }
            self.store.reloadIfChanged()
            if ["view_tile", "cut_section", "flag_candidate", "record_verdict"].contains(tool), let tile = args["tile"] as? String {
                self.store.selectedTile = tile
            }
            if let candidate = args["candidate"] as? String, !candidate.contains(","), candidate != "all" { self.store.selectedCandidate = candidate }
            // Follow the agent to web pages it reads. A page the person saved is a file name, so it stays put.
            if tool == "read_source", let url = (args["url"] as? String).flatMap(URL.init),
               ["http", "https"].contains(url.scheme?.lowercased() ?? "") { self.browserURL = url }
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
            if method == "turn/completed", let thread = params["threadId"] as? String,
               let candidate = self.secondLooks.removeValue(forKey: thread) {
                self.secondLookBusy = nil
                let used = self.secondLookModel.removeValue(forKey: thread)
                let look = self.secondLookOf.removeValue(forKey: thread)
                if let failure = ((params["turn"] as? JSON)?["error"] as? JSON)?["message"] as? String {
                    if let look, self.secondLookFellThrough(look, model: used, reason: EngineError.plain(failure)) { return }
                    self.secondLookProblem[candidate] = EngineError.plain(failure)
                    self.secondLookQueue = []
                    self.recordSecondLookFailure(candidate, EngineError.plain(failure), in: look?.path)
                } else {
                    self.secondModelRefusal = nil   // it answered, so whatever stopped it before is over
                    self.store.reloadIfChanged()
                    if let look, !Self.hasSecondLook(look),
                       self.secondLookFellThrough(look, model: used, reason: "It answered without giving an opinion.") { return }
                }
                self.store.reloadIfChanged()
                // Rebuild the research record of the find's project, once its queued opinions are done when it is not open.
                if let path = look?.path ?? self.store.current?.path, self.sessionLooks.first?.path != path {
                    Task { @MainActor in await self.updateRecord(of: path) }
                }
                self.nextSecondLook()
                self.nextSessionLook()
                self.afterSecondLooks()
            }
            self.chat.handle(method, params)
        }
        engine.onServerRequest = { [weak self] id, method, params in
            guard let self else { return }
            if let thread = params["threadId"] as? String, self.secondLooks[thread] != nil {
                self.engine.respond(to: id, result: ["action": "accept", "content": [:] as JSON])
            } else {
                self.chat.handleRequest(id, method, params)
            }
        }
        store.fetchStatus = { [weak self] path in
            guard let self, self.engine.ready, let text = try? await self.engine.callTool("run_status", ["project": path]) else { return nil }
            return ProjectStore.status(from: text)
        }
        Task { await boot() }
        watchRuns()
    }

    /// Whether an agent works in the open project, so the map shows the search as it goes (EASE_LOOP E8).
    private func watchRuns() {
        Task { @MainActor [weak self] in
            while let self {
                let path = self.store.current?.path
                // -watchAlways YES shows the live map with no agent running, to rehearse it with tools run by hand.
                let busy = path != nil && (self.runningSearch != nil || self.chat.live.keys.contains { self.chat.folder(of: $0) == path }
                                           || UserDefaults.standard.bool(forKey: "watchAlways"))
                if self.store.watching != busy { self.store.watching = busy }
                // The store reads the open project's folder every two seconds by itself.
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    /// Find the engine and the tools, then start the engine if everything is in place.
    func boot() async {
        Task { await Updates.shared.check() }
        Perf.rehearseNotice()
        starting = true
        let launched = Date()
        Perf.startWatching()
        Perf.label = "launch"
        let quick = setup.restore()
        if !quick { await setup.detect() }
        // After an update the tools may need new parts. Fetch them without asking, since nothing else works until then.
        if onboarded, !setup.toolsReady, setup.uv != nil, setup.toolsSource != nil { await setup.prepareTools() }
        if let codex = setup.codex, setup.toolsReady {
            await engine.start(codex: codex, toolsBinary: setup.toolsBinary, path: setup.path, extraServers: toolServers, claude: setup.claude)
            if engine.ready {
                reconcileModels()
                if let read = try? await engine.request("account/rateLimits/read"), let limits = read["rateLimits"] as? JSON {
                    chat.usageLeft = ChatModel.left(limits)
                }
                // After a restart, come back to the chat that was open.
                let open = (chat.threads + chat.generalThreads).first { $0.id == chat.active }
                await chat.open(project: store.current?.path)
                if let project = store.current { store.open(project) }
                if let open { await chat.select(open) }
                chat.timed.restore()
                Perf.log("launch: engine and chats ready in \(Int(Date().timeIntervalSince(launched) * 1000)) ms")
                Perf.label = "idle"
                Task { @MainActor in await chat.prefetchRecent() }
                if Perf.tour { Task { @MainActor in await measureTour() } }
                // For checks: open AstroHunter.app --args -openProject <folder> -openTab Notes opens that project on that tab.
                let arguments = UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)
                if let folder = arguments["openProject"] as? String {
                    store.register(path: folder)
                    if let project = store.projects.first(where: { $0.path == folder }) {
                        self.open(project)
                        if let name = arguments["openTab"] as? String, let tab = WorkTab(rawValue: name) { self.tab = tab }
                        // For checks: -openDecide YES opens Decide on the project's strongest finds once they are read.
                        if (arguments["openDecide"] as? String) == "YES" {
                            Task { @MainActor in
                                for _ in 0..<50 where self.store.candidates.isEmpty { try? await Task.sleep(for: .milliseconds(200)) }
                                self.openDecide(limit: AppState.shortSession)
                            }
                        }
                        // For checks: -secondOpinions YES asks for second opinions on the open project's finds once it has loaded.
                        if (arguments["secondOpinions"] as? String) == "YES" {
                            Task { @MainActor in
                                for _ in 0..<50 where self.store.candidates.isEmpty { try? await Task.sleep(for: .milliseconds(200)) }
                                let started = Date()
                                Perf.log("second opinions: asked for \(self.store.candidates.filter { $0.checks["second_look"] == nil }.count) finds")
                                if let flow = ToolGuide.workflows.first(where: { $0.id == "second" }) { self.run(flow) }
                                while self.secondOpinionsLeft > 0 { try? await Task.sleep(for: .milliseconds(500)) }
                                Perf.log("second opinions: done in \(Int(Date().timeIntervalSince(started))) s")
                            }
                        }
                    }
                }
                // For checks: -openPage settings (or toolbox, new, home, welcome) opens that page at launch, -settingsPart "Data and keys"
                // picks the part of Settings, -hideSidebar YES hides the sidebar, and -windowSize 1440x900 sizes the window.
                if let part = (arguments["settingsPart"] as? String).flatMap(SettingsSection.init(rawValue:)) { settingsSection = part }
                if (arguments["hideSidebar"] as? String) == "YES" { sidebarVisible = false }
                switch arguments["openPage"] as? String {
                case "settings": show(.settings)
                case "toolbox": show(.toolbox)
                case "new": startProject()
                case "home": goHome()
                case "chat": newChat()
                case "welcome": showWelcome = true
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
                if let tests = UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)["startBlindTests"] as? String {
                    Task { @MainActor in await runBlindTests(tests.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }) }
                }
            }
        }
        starting = false
        // Started from what the last check found: check again now, for the next start and for Settings.
        if quick { await setup.detect() }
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

    /// Rebuild a project's research record through the tools. It also says whether the project was handed over
    /// without its downloads, which the overview needs to know.
    func updateRecord(of path: String, stoppedDuring stage: String? = nil) async {
        var arguments: JSON = ["project": path]
        if let stage { arguments["stopped_during"] = stage }
        guard engine.ready, let reply = try? await engine.callTool("document_project", arguments),
              let info = (try? JSONSerialization.jsonObject(with: Data(reply.utf8))) as? JSON else { return }
        if store.current?.path == path {
            store.screenedBefore = info["handed_over"] as? Bool == true ? info["screened_before"] as? Int ?? 0 : nil
            MarkdownText.warm(path + "/RESEARCH.md")
        }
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

    func showRecords(_ candidate: String? = nil) {
        if let candidate { store.selectedCandidate = candidate }
        tab = .records
        route = .chat
        if layout == .chat { layout = .split }
    }

    /// Whether a model can answer: the engine runs, and someone is signed in or a router on this Mac offers models. The
    /// engine lists models to a person who has not signed in, and none of them would answer.
    var modelReady: Bool { engine.ready && (engine.account != nil || engine.models.contains { $0.id.contains("/") }) }

    /// On a first run, fetch what is missing without a press: the engine, then the tools, then start the engine so a
    /// sign-in can follow. A step that failed waits for its Try again in the checklist.
    func getReady() async {
        // The check of this Mac at launch has to finish first: before it has, the engine only looks missing.
        while starting { try? await Task.sleep(for: .milliseconds(200)) }
        if setup.codex == nil, !setup.engineBusy, setup.engineProblem == nil { await setup.installEngine() }
        if setup.codex != nil, !setup.toolsReady, !setup.toolsBusy, setup.uv != nil, setup.toolsSource != nil, setup.toolsProblem == nil {
            await setup.prepareTools()
        }
        if setup.codex != nil, setup.toolsReady, !engine.running, !starting { await boot() }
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

    func startProject(from survey: Survey) {
        // Catalog titles run long: "Perry Mesa, AZ: Ancient Agricultural Features…" becomes "Perry Mesa, AZ".
        let short = survey.title.split(separator: ":").first.map(String.init) ?? survey.title
        startProject(from: StartingPoint(
            id: survey.id, kind: .search, title: survey.title, place: "", about: survey.why, source: "OpenTopography",
            name: short.trimmingCharacters(in: .whitespaces),
            question: "Which built features show in this survey, and which of them are already published?",
            box: survey.start.map { String($0) }, dataset: survey.id))
    }

    /// Create a project folder through the tools, so its layout always matches what they expect.
    /// Create the project and, unless told not to, start getting its terrain straight away, so a new project is never left empty.
    /// Made from a general chat, the chat moves into the project and stays on screen, and the person goes on from there.
    func createProject(name: String, question: String, box: [Double], fetch: Bool = true, from start: StartingPoint? = nil,
                       inGitHub: Bool = false) async throws {
        if inGitHub, let problem = Paths.githubProblem { throw EngineError(message: problem) }
        let path = Self.folder(for: name, inGitHub: inGitHub)
        _ = try await engine.callTool("init_project", [
            "project": path, "name": name, "question": question,
            "west": box[0], "south": box[1], "east": box[2], "north": box[3],
        ])
        store.register(path: path)
        if let start, let source = start.chat {
            // What the chat settled becomes the project's first records, committed before the chat moves in.
            _ = try? await engine.callTool("start_from_chat", [
                "project": path, "chat_title": start.title, "why_here": start.whyHere ?? "",
                "sources": start.sources, "ruled_out": start.ruledOut, "conversation": start.conversation ?? "",
            ])
            // The chat stays on screen, and the project starts on its ground in that chat, as any new project does.
            let next = start.searchNow ? "full" : "terrain"
            if await carry(source, into: path), fetch, let flow = ToolGuide.workflows.first(where: { $0.id == next }) { run(flow) }
            return
        }
        if let project = store.projects.first(where: { $0.path == path }) { open(project) }
        if fetch, let flow = ToolGuide.workflows.first(where: { $0.id == "terrain" }) {
            try? await Task.sleep(for: .milliseconds(400))   // let the project's chat list open first
            run(flow)
        }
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
        var moved: ChatThread?
        var problem: String?
        let name = store.projects.first { $0.path == path }?.name
        do { moved = try await chat.move(source, into: path, projectName: name) } catch { problem = error.localizedDescription }
        if let project = store.projects.first(where: { $0.path == path }) {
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

    /// Bring the general chat on screen into a project it made (the agent's init_project), with the chat as its first record.
    func bringChat(into path: String) {
        guard store.current == nil, let id = chat.active else {
            store.register(path: path)
            if let project = store.projects.first(where: { $0.path == path }) { open(project) }
            return
        }
        let title = chat.generalThreads.first { $0.id == id }?.title ?? "Chat"
        let conversation = ProjectOffer.conversation(chat.items)
        Task { @MainActor in
            _ = try? await engine.callTool("start_from_chat", ["project": path, "chat_title": title, "conversation": conversation])
            await carry(id, into: path)
        }
    }

    /// Start a project near a spot clicked on the coverage map: New project opens with its map on that region.
    func startProject(near lat: Double, lon: Double) {
        startProject(from: StartingPoint(
            id: "near-\(lat),\(lon)", kind: .own, title: "", place: "", about: "", source: "", name: "", question: "",
            box: ["", "", "", ""], look: [lat, lon, 3]))
    }

    /// Start a project at a place typed by name: the New project page opens with the place looked up and the area set.
    func startProject(at place: String) {
        let name = place.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        startProject(from: StartingPoint(
            id: "typed-" + name, kind: .own, title: name, place: "", about: "", source: "",
            name: name, question: "What has changed at \(name)?",
            box: ["", "", "", ""], search: name))
    }

    /// Make a project from the general chat on screen. With the agent's offer, the New project page opens filled in
    /// from it, and the chat moves into the project once the person makes it. Without one, the agent is asked for an
    /// offer, which shows as a card in the chat. An empty chat just opens New project.
    func makeProject(_ offer: ProjectOffer? = nil) {
        guard store.current == nil else { return }
        guard let id = chat.active, chat.items.contains(where: { $0.kind == .user }) else { startProject(); return }
        let title = chat.generalThreads.first { $0.id == id }?.title ?? "Chat"
        // A chat that already made a project (the agent's init_project) moves into that one rather than making another.
        if offer == nil, let made = chat.items.last(where: { $0.projectPath != nil })?.projectPath,
           FileManager.default.fileExists(atPath: made + "/PROJECT.md") {
            bringChat(into: made)
            return
        }
        guard let offer = offer
            ?? chat.items.last(where: { $0.tool == "suggest_project" && $0.state == .done }).flatMap({ ProjectOffer(reply: $0.result) }) else {
            ask("Offer this chat as a project: call suggest_project with a name, the question, why this area, and a box under "
                + "6 square km, from what we have settled. If the place or the question is not settled yet, ask me for what is missing.")
            return
        }
        startProject(from: StartingPoint(
            id: "chat-\(id)-\(UUID().uuidString)", kind: .chat, title: title, place: offer.place, about: "", source: "",
            name: offer.name, question: offer.question,
            box: offer.box.map { $0.map { String(format: "%.5f", $0) } } ?? ["", "", "", ""],
            search: offer.box == nil && !offer.place.isEmpty ? offer.place : nil, chat: id, whyHere: [offer.purpose.capitalized, offer.whyHere, offer.feasibility].filter { !$0.isEmpty }.joined(separator: "\n\n"),
            sources: offer.sources, ruledOut: offer.ruledOut, conversation: ProjectOffer.conversation(chat.items),
            inGitHub: offer.inGitHub, searchNow: offer.searchNow))
    }

    /// The next part of the search for the open project, or nil when nothing is ready or a run is going.
    var nextStep: ToolGuide.Workflow? {
        guard store.current != nil, chat.live.isEmpty, secondLookBusy == nil else { return nil }
        // A blind test that has been scored is finished: its finds are scored, not decided.
        if store.isBlindTest, let root = store.current?.path, FileManager.default.fileExists(atPath: root + "/private/state/score.json") { return nil }
        if let root = store.current?.path, SkyCase.exists(root) { return nil }   // the Sky page shows a star's next step
        let order = store.status.tiles == 0 ? ["terrain"] : ["screen", "check", "second", "prior", "decide"]
        // Once every find has been decided, the search is done; nothing is next.
        if !store.candidates.isEmpty, store.tally.open == 0 { return nil }
        return order.compactMap { id in ToolGuide.workflows.first { $0.id == id } }.first { state(of: $0).ready }
    }

    func chooseProjectFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.message = "Choose an AstroHunter project folder (one that contains PROJECT.md)."
        if panel.runModal() == .OK, let url = panel.url {
            store.register(path: url.path)
            if let project = store.projects.first(where: { $0.path == url.path }) { open(project) }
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
        panel.message = SkyCase.exists(project.path) ? "The case record, notes and reports, with the archive files, so it can be checked offline."
            : "The records, notes, sources and reports, without downloaded data or locations."
        guard panel.runModal() == .OK, let out = panel.url else { return nil }
        if engine.ready { _ = try? await engine.callTool("document_project", ["project": project.path]) }
        try? FileManager.default.removeItem(at: out)
        // A picture of the ground can be matched to a place, so pictures of finds not on any published record stay here.
        let unpublished = project.path == store.current?.path
            ? store.candidates.filter { !["already_published", "modern", "natural"].contains($0.status) }.map(\.id) : []
        let pictures = unpublished.map { "\(name)/candidates/img/\($0)-*" }
        // A star's case goes with its archive files, so a colleague can check every measurement offline against its
        // SHA-256. In astronomy the files are public and a position is the target's name, so nothing there is private.
        let star = SkyCase.exists(project.path)
        let leaveOut = star ? ["\(name)/private/*", "\(name)/data/stacks-*", "*.DS_Store"] : ["\(name)/private/*", "\(name)/data/*", "*.DS_Store"]
        let zip = await Shell.run("/usr/bin/zip", ["-r", "-q", out.path, name, "-x"] + leaveOut + pictures,
                                  in: folder.deletingLastPathComponent().path)
        if zip.code == 0 {
            NSWorkspace.shared.selectFile(out.path, inFileViewerRootedAtPath: "")
            if star {
                return "Saved \(out.lastPathComponent): the case record, notes, reports and history, with the archive files it measured, and nothing from private/."
            }
            return "Saved \(out.lastPathComponent): records, notes, sources and reports, with no downloaded data and nothing from private/."
                + (unpublished.isEmpty ? "" : " Pictures of the \(unpublished.count) finds not on a published record were left out.")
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
        guard engine.ready, (try? await engine.callTool("document_project", ["project": path])) != nil,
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

    func loadSurveys() async {
        guard engine.ready, !surveysLoading, surveys.isEmpty else { return }
        surveysLoading = true
        surveysProblem = nil
        do {
            let text = try await engine.callTool("open_surveys", [:])
            surveys = Engine.rows(text).compactMap { row in
                guard let title = row["title"] as? String, let w = row["west"] as? Double, let s = row["south"] as? Double,
                      let e = row["east"] as? Double, let n = row["north"] as? Double, let id = row["id"] as? String,
                      let start = row["checked_start"] as? [Double], start.count == 4 else { return nil }
                return Survey(id: id, title: title, collected: row["collected"] as? String ?? "", why: row["why"] as? String ?? "",
                              url: row["landing_page"] as? String ?? "", box: [w, s, e, n], start: start)
            }
        } catch {
            surveysProblem = error.localizedDescription
        }
        surveysLoading = false
    }

    // MARK: workflows

    /// Whether a workflow can run now, and a short note on where it stands.
    func state(of flow: ToolGuide.Workflow) -> (ready: Bool, note: String) {
        guard flow.scope == .project else { return (true, "") }
        guard store.current != nil else { return (false, "Needs a project") }
        if flow.id == "full", runningSearch != nil { return (false, "Running now") }
        // A star's project keeps its own record in case/; its steps are always open, and the Sky page shows where it stands.
        if let root = store.current?.path, SkyCase.exists(root) { return (flow.id != "second", flow.id == "second" ? "From the Sky page" : "") }
        let s = store.status, all = store.candidates, t = store.tally
        func count(_ n: Int, _ noun: String) -> String { n == 0 ? "Done" : "\(n) \(noun)" }
        switch flow.id {
        case "terrain": return (true, s.tiles > 0 ? "Done" : "")
        case "screen": return (s.unscreened > 0, s.tiles == 0 ? "Needs the ground" : count(s.unscreened, "tiles left"))
        case "check":
            let n = t.toCheck
            return (n > 0, all.isEmpty ? "Needs finds" : count(n, "to check"))
        case "second":
            let n = t.toAsk
            if n > 0, secondOpinionModels.isEmpty, secondModelID != nil { return (false, "No second model answers") }
            return (n > 0 && !secondOpinionModels.isEmpty, all.isEmpty ? "Needs finds" : secondOpinionModels.isEmpty ? "Choose a second model" : count(n, "to ask"))
        case "prior":
            let n = t.toSearch
            return (n > 0, all.isEmpty ? "Needs finds" : count(n, "to search"))
        case "decide":
            let unprepared = t.unprepared   // finds kept on the map need no suggestion
            return (unprepared > 0, all.isEmpty ? "Needs finds" : t.open == 0 ? "All decided" : unprepared == 0 ? "Prepared" : "\(unprepared) to prepare")
        case "report":
            let n = t.reportReady
            return (n > 0, n == 0 ? "Needs a decided find" : "\(n) ready")
        default: return (true, "")
        }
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
        if flow.id == "second" {
            secondLookQueue = ProjectStore.worthAsking(store.candidates)
            showRecords(secondLookQueue.first)
            nextSecondLook()
        } else if flow.scope == .general, chat.project != nil || route != .chat {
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

    /// A timed session works inside one project of its own: made here, empty, then named by the agent after the region
    /// it chooses, with every area it searches added to it. Its chat lives in that project.
    func startTimedResearch(minutes: Int) {
        guard minutes > 0, let flow = ToolGuide.workflows.first(where: { $0.id == "timed-research" }) else { return }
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
            guard let project = store.projects.first(where: { $0.path == path }) else { return }
            store.open(project)
            tab = .map
            await chat.open(project: path)
            let objective = flow.prompt + " The deadline is " + ISO8601DateFormatter().string(from: end)
                + ". Save progress after every pass, including the next action and the strongest competing area. Use the existing session records after any interruption."
            await chat.setGoal(objective, title: flow.title, deadline: end)
            TimedResearch.markClose(path, at: TimedResearch.closing(deadline: end))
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
        // A star's project has no tiles: the furthest stage the run's tools have reached says where it is.
        if let root = store.current?.path, SkyCase.exists(root) {
            let index = min(chat.furthest[thread] ?? 0, ToolGuide.stages.count - 1)
            return (index + 1, ToolGuide.stages[index].title, ToolGuide.stages[index].icon)
        }
        // Until every tile has been looked at, the project's own state says the stage: the agent often reads a source
        // while the ground downloads, and that is not the search being on stage 4. After that, the stage only moves forward,
        // so going back to cut another slice does not step it back.
        var index = store.tiles.isEmpty ? 0 : store.tiles.contains { $0.status == "unscreened" } ? 1 : 2
        if index == 2, let reached = chat.furthest[thread] { index = max(index, reached) }
        return (index + 1, ToolGuide.stages[index].title, ToolGuide.stages[index].icon)
    }

    /// The newest search report in the open project.
    var latestReport: String? {
        guard let root = store.current?.path else { return nil }
        let files = ((try? FileManager.default.contentsOfDirectory(atPath: root + "/reports")) ?? []).filter { $0.hasSuffix("-search-report.md") }
        return files.sorted().last.map { root + "/reports/" + $0 }
    }

    /// Find and report back from a place typed by name: look it up, make a project around it, and start the whole search.
    func investigate(at place: String) {
        let name = place.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, placeBusy == nil, let flow = ToolGuide.workflows.first(where: { $0.id == "full" }) else { return }
        placeBusy = name
        placeProblem = nil
        Task { @MainActor in
            defer { placeBusy = nil }
            do {
                let found = Engine.rows(try await engine.callTool("find_place", ["query": name]))
                guard let first = found.first, let lat = first["lat"] as? Double, let lon = first["lon"] as? Double else {
                    placeProblem = "No place called \(name) was found. Add the region or country, or pick the area on the map."
                    return
                }
                // A square 600 m across around the place: nine tiles or so, which a first search finishes in minutes.
                let north = 300 / 110_540.0, east = 300 / (111_320.0 * max(cos(lat * .pi / 180), 0.2))
                let box = [lon - east, lat - north, lon + east, lat + north]
                // Make sure open data covers the place before a project is made and the model spends time on it.
                let data = Engine.rows(try await engine.callTool("find_data", ["west": box[0], "south": box[1], "east": box[2], "north": box[3]]))
                let usable = data.filter { $0["id"] != nil && $0["needs_token"] as? Bool != true }
                if usable.isEmpty {
                    let place = (first["name"] as? String).map { String($0.split(separator: ",").prefix(2).joined(separator: ",")) } ?? name
                    if let errors = data.compactMap({ $0["errors"] as? [String] }).first, !errors.isEmpty {
                        placeProblem = "The open catalogs did not all answer, so AstroHunter could not tell what covers \(place). Try again in a minute."
                    } else if data.contains(where: { $0["needs_token"] as? Bool == true }) {
                        placeProblem = "\(place) is covered only by data that needs a free token. Paste it in Settings, Data and keys, then try again."
                    } else {
                        placeProblem = "AstroHunter has no open data for \(place)."
                    }
                    return
                }
                try await createProject(name: name, question: "What has changed at \(name)?",
                                        box: box, fetch: false)
                chat.draft = ""
                try? await Task.sleep(for: .milliseconds(400))   // let the project's chat list open first
                run(flow)
            } catch {
                placeProblem = error.localizedDescription
            }
        }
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
                [path + "/candidates", path + "/PROJECT.md"].contains { (FileInfo.modified($0) ?? .distantPast) >= start }
                    && !FileManager.default.fileExists(atPath: path + "/private/state/test.json")
            }
            if !touched.isEmpty {
                chat.note("The session is over. AstroHunter is asking for second opinions on the open finds in \(touched.count) project\(touched.count == 1 ? "" : "s").")
                Notify.say("The session is over", "It searched \(touched.count) project\(touched.count == 1 ? "" : "s"). Second opinions are being asked for.")
                askSecondOpinions(in: touched)
            }
            return
        }
        guard let path = investigating.removeValue(forKey: thread), status != "paused" else { return }
        if status != "complete", chat.active == thread {
            let why = ["usageLimited": "the account's usage ran out", "budgetLimited": "it reached its limit"][status] ?? "the agent could not go on"
            chat.note("The search stopped before it finished: \(why). The report covers what was done up to here.")
        }
        store.reloadIfChanged()
        // A star's project: AstroHunter asks a different model about the revealed find itself, then writes the report.
        if SkyCase.exists(path) {
            if !secondOpinionModels.isEmpty, SkyCase.read(path)?.reveals.isEmpty == false {
                reportAfterLooks = path
                if let problem = await askSkyOpinion(path) { chat.note(problem + ". The report says what is missing.") }
                reportAfterLooks = nil
            }
            await writeReport(path)
            return
        }
        // The second look has to come from a different model, so AstroHunter asks for it itself, then writes the report.
        if store.current?.path == path, !secondOpinionModels.isEmpty, let flow = ToolGuide.workflows.first(where: { $0.id == "second" }), state(of: flow).ready {
            reportAfterLooks = path
            run(flow)
        } else {
            await writeReport(path)
        }
    }

    /// When the last second look is back, write the report that was waiting for it.
    private func afterSecondLooks() {
        guard secondLookBusy == nil, secondLookQueue.isEmpty, let path = reportAfterLooks else { return }
        reportAfterLooks = nil
        Task { @MainActor in await writeReport(path) }
    }

    /// Ask the second-opinion models in Settings, in order, until one that did not make the star's prediction answers.
    /// Returns what went wrong, or nil when an opinion was recorded.
    func askSkyOpinion(_ root: String) async -> String? {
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
        guard engine.ready, let reply = try? await engine.callTool("write_report", ["project": path]),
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

    /// Record the person's own decision on a candidate.
    func decide(_ c: Candidate, status: String, reason: String) async throws {
        guard let project = store.current else { return }
        _ = try await engine.callTool("set_status", [
            "project": project.path, "candidate": c.id, "status": status, "decided_by": userName, "reason": reason,
        ])
        store.reloadIfChanged()
    }

    /// Record the person's decisions on many finds at once: one call, one commit, each with its own reason.
    func decideMany(_ items: [(Candidate, String, String)]) async throws {
        guard let project = store.current, !items.isEmpty else { return }
        _ = try await engine.callTool("decide_many", [
            "project": project.path, "decided_by": userName,
            "decisions": items.map { ["candidate": $0.0.id, "status": $0.1, "reason": $0.2] },
        ])
        store.reloadIfChanged()
    }

    /// Take back the person's last decision on a find.
    func undoDecision(_ id: String) async throws {
        guard let project = store.current else { return }
        _ = try await engine.callTool("undo_decision", ["project": project.path, "candidate": id, "by": userName])
        store.reloadIfChanged()
    }

    /// Record what happened to a lead: sent, answered_known, answered_new, visited, or undo.
    func leadProgress(_ id: String, step: String, note: String) async throws {
        guard let project = store.current else { return }
        _ = try await engine.callTool("lead_progress", ["project": project.path, "candidate": id, "step": step, "by": userName, "note": note])
        store.reloadIfChanged()
    }

    /// A person asks to decide a measured rise kept on the map.
    func raiseRise(_ id: String) async throws {
        guard let project = store.current else { return }
        _ = try await engine.callTool("raise_rise", ["project": project.path, "candidate": id, "by": userName])
        store.reloadIfChanged()
    }

    /// Open Decide, on one find when it is given.
    func openDecide(on id: String? = nil, limit: Int? = nil) {
        // A star is decided on its Sky page, with its windows, pixels and reasons in view; Decide holds Dighouse's
        // finds, which a star's project does not have.
        if let root = store.current?.path, SkyCase.exists(root) {
            showDecision()
            return
        }
        decideFocus = id
        decideLimit = limit
        reviewing = true
    }

    /// The open star's Sky page, scrolled to its decision.
    func showDecision() {
        reviewing = false
        route = .chat
        tab = .map
        if layout == .chat { layout = .split }
        scrollToDecision += 1
    }

    /// A short Decide session: the strongest twenty finds that need a person.
    static let shortSession = 20

    /// Open a project, and Decide on it once its finds are read: a large project is read in the background, and
    /// Decide opened before that said nothing waited.
    func decide(in project: ProjectRef, on id: String? = nil, limit: Int? = nil) {
        open(project)
        // A star is decided on its Sky page.
        if SkyCase.exists(project.path) {
            showDecision()
            return
        }
        Task { @MainActor in
            for _ in 0..<150 {
                if store.current?.path == project.path, !store.candidates.isEmpty, id == nil || store.candidate(id) != nil { break }
                try? await Task.sleep(for: .milliseconds(100))
            }
            guard store.current?.path == project.path else { return }
            openDecide(on: id, limit: limit)
        }
    }

    /// Finds whose close views are being drawn now, so each is asked for once.
    private var drawingViews = Set<String>()

    /// Draw a find's close views (find_views) if they are not on disk yet. Returns once they are, or on failure.
    func ensureViews(_ c: Candidate) async {
        let root = (c.folder as NSString).deletingLastPathComponent
        let surface = root + "/data/views/\(c.id)-surface.json"
        guard engine.ready, !FileManager.default.fileExists(atPath: FindCard.viewPath(c, FindCard.views.last!.style))
                || !FileManager.default.fileExists(atPath: surface),
              !drawingViews.contains(root + c.id) else { return }
        drawingViews.insert(root + c.id)
        defer { drawingViews.remove(root + c.id) }
        _ = try? await engine.callTool("find_views", ["project": root, "candidate": c.id])
    }

    /// Compare the oldest and newest dated flights over a find (compare_flights). The record changes on disk, and the
    /// card follows it.
    func compareFlights(_ c: Candidate) async {
        let root = (c.folder as NSString).deletingLastPathComponent
        guard engine.ready, !drawingViews.contains(root + c.id + "-flights") else { return }
        drawingViews.insert(root + c.id + "-flights")
        defer { drawingViews.remove(root + c.id + "-flights") }
        _ = try? await engine.callTool("compare_flights", ["project": root, "candidate": c.id])
    }

    /// Cut the old maps and the ground beside them to one square (old_map_views), for the find card.
    func oldMapViews(_ c: Candidate) async {
        let root = (c.folder as NSString).deletingLastPathComponent
        guard engine.ready else { return }
        _ = try? await engine.callTool("old_map_views", ["project": root, "candidate": c.id])
    }

    /// Projects whose finds the agent was already asked to suggest decisions for, this session.
    private var suggestedFor = Set<String>()

    /// After a run leaves finds with no suggestion, ask the agent for them once, so the person starts from a suggestion
    /// rather than seventeen blank records. Not for blind tests, which are scored, and not while anything else runs.
    func suggestWhereMissing(_ folder: String) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [self] in
            guard store.current?.path == folder, !store.isBlindTest, !suggestedFor.contains(folder),
                  chat.live.isEmpty, chat.goals.isEmpty, secondLookBusy == nil, secondLookQueue.isEmpty, reportAfterLooks == nil,
                  store.candidates.contains(where: { $0.waiting && $0.suggestion == nil }),
                  let flow = ToolGuide.workflows.first(where: { $0.id == "decide" }), state(of: flow).ready else { return }
            suggestedFor.insert(folder)
            run(flow)
        }
    }

    /// The usage left below which second opinions billed to this account wait (EASE_LOOP E1).
    static let opinionFloor = 20

    /// Why second opinions are waiting, when the account they are billed to is nearly used up.
    @Published private(set) var opinionsWaiting: String?
    private var opinionsRecheck: Task<Void, Never>?

    /// Whether a model's opinions are billed to the account whose usage the engine reports: the engine's own models, and
    /// the router's "primary" account, which is the same sign-in.
    func onThisAccount(_ model: String) -> Bool { !model.contains("/") || model.hasPrefix("primary/") }

    /// False, and second opinions wait, while the account they use has less than the floor left. Checked again every five
    /// minutes; they carry on by themselves once there is room.
    private func roomForOpinions() -> Bool {
        guard let model = secondOpinionModels.first, onThisAccount(model), let left = chat.usageLeft, left < Self.opinionFloor else {
            if opinionsWaiting != nil { opinionsWaiting = nil }   // set only on a change: each set redraws every page
            return true
        }
        let words = "Second opinions wait: \(left)% of the account's usage is left. They carry on when it resets."
        if opinionsWaiting != words { opinionsWaiting = words }
        if opinionsRecheck == nil {
            opinionsRecheck = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(300))
                guard let self else { return }
                self.opinionsRecheck = nil
                if let read = try? await self.engine.request("account/rateLimits/read"), let limits = read["rateLimits"] as? JSON {
                    self.chat.usageLeft = ChatModel.left(limits)
                }
                self.nextSecondLook()
                self.nextSessionLook()
            }
        }
        return false
    }

    private func nextSecondLook() {
        guard secondLookBusy == nil, !secondLookQueue.isEmpty, roomForOpinions() else { return }
        if directOpinions, let path = store.current?.path {
            let ids = Array(secondLookQueue.prefix(40))
            secondLookQueue.removeFirst(ids.count)
            askDirect(ids.compactMap { id in store.candidate(id).map { SecondLookItem(path: path, id: $0.id, tile: $0.tile, x: $0.x, y: $0.y) } })
            return
        }
        let id = secondLookQueue.removeFirst()
        if let candidate = store.candidate(id) { secondLook(candidate) }
    }

    /// Queue a chat for a short name, written by the agent model from the message it began with.
    func nameLater(_ chat: String, _ text: String) {
        guard !titled.contains(chat) else { return }
        titled.insert(chat)
        titleQueue.append((chat, text))
        if titleJobs.isEmpty { nextTitle() }
    }

    /// Name one chat at a time, so a list of old chats does not send a burst of requests.
    private func nextTitle() {
        guard titleJobs.isEmpty, !titleQueue.isEmpty else { return }
        let job = titleQueue.removeFirst()
        Task { @MainActor in
            for _ in 0..<60 where !engine.ready { try? await Task.sleep(for: .seconds(1)) }
            guard let model = self.model else { return }
            do {
                let started = try await engine.request("thread/start", [
                    "cwd": Paths.support.path, "ephemeral": true, "approvalPolicy": "never", "sandbox": "read-only", "model": model.id,
                ])
                guard let id = (started["thread"] as? JSON)?["id"] as? String else { throw EngineError(message: "No chat was created.") }
                titleJobs[id] = job.chat
                let prompt = "Write a title of two to five words for a chat that begins with the message below. Use plain words "
                    + "in sentence case (a capital only for the first word and for names), no quotes and no full stop. Reply with the title only and use no tools.\n\nMessage:\n"
                    + String(job.text.prefix(600))
                var params: JSON = ["threadId": id, "model": model.id, "input": [["type": "text", "text": prompt]]]
                if let low = ["minimal", "low"].first(where: model.efforts.contains) { params["effort"] = low }
                _ = try await engine.request("turn/start", params)
            } catch {
                nextTitle()
            }
        }
    }

    /// The first line of a model's reply, without quotes or a full stop, at most six words.
    static func cleanTitle(_ reply: String) -> String {
        let line = reply.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
        let bare = line.trimmingCharacters(in: CharacterSet(charactersIn: " \"'*#.`“”‘’"))
        return bare.split(separator: " ").prefix(6).joined(separator: " ")
    }

    /// Ask a different model for an independent opinion on a candidate, in its own short conversation.
    /// A second opinion that could not be had goes on the project's record, so the report says it was asked for.
    private func recordSecondLookFailure(_ candidate: String, _ reason: String, in folder: String? = nil) {
        // A refusal by the provider will happen again on the next find, so remember it until the person chooses another model.
        let lower = reason.lowercased()
        if let id = secondModelID, ["403", "401", "permission", "disabled", "forbidden", "not found", "unauthorized", "access denied"].contains(where: lower.contains) {
            secondModelRefusal = ["model": id, "reason": String(reason.prefix(300))]
        }
        guard let path = folder ?? store.current?.path else { return }
        let model = secondModelName
        Task { @MainActor in
            _ = try? await engine.callTool("second_look_failed", ["project": path, "candidate": candidate, "model": model, "reason": reason])
            store.reloadIfChanged()
        }
    }

    /// One find to ask a second opinion about, in any project folder.
    struct SecondLookItem { let path: String; let id: String; let tile: String; let x: Double; let y: Double }

    /// When a second-opinion model fails, set it aside for this run and ask the next one about the same find. Returns
    /// false when no model is left, so the failure is recorded as before.
    private func secondLookFellThrough(_ look: SecondLookItem, model: String?, reason: String) -> Bool {
        guard let model else { return false }
        secondFailed[model] = reason
        guard !secondOpinionModels.isEmpty else { return false }
        ask(look)
        return true
    }

    /// Whether a find's record already holds a second opinion, read from its file.
    static func hasSecondLook(_ look: SecondLookItem) -> Bool {
        ((try? String(contentsOfFile: look.path + "/candidates/" + look.id + ".md", encoding: .utf8)) ?? "").contains("\"second_look\": {")
    }

    func secondLook(_ c: Candidate) {
        guard let project = store.current else { return }
        let look = SecondLookItem(path: project.path, id: c.id, tile: c.tile, x: c.x, y: c.y)
        if directOpinions { askDirect([look]) } else { ask(look) }
    }

    /// Whether second opinions go straight to the model through the OpenCodex router (each find's ground 120 m around
    /// it, the views the reviewer rating used), rather than through an agent chat per find: seconds instead of most of a
    /// minute. Without the router, the chat is used as before.
    private var directOpinions: Bool {
        // -chatOpinions YES keeps the agent chat, for comparing the two ways.
        !UserDefaults.standard.bool(forKey: "chatOpinions") && secondOpinionModels.first.map(askedDirectly) == true
    }
    /// Whether a model is asked straight, without an agent chat: Claude through Claude Code, or a model through the router.
    private func askedDirectly(_ id: String) -> Bool { ModelInfo.viaClaudeCode(id) || (setup.ocxRunning && id.contains("/")) }
    /// Finds in the batch being asked straight of the model.
    @Published private(set) var directLeft = 0

    /// Ask for second opinions on finds in one project folder, a few at a time, through the tools. A model that fails is
    /// set aside for this run, as in the chat path; each record names the model that answered.
    private func askDirect(_ looks: [SecondLookItem]) {
        guard let path = looks.first?.path, secondLookBusy == nil else { return }
        let models = secondOpinionModels.filter(askedDirectly).map { id in id + "=" + secondOpinionLabel(id) }.joined(separator: "|")
        secondLookBusy = looks[0].id
        directLeft = looks.count
        for look in looks { secondLookProblem[look.id] = nil }
        Task { @MainActor in
            do {
                let reply = try await engine.callTool("ask_second_opinions", ["project": path, "candidates": looks.map(\.id).joined(separator: ","), "models": models])
                if let info = (try? JSONSerialization.jsonObject(with: Data(reply.utf8))) as? JSON {
                    for (model, reason) in info["models_set_aside"] as? [String: String] ?? [:] { secondFailed[model] = reason }
                    for row in info["failed"] as? [JSON] ?? [] {
                        if let id = row["candidate"] as? String { secondLookProblem[id] = row["failed"] as? String }
                    }
                    if !(info["answered"] as? [JSON] ?? []).isEmpty { secondModelRefusal = nil }
                }
            } catch {
                for look in looks { secondLookProblem[look.id] = error.localizedDescription }
            }
            secondLookBusy = nil
            directLeft = 0
            store.reloadIfChanged()
            // The record and the newest report follow the opinions straight away.
            if sessionLooks.first?.path != path || store.current?.path == path { await updateRecord(of: path) }
            nextSecondLook()
            nextSessionLook()
            afterSecondLooks()
        }
    }

    private func ask(_ look: SecondLookItem) {
        // Claude Code's models are asked only straight, through the tools; an agent chat runs on the engine's own models.
        guard let model = secondOpinionModels.first(where: { !ModelInfo.viaClaudeCode($0) }), secondLookBusy == nil else { return }
        let modelName = secondOpinionLabel(model)
        secondLookBusy = look.id
        secondLookProblem[look.id] = nil
        let prompt = """
        You are giving an independent second opinion on a possible archaeological feature. Do not read the candidate's \
        record, the notes, or any other file. The two pictures show its tile, north up, in composite and local relief; the \
        feature is inside the orange ring. Judge only what is inside the ring: first say in a few words what is there, then \
        decide whether it looks built by people. Then call second_look with project \(look.path), candidate \(look.id), \
        your verdict as agrees, model "\(modelName)", and a one-sentence note. Do nothing else.
        """
        Task { @MainActor in
            do {
                let started = try await engine.request("thread/start", [
                    "cwd": look.path, "ephemeral": true, "approvalPolicy": "never", "sandbox": "read-only", "model": model,
                ])
                guard let id = (started["thread"] as? JSON)?["id"] as? String else { throw EngineError(message: "No chat was created.") }
                secondLooks[id] = look.id
                secondLookModel[id] = model
                secondLookOf[id] = look
                // The same pictures the router path sends, the find ringed, made by the tools and handed over as images.
                let made = try await engine.callTool("opinion_pictures", ["project": look.path, "candidate": look.id])
                let pictures = ((try? JSONSerialization.jsonObject(with: Data(made.utf8))) as? JSON)?["pictures"] as? [String] ?? []
                let input: [JSON] = [["type": "text", "text": prompt]] + pictures.map { ["type": "localImage", "path": $0] }
                _ = try await engine.request("turn/start", ["threadId": id, "model": model, "input": input])
            } catch {
                secondLookBusy = nil
                if secondLookFellThrough(look, model: model, reason: error.localizedDescription) { return }
                secondLookQueue = []
                secondLookProblem[look.id] = error.localizedDescription
                recordSecondLookFailure(look.id, error.localizedDescription, in: look.path)
                afterSecondLooks()
            }
        }
    }

    /// Second opinions still to come, in the open project and in projects a timed session touched.
    /// Work a person may leave running: an agent's turn or goal, or second opinions.
    var working: Bool { !chat.live.isEmpty || !chat.goals.isEmpty || secondOpinionsLeft > 0 }

    var secondOpinionsLeft: Int { secondLookQueue.count + sessionLooks.count + (secondLookBusy == nil ? 0 : max(directLeft, 1)) }

    /// Show the running timed session's chat.
    func showTimedSession() {
        guard let id = UserDefaults.standard.string(forKey: "timedThread") else { return }
        // A session started since sessions got projects of their own runs in its project.
        if let path = UserDefaults.standard.string(forKey: "timedProject"), let project = store.projects.first(where: { $0.path == path }) {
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

    /// Finds waiting for a second opinion in projects that are not open, such as those a timed session made.
    @Published private(set) var sessionLooks: [SecondLookItem] = []

    private func nextSessionLook() {
        guard secondLookBusy == nil, secondLookQueue.isEmpty, !sessionLooks.isEmpty, roomForOpinions() else { return }
        if directOpinions, let path = sessionLooks.first?.path {
            let batch = Array(sessionLooks.prefix { $0.path == path }.prefix(40))
            sessionLooks.removeFirst(batch.count)
            askDirect(batch)
            return
        }
        ask(sessionLooks.removeFirst())
    }

    /// Queue a second opinion for every open find without one in these project folders, and start.
    /// The folders are read in the background: a sweep's 8,065 finds took 1.4 s to read, which froze the window.
    func askSecondOpinions(in folders: [String]) {
        Task { @MainActor in
            let found: [(folder: String, finds: [Candidate], ids: [String])] = await Task.detached {
                folders.map { folder in
                    let records = ((try? FileManager.default.contentsOfDirectory(atPath: folder + "/candidates")) ?? []).filter { $0.hasSuffix(".md") }.sorted()
                    let all = ProjectStore.readCandidates(folder, records)
                    return (folder, all, ProjectStore.worthAsking(all))
                }
            }.value
            var queued = Set(sessionLooks.map { $0.path + "/" + $0.id })
            for (folder, all, ids) in found {
                let byID = Dictionary(all.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
                for id in ids where queued.insert(folder + "/" + id).inserted {
                    guard let c = byID[id], !c.tile.isEmpty else { continue }
                    sessionLooks.append(SecondLookItem(path: folder, id: id, tile: c.tile, x: c.x, y: c.y))
                }
            }
            nextSessionLook()
        }
    }
}

extension View {
    func withApp(_ app: AppState) -> some View {
        self.environmentObject(app)
            .environmentObject(app.setup)
            .environmentObject(app.engine)
            .environmentObject(app.store)
            .environmentObject(app.chat)
    }
}

/// Receives files dropped on the Dock icon or opened with AstroHunter, however many arrive at once.
final class AppDelegate: NSObject, NSApplicationDelegate {
    var openFiles: (([URL]) -> Void)?

    func application(_ application: NSApplication, open urls: [URL]) { openFiles?(urls.filter(\.isFileURL)) }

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
                .onAppear { delegate.openFiles = attach }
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
        Button { app.reviewing = true } label: {
            Text("Decide…")
            if store.candidates.isEmpty { Text(none ? "Needs a project" : "Needs finds") }
        }
        .keyboardShortcut("r").disabled(store.candidates.isEmpty)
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
