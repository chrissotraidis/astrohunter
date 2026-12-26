import AppKit
import Darwin
import Foundation

/// Native Claude Code harness inside AstroHunter (multi-harness control surface).
///
/// Runs the person's own unmodified local `claude` CLI authenticated via Anthropic's official `claude auth login`
/// (AstroHunter never touches passwords or OAuth tokens, and never routes Claude through Codex or third-party proxies).
/// Interactive human-in-the-loop chats stream live over `stream-json` and emit the same notifications `ChatModel`
/// already consumes for Codex, so live text, tool cards, live Sky updates and `RESEARCH.md` rebuilds work identically.
@MainActor
final class ClaudeHarness: ObservableObject {
    @Published var ready = false
    @Published var loggedIn = false
    @Published var account: String?
    @Published var plan: String?
    @Published var authMethod: String?
    @Published var problem: String?
    /// Remaining share of Claude's active usage window (0–100) when reported by Claude Code's stream.
    @Published var usageLeft: Int?
    /// Short human-readable usage note (e.g. "5-hour window") when reported.
    @Published var usageNote: String?
    /// Live browser OAuth sign-in state for `claude auth login --claudeai`.
    @Published var signingIn = false
    /// Fallback authorization URL printed by `claude auth login` in case the browser did not open automatically.
    @Published var signInURL: URL?
    /// True when `claude auth login` is waiting for a pasted OAuth code on stdin.
    @Published var awaitingCode = false

    var onNotification: ((String, JSON) -> Void)?

    struct StoredMessage: Codable, Equatable {
        let id: String
        let role: String   // "user" or "assistant"
        let text: String
        let images: [String]
    }

    struct StoredThread: Codable, Equatable {
        var id: String
        var sessionId: String?
        var cwd: String
        var title: String
        var named: Bool
        var model: String
        var archived: Bool
        var updatedAt: Double
        var messages: [StoredMessage]
    }

    struct AuthStatus: Equatable {
        let loggedIn: Bool
        let account: String?
        let plan: String?
        let authMethod: String?
    }

    private var activeProcesses: [String: (turnID: String, process: Process)] = [:]
    private var interruptedTurns: Set<String> = []
    private var signInProcess: Process?
    private var signInStdin: FileHandle?
    private var signInToken: UUID?
    private var signInCancelled = false
    private var cachedThreads: [StoredThread]?
    private var cachedStoreURL: URL?
    /// Diagnostic counter incremented whenever `threads.json` is written to disk.
    private(set) var storeWriteCount = 0
    /// Optional directory override used by unit tests so tests never touch the user's Application Support folder.
    var directoryOverride: URL? {
        didSet {
            cachedThreads = nil
            cachedStoreURL = nil
        }
    }
    private var baseDir: URL {
        let dir = directoryOverride ?? Paths.support.appendingPathComponent("Claude")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }
    private var storeURL: URL { baseDir.appendingPathComponent("threads.json") }
    private var mcpConfigURL: URL { baseDir.appendingPathComponent("mcp-config.json") }

    // MARK: - Auth (official Claude Code CLI only)

    /// Parse `claude auth status --json` output into account and subscription metadata.
    nonisolated static func parseAuthStatus(_ raw: String) -> AuthStatus {
        guard let start = raw.firstIndex(of: "{"), let end = raw.lastIndex(of: "}"), start <= end,
              let data = String(raw[start...end]).data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? JSON else {
            return AuthStatus(loggedIn: false, account: nil, plan: nil, authMethod: nil)
        }
        let ok = json["loggedIn"] as? Bool == true
        let email = (json["email"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        let method = (json["authMethod"] as? String).flatMap { $0.isEmpty || $0 == "none" ? nil : $0 }
        let sub = (json["subscriptionType"] as? String ?? json["plan"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        let who = email ?? (ok ? (method == "api_key" || method == "console" ? "Anthropic Console" : "Claude account") : nil)
        return AuthStatus(loggedIn: ok, account: who, plan: sub, authMethod: method)
    }

    /// Build a clean environment for official `claude` subprocesses: strips inherited IDE/proxy variables
    /// (`BROWSER`, `CLAUDECODE`, `CLAUDE_CODE_ENTRYPOINT`, `ANTHROPIC_BASE_URL`) that break OAuth browser
    /// launching or nest-check detection when AstroHunter is opened from another tool.
    nonisolated static func cleanEnvironment(from base: [String: String] = ProcessInfo.processInfo.environment, pathEnv: String? = nil) -> [String: String] {
        var env = base
        if let pathEnv, !pathEnv.isEmpty { env["PATH"] = pathEnv }
        for key in ["BROWSER", "CLAUDECODE", "CLAUDE_CODE_ENTRYPOINT", "ANTHROPIC_BASE_URL"] {
            env.removeValue(forKey: key)
        }
        return env
    }

    func refreshAuth(claude: String?) async {
        guard let claude, !claude.isEmpty else {
            loggedIn = false; ready = false; account = nil; plan = nil; authMethod = nil
            return
        }
        let run = await Shell.run(claude, ["auth", "status", "--json"], env: Self.cleanEnvironment(), mergeStderr: false, timeout: 15)
        let parsed = Self.parseAuthStatus(run.out)
        loggedIn = parsed.loggedIn
        account = parsed.account
        plan = parsed.plan
        authMethod = parsed.authMethod
        ready = parsed.loggedIn
        if parsed.loggedIn { problem = nil }
    }

    /// Extract the OAuth sign-in URL from `claude auth login` output, stripping ANSI hyperlink/color escapes.
    nonisolated static func extractAuthURL(from raw: String) -> URL? {
        // Strip OSC 8 hyperlinks and CSI color codes so the URL ends cleanly at whitespace or control bytes.
        let stripped = raw
            .replacingOccurrences(of: #"\x1B\][^\x07\x1B]*(?:\x07|\x1B\\)"#, with: " ", options: .regularExpression)
            .replacingOccurrences(of: #"\x1B\[[0-9;]*[A-Za-z]"#, with: " ", options: .regularExpression)
        guard let range = stripped.range(of: #"https://[^\s"'<>\x00-\x1F\x7F]+"#, options: .regularExpression) else { return nil }
        let candidate = String(stripped[range]).trimmingCharacters(in: CharacterSet(charactersIn: ".,);]"))
        guard let url = URL(string: candidate), url.scheme?.lowercased() == "https" else { return nil }
        return url
    }

    /// Submit a pasted OAuth code from Anthropic's browser callback page to the waiting `claude auth login` process.
    func submitSignInCode(_ code: String) {
        let clean = code.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, let stdin = signInStdin else { return }
        try? stdin.write(contentsOf: Data((clean + "\n").utf8))
    }

    /// Cancel an in-progress Claude Code sign-in immediately.
    func cancelSignIn() {
        signInCancelled = true
        signInToken = nil
        if let proc = signInProcess, proc.isRunning { proc.terminate() }
        try? signInStdin?.close()
        signInProcess = nil
        signInStdin = nil
        signingIn = false
        signInURL = nil
        awaitingCode = false
    }

    /// Terminate sign-in and every active Claude turn subprocess (e.g. on app quit).
    func stopAll() {
        cancelSignIn()
        let running = activeProcesses
        activeProcesses = [:]
        for (_, entry) in running {
            interruptedTurns.insert(entry.turnID)
            if entry.process.isRunning { entry.process.terminate() }
        }
    }

    /// Launch Anthropic's official browser sign-in flow via `claude auth login --claudeai` with stdin/stdout pipes
    /// so both automatic localhost callbacks and Anthropic's copy-paste code screen work cleanly inside AstroHunter.
    func signIn(claude: String, pathEnv: String? = nil) async throws {
        cancelSignIn()
        let attempt = UUID()
        signInToken = attempt
        signInCancelled = false
        problem = nil
        signingIn = true
        signInURL = nil
        awaitingCode = false
        defer {
            if signInToken == attempt {
                if let proc = signInProcess, proc.isRunning { proc.terminate() }
                try? signInStdin?.close()
                signInProcess = nil
                signInStdin = nil
                signInToken = nil
                signingIn = false
                signInURL = nil
                awaitingCode = false
            }
        }

        let p = Process()
        p.executableURL = URL(fileURLWithPath: claude)
        p.arguments = ["auth", "login", "--claudeai"]
        p.environment = Self.cleanEnvironment(pathEnv: pathEnv)

        let stdin = Pipe(), stdout = Pipe(), stderr = Pipe()
        p.standardInput = stdin
        p.standardOutput = stdout
        p.standardError = stderr

        final class AuthCapture: @unchecked Sendable {
            let lock = NSLock()
            var raw = Data()
            func append(_ data: Data) -> String {
                lock.lock()
                if raw.count < 65_536 { raw.append(data.prefix(65_536 - raw.count)) }
                let snapshot = String(decoding: raw, as: UTF8.self)
                lock.unlock()
                return snapshot
            }
            func current() -> String {
                lock.lock(); defer { lock.unlock() }
                return String(decoding: raw, as: UTF8.self)
            }
        }
        let capture = AuthCapture()

        let handleChunk: @Sendable (FileHandle) -> Void = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty else {
                handle.readabilityHandler = nil
                return
            }
            let combined = capture.append(data)
            let url = Self.extractAuthURL(from: combined)
            let needsCode = combined.localizedCaseInsensitiveContains("paste code")
                || (url?.absoluteString.contains("oauth/code/callback") == true)
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self, self.signingIn, self.signInToken == attempt else { return }
                    if let url, self.signInURL == nil { self.signInURL = url }
                    if needsCode { self.awaitingCode = true }
                }
            }
        }
        stdout.fileHandleForReading.readabilityHandler = handleChunk
        stderr.fileHandleForReading.readabilityHandler = handleChunk

        do { try p.run() } catch {
            stdout.fileHandleForReading.readabilityHandler = nil
            stderr.fileHandleForReading.readabilityHandler = nil
            try? stdout.fileHandleForReading.close()
            try? stderr.fileHandleForReading.close()
            try? stdin.fileHandleForWriting.close()
            throw EngineError(message: "Could not start Claude Code sign-in: \(error.localizedDescription)")
        }
        signInProcess = p
        signInStdin = stdin.fileHandleForWriting

        defer {
            stdout.fileHandleForReading.readabilityHandler = nil
            stderr.fileHandleForReading.readabilityHandler = nil
            try? stdout.fileHandleForReading.close()
            try? stderr.fileHandleForReading.close()
        }

        // Poll every 0.5s (up to 5 minutes) until either localhost callback or pasted code completes auth.
        for _ in 0..<600 {
            try await Task.sleep(for: .milliseconds(500))
            if signInCancelled || signInToken != attempt { return }
            await refreshAuth(claude: claude)
            if loggedIn || signInToken != attempt { return }
            if !p.isRunning {
                await refreshAuth(claude: claude)
                if loggedIn || signInCancelled || signInToken != attempt { return }
                let detail = capture.current()
                    .split(whereSeparator: \.isNewline)
                    .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                    .last { !$0.isEmpty && !$0.hasPrefix("Paste code") && !$0.hasPrefix("If the browser") }
                throw EngineError(message: detail.map { "Claude sign-in failed: \($0)" }
                                  ?? "Claude sign-in did not finish. Try again, or run `claude auth login` in Terminal.")
            }
        }
        throw EngineError(message: "Claude sign-in did not finish within five minutes. Press Sign in with Claude to try again.")
    }

    func signOut(claude: String) async {
        _ = await Shell.run(claude, ["auth", "logout"], env: Self.cleanEnvironment(), timeout: 15)
        await refreshAuth(claude: claude)
        usageLeft = nil
        usageNote = nil
    }

    // MARK: - Local thread index (so Claude chats live beside Codex chats per project)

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
        // Preserve corrupt index bytes beside threads.json before any later write replaces it.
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
        // Only check disk for a corrupt index if we have not loaded/cached this file yet (or writing to an explicit URL).
        if url != nil || cachedStoreURL != target {
            if let existing = try? Data(contentsOf: target), !existing.isEmpty,
               (try? JSONDecoder().decode([StoredThread].self, from: existing)) == nil {
                let backup = target.appendingPathExtension("corrupt")
                if !FileManager.default.fileExists(atPath: backup.path) {
                    try? existing.write(to: backup, options: .atomic)
                }
            }
        }
        if url == nil {
            cachedStoreURL = target
            cachedThreads = list
        }
        guard let data = try? JSONEncoder().encode(list) else { return }
        if (try? data.write(to: target, options: .atomic)) != nil {
            storeWriteCount += 1
        }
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
            id: "claude-" + UUID().uuidString.lowercased(),
            sessionId: nil, cwd: cwd,
            title: title.isEmpty ? "New chat" : String(title.prefix(80)),
            named: named, model: model, archived: false,
            updatedAt: Date().timeIntervalSince1970, messages: []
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

    /// Copy a Claude thread's saved messages into a new local thread (starts a fresh Claude CLI session when continued).
    func duplicate(threadID: String, title: String) -> StoredThread? {
        var all = loadStore()
        guard let source = all.first(where: { $0.id == threadID }) else { return nil }
        let copy = StoredThread(
            id: "claude-" + UUID().uuidString.lowercased(),
            sessionId: nil, cwd: source.cwd,
            title: String(title.prefix(80)), named: true, model: source.model, archived: false,
            updatedAt: Date().timeIntervalSince1970, messages: source.messages
        )
        all.insert(copy, at: 0)
        saveStore(all)
        return copy
    }

    /// Move a general Claude thread into a project folder, updating its title and clearing any prior session bound to the old cwd.
    func move(threadID: String, toCwd: String, title: String) -> StoredThread? {
        var all = loadStore()
        guard let i = all.firstIndex(where: { $0.id == threadID }) else { return nil }
        all[i].cwd = toCwd
        all[i].title = String(title.prefix(80))
        all[i].named = true
        // Claude Code ties `--resume` sessions to the directory they started in, so moving folders starts a fresh session in the project.
        all[i].sessionId = nil
        all[i].updatedAt = Date().timeIntervalSince1970
        let moved = all[i]
        saveStore(all)
        return moved
    }

    /// Remove the last user message and any replies after it so the person can edit and resend.
    /// Returns the removed user message text, or nil if there was none.
    func undoLastTurn(threadID: String) -> String? {
        var all = loadStore()
        guard let i = all.firstIndex(where: { $0.id == threadID }),
              let lastUser = all[i].messages.lastIndex(where: { $0.role == "user" }) else { return nil }
        let text = all[i].messages[lastUser].text
        all[i].messages.removeSubrange(lastUser...)
        all[i].sessionId = nil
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

    // MARK: - Interactive turn over official Claude Code stream-json

    /// Write a clean MCP config pointing only at AstroHunter's tools server (no proxy, no user hook leakage).
    private func writeMCPConfig(toolsBinary: String) -> String {
        let config: [String: Any] = [
            "mcpServers": [
                "astrohunter": [
                    "command": toolsBinary,
                    "args": [] as [String],
                    "env": [
                        "ASTROHUNTER_PROJECTS_HOME": Paths.projectsHome.path,
                        "ASTROHUNTER_GITHUB_HOME": Paths.githubHome.path,
                        "ASTROHUNTER_KEYS": Keys.file.path,
                    ],
                ],
            ],
        ]
        if let data = try? JSONSerialization.data(withJSONObject: config, options: [.prettyPrinted, .sortedKeys]) {
            try? data.write(to: mcpConfigURL, options: .atomic)
        }
        return mcpConfigURL.path
    }

    /// Translate one Claude Code `stream-json` line into zero or more Codex-compatible notifications for `ChatModel`.
    nonisolated static func translateStreamJSON(
        _ line: JSON,
        threadID: String,
        turnID: String,
        assistantItemID: String,
        toolMeta: inout [String: (server: String?, tool: String, args: JSON)]
    ) -> (events: [(String, JSON)], sessionID: String?, finalText: String?, usageLeft: Int?, usageNote: String?, error: String?) {
        let type = line["type"] as? String ?? ""
        var events: [(String, JSON)] = []
        var sessionID: String?
        var finalText: String?
        var left: Int?
        var note: String?
        var errorMessage: String?

        if let sid = line["session_id"] as? String, !sid.isEmpty { sessionID = sid }

        switch type {
        case "stream_event":
            if let ev = line["event"] as? JSON, ev["type"] as? String == "content_block_delta",
               let delta = ev["delta"] as? JSON, delta["type"] as? String == "text_delta",
               let chunk = delta["text"] as? String, !chunk.isEmpty {
                events.append(("item/agentMessage/delta", ["threadId": threadID, "itemId": assistantItemID, "delta": chunk]))
            }
        case "assistant":
            let message = line["message"] as? JSON
            if let usage = message?["usage"] as? JSON {
                let input = (usage["input_tokens"] as? Int ?? 0) + (usage["cache_read_input_tokens"] as? Int ?? 0)
                    + (usage["cache_creation_input_tokens"] as? Int ?? 0)
                let output = usage["output_tokens"] as? Int ?? 0
                if input + output > 0 {
                    events.append(("thread/tokenUsage/updated", [
                        "threadId": threadID,
                        "tokenUsage": ["last": ["totalTokens": input + output], "modelContextWindow": 200_000],
                    ]))
                }
            }
            let blocks = (message?["content"] as? [JSON]) ?? []
            for block in blocks where (block["type"] as? String) == "tool_use" {
                let id = block["id"] as? String ?? UUID().uuidString
                if toolMeta[id] != nil { continue }
                let rawName = block["name"] as? String ?? "tool"
                // Claude Code uses ToolSearch internally to load deferred MCP tool schemas; hide that plumbing from chat.
                if rawName == "ToolSearch" { continue }
                let args = block["input"] as? JSON ?? [:]
                if rawName.hasPrefix("mcp__astrohunter__") {
                    let tool = String(rawName.dropFirst("mcp__astrohunter__".count))
                    toolMeta[id] = ("astrohunter", tool, args)
                    events.append(("item/started", [
                        "threadId": threadID, "turnId": turnID,
                        "item": ["id": id, "type": "mcpToolCall", "server": "astrohunter", "tool": tool, "arguments": args, "status": "inProgress"],
                    ]))
                } else {
                    toolMeta[id] = (nil, rawName, args)
                    let desc = (args["command"] as? String) ?? (args["file_path"] as? String) ?? (args["pattern"] as? String) ?? rawName
                    events.append(("item/started", [
                        "threadId": threadID, "turnId": turnID,
                        "item": ["id": id, "type": "commandExecution", "command": "\(rawName) \(desc)", "status": "inProgress"],
                    ]))
                }
            }
        case "user":
            let blocks = ((line["message"] as? JSON)?["content"] as? [JSON]) ?? []
            for block in blocks where (block["type"] as? String) == "tool_result" {
                let id = block["tool_use_id"] as? String ?? ""
                let isErr = block["is_error"] as? Bool == true
                let text: String
                if let s = block["content"] as? String { text = s }
                else if let arr = block["content"] as? [JSON] { text = arr.compactMap { $0["text"] as? String }.joined(separator: "\n") }
                else { text = "" }
                if let meta = toolMeta[id], meta.server == "astrohunter" {
                    var item: JSON = [
                        "id": id, "type": "mcpToolCall", "server": "astrohunter", "tool": meta.tool,
                        "arguments": meta.args, "status": isErr ? "failed" : "completed",
                        "result": ["content": [["type": "text", "text": text]]],
                    ]
                    if isErr { item["error"] = ["message": text] }
                    events.append(("item/completed", ["threadId": threadID, "turnId": turnID, "item": item]))
                } else if let meta = toolMeta[id] {
                    let desc = (meta.args["command"] as? String) ?? (meta.args["file_path"] as? String) ?? (meta.args["pattern"] as? String) ?? meta.tool
                    events.append(("item/completed", [
                        "threadId": threadID, "turnId": turnID,
                        "item": [
                            "id": id, "type": "commandExecution", "command": "\(meta.tool) \(desc)",
                            "status": isErr ? "failed" : "completed", "exitCode": isErr ? 1 : 0,
                            "aggregatedOutput": text,
                        ],
                    ]))
                }
            }
        case "rate_limit_event":
            let info = (line["rate_limit_info"] as? JSON) ?? line
            if let util = info["utilization"] as? Double {
                let pct = util <= 1.0 ? Int(((1.0 - util) * 100.0).rounded()) : Int((100.0 - util).rounded())
                left = max(0, min(100, pct))
                note = info["rateLimitType"] as? String
            }
        case "result":
            let isErr = line["is_error"] as? Bool == true
            let text = (line["result"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if isErr {
                errorMessage = text.isEmpty ? "Claude Code reported an error." : text
            } else if !text.isEmpty {
                finalText = text
            }
            if let usage = line["usage"] as? JSON {
                let input = (usage["input_tokens"] as? Int ?? 0) + (usage["cache_read_input_tokens"] as? Int ?? 0)
                    + (usage["cache_creation_input_tokens"] as? Int ?? 0)
                let output = usage["output_tokens"] as? Int ?? 0
                let window = (line["modelUsage"] as? [String: JSON])?.values.compactMap { $0["contextWindow"] as? Int }.max() ?? 200_000
                events.append(("thread/tokenUsage/updated", [
                    "threadId": threadID,
                    "source": "result",
                    "tokenUsage": ["last": ["totalTokens": input + output], "modelContextWindow": window],
                ]))
            }
        default:
            break
        }
        return (events, sessionID, finalText, left, note, errorMessage)
    }

    /// Drop large base64 image payloads from stream-json tool results before dispatching to the main thread.
    nonisolated static func scrub(_ value: Any) -> Any {
        if let dict = value as? JSON {
            var out = JSON(minimumCapacity: dict.count)
            for (key, inner) in dict {
                if key == "data", let text = inner as? String, text.count > 4096 { out[key] = "" }
                else { out[key] = scrub(inner) }
            }
            return out
        }
        if let list = value as? [Any] { return list.map(scrub) }
        return value
    }

    /// Parse newline-delimited JSON objects from a buffer in one linear pass, leaving any partial line in `buffer`.
    /// When `flushFinal` is true, also parses a trailing line without a newline.
    nonisolated static func drainLines(from buffer: inout Data, flushFinal: Bool = false) -> [JSON] {
        var out: [JSON] = []
        var cursor = buffer.startIndex
        while let nl = buffer[cursor...].firstIndex(of: 0x0A) {
            let slice = buffer[cursor..<nl]
            cursor = buffer.index(after: nl)
            if !slice.isEmpty, let obj = try? JSONSerialization.jsonObject(with: slice) as? JSON,
               let clean = scrub(obj) as? JSON {
                out.append(clean)
            }
        }
        if cursor > buffer.startIndex {
            if cursor == buffer.endIndex {
                let keep = buffer.count <= 1_048_576
                buffer.removeAll(keepingCapacity: keep)
            } else {
                buffer = Data(buffer[cursor...])
            }
        }
        if flushFinal, !buffer.isEmpty {
            let slice = buffer
            buffer.removeAll(keepingCapacity: false)
            if let obj = try? JSONSerialization.jsonObject(with: slice) as? JSON,
               let clean = scrub(obj) as? JSON {
                out.append(clean)
            }
        }
        return out
    }

    /// Non-blocking drain of any bytes already buffered in a pipe after a child exits.
    /// Prevents a grandchild (e.g., an MCP tool server that inherited stdout/stderr) from hanging `readDataToEndOfFile()`.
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

    /// Run one interactive turn in Claude Code's own official CLI with AstroHunter's MCP tools attached.
    func sendTurn(
        threadID: String,
        cwd: String,
        model: String,
        effort: String?,
        instructions: String,
        text: String,
        imagePaths: [String],
        claudeBinary: String,
        toolsBinary: String,
        pathEnv: String
    ) {
        interrupt(threadID)
        let turnID = "cturn-" + UUID().uuidString.lowercased()
        let baseMsgID = "cmsg-" + UUID().uuidString.lowercased()
        let existingSession = thread(id: threadID)?.sessionId
        let alias = ModelInfo.claudeAlias(model)

        updateThread(threadID) { t in
            t.model = model
            t.messages.append(StoredMessage(id: UUID().uuidString, role: "user", text: text, images: imagePaths))
        }

        let mcpPath = writeMCPConfig(toolsBinary: toolsBinary)
        var args = [
            "--restricted",
            "--print",
            "--input-format", "stream-json",
            "--output-format", "stream-json",
            "--include-partial-messages",
            "--verbose",
            "--mcp-config", mcpPath,
            "--strict-mcp-config",
            "--allowedTools", "mcp__astrohunter__*,Read,Glob,Grep",
            "--permission-mode", "dontAsk",
            "--model", alias,
        ]
        if !instructions.isEmpty { args += ["--append-system-prompt", instructions] }
        if let effort, !effort.isEmpty { args += ["--effort", effort] }
        if let existingSession, !existingSession.isEmpty { args += ["--resume", existingSession] }

        let p = Process()
        p.executableURL = URL(fileURLWithPath: claudeBinary)
        p.arguments = args
        p.currentDirectoryURL = URL(fileURLWithPath: cwd)
        p.environment = Self.cleanEnvironment(pathEnv: pathEnv)

        let stdin = Pipe(), stdout = Pipe(), stderr = Pipe()
        p.standardInput = stdin
        p.standardOutput = stdout
        p.standardError = stderr

        onNotification?("turn/started", ["threadId": threadID, "turn": ["id": turnID, "status": "inProgress"]])

        // Dedicated serial queue owns stdout/stderr buffers so terminationHandler drains remaining bytes
        // before dispatching turn/completed to MainActor without risking cross-thread races or grandchild hangs.
        let ioQueue = DispatchQueue(label: "astrohunter.claude.stream.\(turnID)")
        final class PipeBuffers: @unchecked Sendable {
            var stdout = Data()
            var stderr = Data()
            static let maxStderrBytes = 65_536
        }
        let pipes = PipeBuffers()

        // Owned strictly on MainActor; marked @unchecked Sendable so Swift 6 closures dispatching to MainActor stay warning-free.
        final class TurnAccumulator: @unchecked Sendable {
            var toolMeta: [String: (server: String?, tool: String, args: JSON)] = [:]
            var segmentIndex = 0
            var segmentStarted = false
            var segmentText = ""
            var anyStreamedText = false
            var segmentHasStreamedText = false
            var lastStepTokens = 0
            var savedSessionID: String?
            var finalText: String?
            var errorMessage: String?

            init(savedSessionID: String?) {
                self.savedSessionID = savedSessionID
            }

            func currentID(_ base: String) -> String { "\(base)-\(segmentIndex)" }
        }
        let acc = TurnAccumulator(savedSessionID: existingSession)

        @MainActor func processLines(_ lines: [JSON]) {
            guard !self.interruptedTurns.contains(turnID), self.activeProcesses[threadID]?.turnID == turnID else { return }
            for obj in lines {
                let itemID = acc.currentID(baseMsgID)
                let out = Self.translateStreamJSON(obj, threadID: threadID, turnID: turnID, assistantItemID: itemID, toolMeta: &acc.toolMeta)
                if let sid = out.sessionID, sid != acc.savedSessionID {
                    acc.savedSessionID = sid
                    self.updateThread(threadID) { $0.sessionId = sid }
                }
                if let l = out.usageLeft { self.usageLeft = l }
                if let n = out.usageNote { self.usageNote = n }
                if let f = out.finalText { acc.finalText = f }
                if let e = out.error { acc.errorMessage = e }
                for (method, params) in out.events {
                    if method == "thread/tokenUsage/updated" {
                        // `result.usage` sums tokens across every tool call in the turn; keep the last single-call
                        // context fill from `assistant` (updating only `modelContextWindow` if `result` reported one).
                        if params["source"] as? String == "result", acc.lastStepTokens > 0 {
                            let window = (params["tokenUsage"] as? JSON)?["modelContextWindow"] as? Int ?? 200_000
                            self.onNotification?(method, [
                                "threadId": threadID,
                                "tokenUsage": ["last": ["totalTokens": acc.lastStepTokens], "modelContextWindow": window],
                            ])
                        } else {
                            if let last = ((params["tokenUsage"] as? JSON)?["last"] as? JSON)?["totalTokens"] as? Int,
                               params["source"] as? String != "result" {
                                acc.lastStepTokens = last
                            }
                            self.onNotification?(method, params)
                        }
                    } else if method == "item/agentMessage/delta", let chunk = params["delta"] as? String {
                        if !acc.segmentStarted {
                            acc.segmentStarted = true
                            self.onNotification?("item/started", ["threadId": threadID, "turnId": turnID, "item": ["id": itemID, "type": "agentMessage", "text": ""]])
                        }
                        acc.segmentText += chunk
                        acc.anyStreamedText = true
                        acc.segmentHasStreamedText = true
                        self.onNotification?(method, params)
                    } else if method == "item/started", let raw = params["item"] as? JSON, raw["type"] as? String != "agentMessage" {
                        // Close any preceding assistant text bubble before a tool card so text after the tool appears below it.
                        if acc.segmentStarted {
                            let closed = acc.segmentText.trimmingCharacters(in: .whitespacesAndNewlines)
                            self.onNotification?("item/completed", ["threadId": threadID, "turnId": turnID, "item": ["id": itemID, "type": "agentMessage", "text": closed]])
                            if !closed.isEmpty {
                                self.updateThread(threadID) { $0.messages.append(StoredMessage(id: itemID, role: "assistant", text: closed, images: [])) }
                            }
                            acc.segmentIndex += 1
                            acc.segmentStarted = false
                            acc.segmentText = ""
                            acc.segmentHasStreamedText = false
                        }
                        self.onNotification?(method, params)
                    } else {
                        self.onNotification?(method, params)
                    }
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
                let lines = Self.drainLines(from: &pipes.stdout, flushFinal: false)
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
                let finalLines = Self.drainLines(from: &pipes.stdout, flushFinal: true)
                let stderrText = String(decoding: pipes.stderr, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
                let status = proc.terminationStatus
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        guard let self else { return }
                        let wasInterrupted = self.interruptedTurns.remove(turnID) != nil
                        if let current = self.activeProcesses[threadID], current.turnID != turnID {
                            // A newer turn already replaced this process on the same thread: never corrupt its state.
                            return
                        }
                        if !wasInterrupted, !finalLines.isEmpty { processLines(finalLines) }
                        if self.activeProcesses[threadID]?.turnID == turnID {
                            self.activeProcesses.removeValue(forKey: threadID)
                        }
                        let currentID = acc.currentID(baseMsgID)
                        if acc.segmentStarted {
                            let closed = acc.segmentText.trimmingCharacters(in: .whitespacesAndNewlines)
                            self.onNotification?("item/completed", ["threadId": threadID, "turnId": turnID, "item": ["id": currentID, "type": "agentMessage", "text": closed]])
                            if !closed.isEmpty {
                                self.updateThread(threadID) { $0.messages.append(StoredMessage(id: currentID, role: "assistant", text: closed, images: [])) }
                            }
                        } else if !acc.segmentHasStreamedText, let fallback = acc.finalText?.trimmingCharacters(in: .whitespacesAndNewlines), !fallback.isEmpty {
                            self.onNotification?("item/started", ["threadId": threadID, "turnId": turnID, "item": ["id": currentID, "type": "agentMessage", "text": ""]])
                            self.onNotification?("item/completed", ["threadId": threadID, "turnId": turnID, "item": ["id": currentID, "type": "agentMessage", "text": fallback]])
                            self.updateThread(threadID) { $0.messages.append(StoredMessage(id: currentID, role: "assistant", text: fallback, images: [])) }
                        }
                        var turnObj: JSON = ["id": turnID, "status": wasInterrupted ? "interrupted" : (status == 0 && acc.errorMessage == nil ? "completed" : "failed")]
                        if !wasInterrupted, let err = acc.errorMessage ?? (status != 0 && !stderrText.isEmpty ? stderrText : nil), !err.isEmpty {
                            let clean = err.lowercased().contains("authenticat") || err.contains("/login")
                                ? "Claude Code is not signed in. Press Sign in with Claude in Settings, Account and models."
                                : String(err.prefix(300))
                            turnObj["error"] = ["message": clean]
                        }
                        self.onNotification?("turn/completed", ["threadId": threadID, "turn": turnObj])
                    }
                }
            }
        }

        do {
            try p.run()
            activeProcesses[threadID] = (turnID, p)
            // Encode images and write stdin payload off MainActor using Swift's throwing FileHandle API
            // so large attachments never block the UI and EPIPE never raises an uncaught ObjC NSException.
            let writeHandle = stdin.fileHandleForWriting
            let pathsCopy = imagePaths
            let textCopy = text
            DispatchQueue.global(qos: .userInitiated).async {
                var contentBlocks: [[String: Any]] = []
                for path in pathsCopy {
                    guard let data = FileManager.default.contents(atPath: path) else { continue }
                    let ext = URL(fileURLWithPath: path).pathExtension.lowercased()
                    let media = ext == "png" ? "image/png" : ext == "webp" ? "image/webp" : "image/jpeg"
                    contentBlocks.append(["type": "image", "source": ["type": "base64", "media_type": media, "data": data.base64EncodedString()]])
                }
                contentBlocks.append(["type": "text", "text": textCopy])
                let payload: [String: Any] = ["type": "user", "message": ["role": "user", "content": contentBlocks]]
                if JSONSerialization.isValidJSONObject(payload),
                   var lineData = try? JSONSerialization.data(withJSONObject: payload) {
                    lineData.append(0x0A)
                    try? writeHandle.write(contentsOf: lineData)
                }
                try? writeHandle.close()
            }
        } catch {
            stdout.fileHandleForReading.readabilityHandler = nil
            stderr.fileHandleForReading.readabilityHandler = nil
            try? stdout.fileHandleForReading.close()
            try? stderr.fileHandleForReading.close()
            try? stdin.fileHandleForWriting.close()
            onNotification?("turn/completed", ["threadId": threadID, "turn": ["id": turnID, "status": "failed", "error": ["message": "Could not start Claude Code: \(error.localizedDescription)"]]])
        }
    }

    func interrupt(_ threadID: String) {
        guard let entry = activeProcesses.removeValue(forKey: threadID) else { return }
        interruptedTurns.insert(entry.turnID)
        if entry.process.isRunning { entry.process.terminate() }
    }
}
