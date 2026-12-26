import AppKit
import Foundation

struct EngineError: LocalizedError {
    let message: String
    var errorDescription: String? { message }

    /// Providers often wrap their message in JSON; show the sentence inside.
    static func plain(_ raw: String) -> String {
        guard let data = raw.data(using: .utf8), let outer = try? JSONSerialization.jsonObject(with: data) as? JSON else { return raw }
        return (outer["error"] as? JSON)?["message"] as? String ?? outer["message"] as? String ?? raw
    }
}

/// Splits the engine's output into messages on a background queue, so a large reply never stalls the window.
private final class LineParser: @unchecked Sendable {
    private var buffer = Data()

    func feed(_ data: Data) -> [JSON] {
        var out: [JSON] = []
        var rest = data[...]
        // Only the new bytes are searched for a line end, so a reply of many megabytes is read once.
        while let newline = rest.firstIndex(of: 0x0A) {
            buffer.append(rest[..<newline])
            if let message = try? JSONSerialization.jsonObject(with: buffer) as? JSON, let light = Self.scrub(message) as? JSON {
                out.append(light)
            }
            let keep = buffer.count <= 1_048_576
            buffer.removeAll(keepingCapacity: keep)
            rest = rest[rest.index(after: newline)...]
        }
        buffer.append(rest)
        return out
    }

    /// Tool results carry images as long base64 strings. The app shows the files instead, so drop them here.
    private static func scrub(_ value: Any) -> Any {
        if let dict = value as? JSON {
            var out = JSON(minimumCapacity: dict.count)
            for (key, inner) in dict {
                if key == "data", let text = inner as? String, text.count > 4096 { out[key] = "" } else { out[key] = scrub(inner) }
            }
            return out
        }
        if let list = value as? [Any] { return list.map(scrub) }
        return value
    }
}

struct Connection: Identifiable {
    let name: String
    let tools: Int
    var id: String { name }
}

/// Direct stdio JSON-RPC 2.0 client to AstroHunter's own local Python MCP server (`astrohunter-tools`).
///
/// Running direct UI tool calls (Sky, Reveal, Pixels, Blink, Light curves, Batch screen, Practice, Test it blind,
/// New project, Records, Data, second opinions) straight against `astrohunter-tools` removes any dependency on
/// `codex app-server` for Claude-only users and keeps direct tool calls available while Codex is stopped or signed out.
@MainActor
final class ToolsClient {
    private(set) var ready = false {
        didSet { if oldValue != ready { onReadyChanged?(ready) } }
    }
    private(set) var toolCount = 0
    var onReadyChanged: ((Bool) -> Void)?
    private var process: Process?
    private var input: FileHandle?
    private var outputHandle: FileHandle?
    private var nextID = 0
    private var waiting: [Int: CheckedContinuation<JSON, Error>] = [:]
    private var lastBinary: String?
    private var lastPath: String?
    private var lastEnv: [String: String] = [:]
    private var startingTask: Task<Void, Never>?

    func start(toolsBinary: String, path: String, envOverrides: [String: String] = [:], handshakeTimeout: TimeInterval = 30) async {
        if let existing = startingTask, lastBinary == toolsBinary, lastPath == path, lastEnv == envOverrides {
            await existing.value
            return
        }
        let task = Task { @MainActor in
            await self.startNow(toolsBinary: toolsBinary, path: path, envOverrides: envOverrides, handshakeTimeout: handshakeTimeout)
        }
        startingTask = task
        await task.value
        if startingTask == task { startingTask = nil }
    }

    private func startNow(toolsBinary: String, path: String, envOverrides: [String: String], handshakeTimeout: TimeInterval) async {
        stop()
        lastBinary = toolsBinary
        lastPath = path
        lastEnv = envOverrides
        let p = Process()
        p.executableURL = URL(fileURLWithPath: toolsBinary)
        p.arguments = ["--desktop-review"]
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = path
        env["ASTROHUNTER_PROJECTS_HOME"] = Paths.projectsHome.path
        env["ASTROHUNTER_GITHUB_HOME"] = Paths.githubHome.path
        env["ASTROHUNTER_KEYS"] = Keys.file.path
        for (k, v) in envOverrides { env[k] = v }
        p.environment = env
        let stdin = Pipe(), stdout = Pipe()
        p.standardInput = stdin
        p.standardOutput = stdout
        p.standardError = FileHandle.nullDevice
        let parser = LineParser()
        let reader = stdout.fileHandleForReading
        reader.readabilityHandler = { [weak self, weak p] handle in
            let data = handle.availableData
            guard !data.isEmpty else {
                handle.readabilityHandler = nil
                return
            }
            let messages = parser.feed(data)
            guard !messages.isEmpty else { return }
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self, let p, self.process === p else { return }
                    messages.forEach { self.dispatch($0) }
                }
            }
        }
        p.terminationHandler = { [weak self, weak p] _ in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self, let p else { return }
                    self.ended(p)
                }
            }
        }
        do { try p.run() } catch {
            reader.readabilityHandler = nil
            try? reader.close()
            try? stdin.fileHandleForWriting.close()
            return
        }
        process = p
        input = stdin.fileHandleForWriting
        outputHandle = reader
        do {
            let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.7.0"
            _ = try await request("initialize", [
                "protocolVersion": "2024-11-05",
                "capabilities": [:] as JSON,
                "clientInfo": ["name": "astrohunter", "version": version],
            ], timeout: handshakeTimeout)
            _ = send(["jsonrpc": "2.0", "method": "notifications/initialized"])
            ready = true
            if let listed = try? await request("tools/list", [:], timeout: handshakeTimeout),
               let tools = listed["tools"] as? [JSON] {
                toolCount = tools.count
            }
        } catch {
            stop()
        }
    }

    func stop() {
        outputHandle?.readabilityHandler = nil
        try? outputHandle?.close()
        outputHandle = nil
        try? input?.close()
        input = nil
        process?.terminationHandler = nil
        if let proc = process, proc.isRunning { proc.terminate() }
        process = nil
        ready = false
        let all = waiting
        waiting = [:]
        all.values.forEach { $0.resume(throwing: EngineError(message: "The AstroHunter tools server stopped.")) }
    }

    func callTool(_ tool: String, _ arguments: JSON, timeout: TimeInterval? = nil) async throws -> String {
        if !ready, let bin = lastBinary, let path = lastPath {
            await start(toolsBinary: bin, path: path, envOverrides: lastEnv)
        }
        guard ready else { throw EngineError(message: "The AstroHunter tools server is not running.") }
        let out = try await request("tools/call", ["name": tool, "arguments": arguments], timeout: timeout)
        let texts = (out["content"] as? [JSON] ?? []).compactMap { $0["text"] as? String }
        if out["isError"] as? Bool == true { throw EngineError(message: texts.joined(separator: "\n")) }
        return texts.count > 1 ? "[" + texts.joined(separator: ",") + "]" : texts.first ?? ""
    }

    private func ended(_ proc: Process) {
        guard process === proc else { return }
        outputHandle?.readabilityHandler = nil
        try? outputHandle?.close()
        outputHandle = nil
        try? input?.close()
        input = nil
        process = nil
        ready = false
        let all = waiting
        waiting = [:]
        all.values.forEach { $0.resume(throwing: EngineError(message: "The AstroHunter tools server stopped.")) }
    }

    private func cancelWaiter(_ id: Int, reason: String) {
        if let waiter = waiting.removeValue(forKey: id) {
            waiter.resume(throwing: EngineError(message: reason))
        }
    }

    private func request(_ method: String, _ params: JSON = [:], timeout: TimeInterval? = nil) async throws -> JSON {
        guard input != nil else { throw EngineError(message: "The AstroHunter tools server is not running.") }
        nextID += 1
        let id = nextID
        var timer: Task<Void, Never>?
        if let timeout, timeout > 0 {
            timer = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(timeout))
                guard !Task.isCancelled else { return }
                self?.cancelWaiter(id, reason: "The AstroHunter tools server timed out on \(method).")
            }
        }
        defer { timer?.cancel() }
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { waiter in
                waiting[id] = waiter
                if !send(["jsonrpc": "2.0", "id": id, "method": method, "params": params]) {
                    if let removed = waiting.removeValue(forKey: id) {
                        removed.resume(throwing: EngineError(message: "Could not write \(method) to the AstroHunter tools server."))
                    }
                }
            }
        } onCancel: {
            Task { @MainActor [weak self] in
                self?.cancelWaiter(id, reason: "The tools request \(method) was cancelled.")
            }
        }
    }

    @discardableResult
    private func send(_ message: JSON) -> Bool {
        guard let input, JSONSerialization.isValidJSONObject(message),
              var data = try? JSONSerialization.data(withJSONObject: message) else { return false }
        data.append(0x0A)
        do {
            try input.write(contentsOf: data)
            return true
        } catch {
            return false
        }
    }

    private func dispatch(_ message: JSON) {
        guard let id = message["id"] as? Int, let waiter = waiting.removeValue(forKey: id) else { return }
        if let error = message["error"] as? JSON {
            waiter.resume(throwing: EngineError(message: error["message"] as? String ?? "The tools server reported an error."))
        } else {
            waiter.resume(returning: message["result"] as? JSON ?? [:])
        }
    }
}

/// The Codex engine, run as a child process and spoken to in JSON lines.
@MainActor
final class Engine: ObservableObject {
    @Published var ready = false
    /// True when AstroHunter's local MCP tools server is ready for direct UI tool calls (independent of Codex).
    @Published var directToolsReady = false
    /// True when direct tool calls can execute (either via direct `ToolsClient` or via Codex).
    var toolsReady: Bool { directToolsReady || ready }
    @Published var problem: String?
    @Published var account: String?
    @Published var accountType: String?
    @Published var plan: String?
    /// True when the engine runs on a pay-as-you-go OpenAI API key rather than a consumer ChatGPT subscription.
    var isAPIKey: Bool { accountType == "apiKey" || account == "an OpenAI API key" }
    /// True when signed in with a consumer ChatGPT plan, which is limited to interactive human-in-the-loop work.
    var isChatGPTSubscription: Bool { account != nil && !isAPIKey }
    @Published var models: [ModelInfo] = []
    @Published var defaultModel: String?
    @Published var connections: [Connection] = []
    @Published var plugins: [String] = []
    @Published var toolCount = 0
    /// True when the Codex engine accepted AstroHunter's named permission profiles (blocking reads outside the workspace).
    private(set) var usesPermissionProfiles = false

    nonisolated static let workspaceProfile = "astrohunter"
    nonisolated static let readOnlyProfile = "astrohunter_readonly"

    /// Sandbox parameters for `thread/start`: named permission profiles when the engine supports them,
    /// falling back to legacy `sandbox` on older Codex binaries.
    func sandboxParams(readOnly: Bool) -> JSON {
        if usesPermissionProfiles {
            return ["permissions": readOnly ? Self.readOnlyProfile : Self.workspaceProfile]
        }
        return ["sandbox": readOnly ? "read-only" : "workspace-write"]
    }

    /// Build the CLI arguments for `codex app-server`. When `withPermissionProfiles` is true, defines named profiles
    /// that deny filesystem reads across `~` except the active workspace root (and the codex binary's folder if inside `~`).
    nonisolated static func engineArguments(
        codexBinary: String,
        toolsBinary: String,
        extraServers: [ToolServer],
        withPermissionProfiles: Bool = true,
        home: String = Paths.home
    ) -> [String] {
        var arguments = [
            "app-server",
            // Codex's memories hold notes from the person's other chats. A search works from the project's own record,
            // and a blind test must not learn the target's name from a note, so AstroHunter's engine runs without them.
            "-c", "features.memories=false",
            // Avoid running the person's login shell rc files under AstroHunter's process tree on startup.
            "-c", "features.shell_snapshot=false",
            "-c", "mcp_servers.astrohunter.command=\(toml(toolsBinary))",
            "-c", "mcp_servers.astrohunter.args=[]",
            "-c", "mcp_servers.astrohunter.startup_timeout_sec=60",
            // Fetching a sector's target pixel file, or a season of NEOWISE images, can take well over the default five minutes.
            "-c", "mcp_servers.astrohunter.tool_timeout_sec=1200",
            // Newer engines ask before every tool call. AstroHunter's own tools are part of the app, so they are approved here;
            // tools the person adds still ask.
            "-c", "mcp_servers.astrohunter.default_tools_approval_mode=\"approve\"",
            // The engine starts tool servers with only a few of its own variables, so the folders and key file go in
            // the server's own settings.
            "-c", "mcp_servers.astrohunter.env={ASTROHUNTER_PROJECTS_HOME=\(toml(Paths.projectsHome.path)),ASTROHUNTER_GITHUB_HOME=\(toml(Paths.githubHome.path)),ASTROHUNTER_KEYS=\(toml(Keys.file.path))}",
        ]
        if withPermissionProfiles {
            let resolvedDir = URL(fileURLWithPath: codexBinary).resolvingSymlinksInPath().deletingLastPathComponent().path
            let homePrefix = home.hasSuffix("/") ? home : home + "/"
            var wsRules = ["\"~\"=\"deny\"", "\":workspace_roots\"=\"write\""]
            var roRules = ["\"~\"=\"deny\"", "\":workspace_roots\"=\"read\""]
            // Seatbelt runs codex itself as its fs sandbox helper; if the binary lives under ~ (such as AstroHunter's
            // downloaded copy or ~/.local/bin), allow read-only access to that folder so execvp succeeds.
            if resolvedDir.hasPrefix(homePrefix) {
                wsRules.append("\(toml(resolvedDir))=\"read\"")
                roRules.append("\(toml(resolvedDir))=\"read\"")
            }
            arguments += [
                "-c", "default_permissions=\(toml(Self.workspaceProfile))",
                "-c", "permissions.\(Self.workspaceProfile).extends=\":workspace\"",
                "-c", "permissions.\(Self.workspaceProfile).filesystem={\(wsRules.joined(separator: ","))}",
                "-c", "permissions.\(Self.readOnlyProfile).extends=\":read-only\"",
                "-c", "permissions.\(Self.readOnlyProfile).filesystem={\(roRules.joined(separator: ","))}",
            ]
        }
        for server in extraServers {
            let parts = Self.words(server.command)
            guard let command = parts.first, !server.key.isEmpty else { continue }
            arguments += ["-c", "mcp_servers.\(server.key).command=\(toml(command))",
                          "-c", "mcp_servers.\(server.key).args=[\(parts.dropFirst().map(toml).joined(separator: ","))]"]
        }
        return arguments
    }

    var onNotification: ((String, JSON) -> Void)?
    var onServerRequest: ((Any, String, JSON) -> Void)?
    var onEnded: (() -> Void)?

    private var process: Process?
    private let toolsClient = ToolsClient()
    /// Whether the engine process is up, so it can be asked to sign in before its models are listed.
    var running: Bool { process?.isRunning == true }
    private var input: FileHandle?
    private var outputHandle: FileHandle?
    private var nextID = 0
    private var waiting: [Int: CheckedContinuation<JSON, Error>] = [:]
    private var serviceThread: String?
    private var connectionsLoaded = false
    /// True once the engine has said what else is connected, so a page can tell "none" from "not read yet".
    @Published private(set) var connectionsRead = false

    init() {
        toolsClient.onReadyChanged = { [weak self] isReady in
            self?.directToolsReady = isReady
        }
    }

    /// Start the direct local MCP tools server so Sky, Reveal, Pixels, Blink, New project, Batch, Practice,
    /// Test it blind, Records and Data work without Codex.
    func startTools(toolsBinary: String, path: String) async {
        await toolsClient.start(toolsBinary: toolsBinary, path: path)
        directToolsReady = toolsClient.ready
        if toolsClient.toolCount > 0 { toolCount = toolsClient.toolCount }
    }

    func stopTools() {
        toolsClient.stop()
        directToolsReady = false
    }

    func start(codex: String, toolsBinary: String, path: String, extraServers: [ToolServer], handshakeTimeout: TimeInterval = 45) async {
        // Prefer named permission profiles that block reads outside the project folder; fall back cleanly on older Codex binaries.
        if await launchEngine(codex: codex, toolsBinary: toolsBinary, path: path, extraServers: extraServers, handshakeTimeout: handshakeTimeout, withPermissionProfiles: true) {
            return
        }
        _ = await launchEngine(codex: codex, toolsBinary: toolsBinary, path: path, extraServers: extraServers, handshakeTimeout: handshakeTimeout, withPermissionProfiles: false)
    }

    private func launchEngine(
        codex: String,
        toolsBinary: String,
        path: String,
        extraServers: [ToolServer],
        handshakeTimeout: TimeInterval,
        withPermissionProfiles: Bool
    ) async -> Bool {
        stop()
        problem = nil
        connectionsLoaded = false
        connectionsRead = false
        usesPermissionProfiles = false
        let resolvedCodex = URL(fileURLWithPath: codex).resolvingSymlinksInPath().path
        let p = Process()
        p.executableURL = URL(fileURLWithPath: resolvedCodex)
        p.arguments = Self.engineArguments(
            codexBinary: resolvedCodex,
            toolsBinary: toolsBinary,
            extraServers: extraServers,
            withPermissionProfiles: withPermissionProfiles
        )
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = path
        env.removeValue(forKey: "OPENAI_BASE_URL")
        // The engine keeps its chats in AstroHunter's own folder, so they do not appear in the Codex app.
        Paths.prepareCodexHome()
        env["CODEX_HOME"] = Paths.codexHome.path
        p.environment = env
        let stdin = Pipe(), stdout = Pipe()
        p.standardInput = stdin
        p.standardOutput = stdout
        p.standardError = FileHandle.nullDevice
        let parser = LineParser()
        let reader = stdout.fileHandleForReading
        reader.readabilityHandler = { [weak self, weak p] handle in
            let data = handle.availableData
            guard !data.isEmpty else {
                handle.readabilityHandler = nil
                return
            }
            let messages = parser.feed(data)
            guard !messages.isEmpty else { return }
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self, let p, self.process === p else { return }
                    messages.forEach { self.dispatch($0) }
                }
            }
        }
        p.terminationHandler = { [weak self, weak p] _ in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self, let p else { return }
                    self.ended(p)
                }
            }
        }
        do { try p.run() } catch {
            reader.readabilityHandler = nil
            try? reader.close()
            try? stdin.fileHandleForWriting.close()
            problem = "Could not start the Codex engine: \(error.localizedDescription)"
            return false
        }
        process = p
        input = stdin.fileHandleForWriting
        outputHandle = reader
        do {
            // The experimental API is needed to read chats the engine stores page by page.
            _ = try await request("initialize", ["clientInfo": ["name": "astrohunter", "title": "AstroHunter", "version": Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.7.0"],
                                                 "capabilities": ["experimentalApi": true]], timeout: handshakeTimeout)
            _ = send(["method": "initialized"])
            if withPermissionProfiles, let listed = try? await request("permissionProfile/list", [:], timeout: handshakeTimeout),
               let rows = listed["data"] as? [JSON] {
                let allowed = Set(rows.compactMap { ($0["allowed"] as? Bool ?? true) ? ($0["id"] as? String) : nil })
                usesPermissionProfiles = allowed.contains(Self.workspaceProfile) && allowed.contains(Self.readOnlyProfile)
            }
            let who = try await request("account/read", [:], timeout: handshakeTimeout)
            if let acct = who["account"] as? JSON {
                account = Self.who(acct)
                accountType = acct["type"] as? String
                plan = acct["planType"] as? String
            } else {
                account = nil
                accountType = nil
                plan = nil
            }
            try await loadModels(timeout: handshakeTimeout)
            var serviceParams: JSON = ["cwd": Paths.general.path, "ephemeral": true, "approvalPolicy": "never"]
            serviceParams.merge(sandboxParams(readOnly: true)) { _, new in new }
            let service = try await request("thread/start", serviceParams, timeout: handshakeTimeout)
            serviceThread = (service["thread"] as? JSON)?["id"] as? String
            defaultModel = service["model"] as? String
            ready = true
            return true
        } catch {
            problem = "The Codex engine did not answer: \(error.localizedDescription)"
            stop()
            return false
        }
    }

    func stop() {
        outputHandle?.readabilityHandler = nil
        try? outputHandle?.close()
        outputHandle = nil
        try? input?.close()
        input = nil
        process?.terminationHandler = nil
        if let proc = process, proc.isRunning { proc.terminate() }
        process = nil
        let wasActive = ready || !waiting.isEmpty
        ready = false
        serviceThread = nil
        let all = waiting
        waiting = [:]
        all.values.forEach { $0.resume(throwing: EngineError(message: "The Codex engine stopped.")) }
        if wasActive { onEnded?() }
    }

    private func ended(_ proc: Process) {
        guard process === proc else { return }
        outputHandle?.readabilityHandler = nil
        try? outputHandle?.close()
        outputHandle = nil
        try? input?.close()
        input = nil
        process = nil
        ready = false
        serviceThread = nil
        problem = "The Codex engine stopped."
        let all = waiting
        waiting = [:]
        all.values.forEach { $0.resume(throwing: EngineError(message: "The Codex engine stopped.")) }
        onEnded?()
    }

    private func loadModels(timeout: TimeInterval? = nil) async throws {
        var found: [ModelInfo] = []
        var cursor: String?
        repeat {
            var params: JSON = ["limit": 100]
            if let cursor { params["cursor"] = cursor }
            let page = try await request("model/list", params, timeout: timeout)
            for m in page["data"] as? [JSON] ?? [] where (m["hidden"] as? Bool) != true && !ModelInfo.unsupported(m["id"] as? String ?? "") {
                let inputs = m["inputModalities"] as? [String] ?? []
                found.append(ModelInfo(
                    id: m["id"] as? String ?? "",
                    name: m["displayName"] as? String ?? (m["id"] as? String ?? ""),
                    readsImages: inputs.contains("image"), hearsAudio: inputs.contains("audio"),
                    isDefault: m["isDefault"] as? Bool ?? false,
                    efforts: (m["supportedReasoningEfforts"] as? [JSON] ?? []).compactMap { $0["reasoningEffort"] as? String },
                    defaultEffort: m["defaultReasoningEffort"] as? String,
                    effortNotes: Dictionary((m["supportedReasoningEfforts"] as? [JSON] ?? []).compactMap { step in
                        guard let id = step["reasoningEffort"] as? String, let note = step["description"] as? String else { return nil }
                        return (id, note)
                    }, uniquingKeysWith: { first, _ in first })))
            }
            cursor = page["nextCursor"] as? String
        } while cursor != nil
        models = found
    }

    /// What the person's Codex setup adds: other tool servers and enabled plugins.
    /// Asked once per engine start, since listing every server's tools takes the engine a few seconds.
    func loadConnections() async {
        guard ready, !connectionsLoaded else { return }
        connectionsLoaded = true
        if let listed = try? await request("mcpServerStatus/list") {
            let servers = listed["data"] as? [JSON] ?? []
            toolCount = (servers.first { $0["name"] as? String == "astrohunter" }?["tools"] as? JSON)?.count ?? 0
            connections = servers.compactMap { server in
                guard let name = server["name"] as? String, name != "astrohunter" else { return nil }
                return Connection(name: name, tools: (server["tools"] as? JSON)?.count ?? 0)
            }.sorted { $0.tools > $1.tools }
        }
        if let installed = try? await request("plugin/installed") {
            plugins = (installed["marketplaces"] as? [JSON] ?? []).flatMap { $0["plugins"] as? [JSON] ?? [] }
                .filter { $0["installed"] as? Bool == true && $0["enabled"] as? Bool == true }
                .compactMap { $0["name"] as? String }.sorted()
        }
        connectionsRead = true
    }

    // MARK: talking to the engine

    /// Sign the engine in with ChatGPT from the app: it hands out a sign-in page, the person signs in in their browser,
    /// and the account shows here once the engine has it. AstroHunter never sees the password.
    func signIn() async throws {
        let reply = try await request("account/login/start", ["type": "chatgpt"])
        guard let link = reply["authUrl"] as? String, let url = URL(string: link) else { throw EngineError(message: "The engine gave no sign-in page.") }
        NSWorkspace.shared.open(url)
        for _ in 0..<300 {
            try await Task.sleep(for: .seconds(1))
            if let who = try? await request("account/read"), let acct = who["account"] as? JSON {
                account = Self.who(acct)
                accountType = acct["type"] as? String
                plan = acct["planType"] as? String
                return
            }
        }
        throw EngineError(message: "Sign-in did not finish within five minutes. Press Sign in to try again.")
    }

    /// Sign the engine in with an OpenAI API key, for a person without a ChatGPT plan. Each request is billed to the key.
    func signIn(apiKey: String) async throws {
        let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        // The engine takes any text as a key, so ask OpenAI first: a mistyped key should fail here, not at the first search.
        var check = URLRequest(url: URL(string: "https://api.openai.com/v1/models")!)
        check.setValue("Bearer " + key, forHTTPHeaderField: "Authorization")
        check.timeoutInterval = 15
        let status: Int
        do { status = ((try await URLSession.shared.data(for: check)).1 as? HTTPURLResponse)?.statusCode ?? 0 }
        catch { throw EngineError(message: "Could not reach OpenAI to check the key: \(error.localizedDescription)") }
        guard status == 200 else {
            throw EngineError(message: status == 401 ? "OpenAI did not accept the key. Check it and paste it again." : "OpenAI answered \(status) when the key was checked.")
        }
        _ = try await request("account/login/start", ["type": "apiKey", "apiKey": key])
        guard let acct = (try await request("account/read"))["account"] as? JSON else { throw EngineError(message: "The engine did not take the key.") }
        // Save the key in AstroHunter's mode-600 keys.json so direct OpenAI second opinions work too.
        Keys.write("openai_api_key", key)
        account = Self.who(acct)
        accountType = acct["type"] as? String ?? "apiKey"
        plan = nil
    }

    /// Sign out of AstroHunter's isolated Codex folder without touching ~/.codex/auth.json.
    func signOut() {
        stop()
        let auth = Paths.codexHome.appendingPathComponent("auth.json")
        try? FileManager.default.removeItem(at: auth)
        account = nil
        accountType = nil
        plan = nil
        models = []
    }

    /// The account in words: an email for a ChatGPT sign-in, or what kind of key it is.
    static func who(_ acct: JSON) -> String {
        if let email = acct["email"] as? String, !email.isEmpty { return email }
        switch acct["type"] as? String {
        case "apiKey": return "an OpenAI API key"
        case "amazonBedrock": return "Amazon Bedrock"
        default: return acct["type"] as? String ?? "an account"
        }
    }

    private func cancelWaiter(_ id: Int, reason: String) {
        if let waiter = waiting.removeValue(forKey: id) {
            waiter.resume(throwing: EngineError(message: reason))
        }
    }

    func request(_ method: String, _ params: JSON = [:], timeout: TimeInterval? = nil) async throws -> JSON {
        guard input != nil else { throw EngineError(message: "The Codex engine is not running.") }
        nextID += 1
        let id = nextID
        var timer: Task<Void, Never>?
        if let timeout, timeout > 0 {
            timer = Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(timeout))
                guard !Task.isCancelled else { return }
                self?.cancelWaiter(id, reason: "The Codex engine timed out on \(method).")
            }
        }
        defer { timer?.cancel() }
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { waiter in
                waiting[id] = waiter
                if !send(["id": id, "method": method, "params": params]) {
                    if let removed = waiting.removeValue(forKey: id) {
                        removed.resume(throwing: EngineError(message: "Could not write \(method) to the Codex engine."))
                    }
                }
            }
        } onCancel: {
            Task { @MainActor [weak self] in
                self?.cancelWaiter(id, reason: "The engine request \(method) was cancelled.")
            }
        }
    }

    func respond(to id: Any, result: JSON) { _ = send(["id": id, "result": result]) }

    func refuse(_ id: Any, _ why: String) { _ = send(["id": id, "error": ["code": -32601, "message": why]]) }

    /// Call one AstroHunter tool directly, without an agent, and return its text.
    /// Prefers the direct local `astrohunter-tools` MCP process (so Claude-only users need zero Codex),
    /// falling back to Codex's MCP bridge only when the direct tools server is unavailable.
    func callTool(_ tool: String, _ arguments: JSON) async throws -> String {
        let desktopOnly = ["decide_target", "review_target", "ask_sky_opinion", "run_scorecard",
                           "review_scorecard_case", "record_scorecard_baseline", "new_practice",
                           "answer_practice", "practice_history", "report_follow_up"]
        if toolsClient.ready || !ready || desktopOnly.contains(tool) {
            let reply = try await toolsClient.callTool(tool, arguments)
            directToolsReady = toolsClient.ready
            return reply
        }
        let out = try await request("mcpServer/tool/call", [
            "threadId": serviceThread ?? "", "server": "astrohunter", "tool": tool, "arguments": arguments,
        ])
        let texts = (out["content"] as? [JSON] ?? []).compactMap { $0["text"] as? String }
        if out["isError"] as? Bool == true { throw EngineError(message: texts.joined(separator: "\n")) }
        // A tool that returns a list sends one block per entry; put them back together as one JSON list.
        return texts.count > 1 ? "[" + texts.joined(separator: ",") + "]" : texts.first ?? ""
    }

    /// The entries of a tool reply that is a list, or a single entry.
    static func rows(_ text: String) -> [JSON] {
        let parsed = try? JSONSerialization.jsonObject(with: Data(text.utf8))
        if let list = parsed as? [JSON] { return list }
        if let one = parsed as? JSON { return [one] }
        return []
    }

    @discardableResult
    private func send(_ message: JSON) -> Bool {
        guard let input, JSONSerialization.isValidJSONObject(message),
              var data = try? JSONSerialization.data(withJSONObject: message) else { return false }
        data.append(0x0A)
        do {
            try input.write(contentsOf: data)
            return true
        } catch {
            return false
        }
    }

    private func dispatch(_ message: JSON) {
        let method = message["method"] as? String
        if let method, let id = message["id"] {
            onServerRequest?(id, method, message["params"] as? JSON ?? [:])
        } else if let method {
            onNotification?(method, message["params"] as? JSON ?? [:])
        } else if let id = message["id"] as? Int, let waiter = waiting.removeValue(forKey: id) {
            if let error = message["error"] as? JSON {
                waiter.resume(throwing: EngineError(message: error["message"] as? String ?? "The engine reported an error."))
            } else {
                waiter.resume(returning: message["result"] as? JSON ?? [:])
            }
        }
    }

    nonisolated private static func toml(_ s: String) -> String {
        "\"" + s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }

    /// Split a command into words, keeping anything inside double quotes together so paths may hold spaces.
    nonisolated static func words(_ command: String) -> [String] {
        var out: [String] = []
        var word = ""
        var quoted = false
        for c in command {
            if c == "\"" { quoted.toggle() } else if c == " ", !quoted {
                if !word.isEmpty { out.append(word); word = "" }
            } else { word.append(c) }
        }
        if !word.isEmpty { out.append(word) }
        return out
    }
}
