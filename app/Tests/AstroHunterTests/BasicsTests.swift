import XCTest
@testable import AstroHunter

/// The day-one basics that can be checked without the window: telling versions apart, and keeping locations out of
/// a problem report.
final class BasicsTests: XCTestCase {
    @MainActor
    func testProblemDraftExcludesRawMessagesAndPaths() throws {
        let app = AppState(startEngine: false)
        app.setup.codexVersion = "codex-cli 0.123.4"
        app.engine.problem = "Bearer synthetic-sample /Users/example/notes filename.md"
        let url = try XCTUnwrap(ProblemReport.draft(app: app))
        let parts = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false))
        XCTAssertEqual(parts.host, "github.com")
        XCTAssertEqual(parts.path, "/chrissotraidis/astrohunter/issues/new")
        let body = try XCTUnwrap(parts.queryItems?.first { $0.name == "body" }?.value)
        XCTAssertTrue(body.contains("0.123.4"))
        for forbidden in ["synthetic-sample", "example/notes", "filename.md", "perf.log"] {
            XCTAssertFalse(body.contains(forbidden))
        }
        app.setup.codexVersion = "0.123.4 /Users/example/notes"
        XCTAssertFalse(try XCTUnwrap(ProblemReport.draft(app: app)).absoluteString.contains("example"))
    }

    @MainActor
    func testIndependentOpinionsKeepMacBusyUntilBothFinish() async throws {
        let app = AppState(startEngine: false)
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let script = dir.appendingPathComponent("fake-mcp.py")
        let py = """
        #!/usr/bin/env python3
        import json, sys, time
        for line in sys.stdin:
            msg = json.loads(line)
            if "id" not in msg: continue
            if msg["method"] == "initialize":
                out = {"protocolVersion":"2024-11-05","capabilities":{"tools":{}},"serverInfo":{"name":"test","version":"1"}}
            elif msg["method"] == "tools/list":
                out = {"tools":[{"name":"ask_sky_opinion"}]}
            else:
                time.sleep(.25)
                out = {"isError": True, "content":[{"type":"text","text":"Simulated error"}]}
            print(json.dumps({"jsonrpc":"2.0", "id":msg["id"], "result":out}), flush=True)
        """
        try py.write(to: script, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)
        await app.engine.startTools(toolsBinary: script.path, path: "/usr/bin:/bin")
        defer { app.engine.stopTools() }
        XCTAssertTrue(app.engine.directToolsReady)
        XCTAssertFalse(app.working)
        defer { Awake.set(false) }
        let first = Task { await app.askSkyOpinion(dir.path) }
        try await Task.sleep(for: .milliseconds(60))
        XCTAssertTrue(app.working)
        Awake.set(app.working)
        XCTAssertTrue(Awake.holding)
        let second = Task { await app.askSkyOpinion(dir.path) }
        let error = await first.value
        XCTAssertTrue(error?.contains("Simulated error") == true)
        XCTAssertTrue(app.working)
        Awake.set(app.working)
        XCTAssertTrue(Awake.holding)
        _ = await second.value
        XCTAssertFalse(app.working)
        Awake.set(app.working)
        XCTAssertFalse(Awake.holding)
    }

    func testReportVersionsKeepEarlierRepliesSeparate() {
        let current = ReportFollowUp.Version(file: "sample.md", sha256: "new")
        let old = ReportFollowUp.Version(file: "sample.md", sha256: "old")
        let entry = ReportFollowUp.Event(file: old.file, sha256: old.sha256, action: "submitted",
                                         by: "Test", note: "Test", recorded: "Today", undo_reason: nil)
        let log = ReportFollowUp.Log(reports: [current], history: [entry], revision: "1")
        XCTAssertEqual(log.choices, [current, old])
        XCTAssertTrue(log.submitted(old))
        XCTAssertFalse(log.submitted(current))
    }

    func testSkyZoomAndPanKeepCoordinatePickingAligned() throws {
        let size = CGSize(width: 650, height: 300)
        let base = SkyMap.frame(in: size)
        let target = SkyMap.point(ra: 42, dec: -19, in: base)
        let frame = SkyMap.viewport(base, zoom: 4, center: target)
        let (ra, dec) = try XCTUnwrap(SkyMap.sky(at: CGPoint(x: base.midX, y: base.midY), in: frame))
        XCTAssertEqual(ra, 42, accuracy: 0.00001)
        XCTAssertEqual(dec, -19, accuracy: 0.00001)
        XCTAssertEqual(SkyMap.viewport(base, zoom: 1, center: target), base)
        let edge = SkyMap.viewport(base, zoom: 8, center: CGPoint(x: -500, y: 900))
        XCTAssertEqual(edge.minX, base.minX)
        XCTAssertEqual(edge.maxY, base.maxY)
        XCTAssertNil(SkyMap.sky(at: CGPoint(x: base.minX, y: base.maxY), in: edge))
    }

    func testReviewRecognizesProjectAliasesAndIgnoresUndoneDecisions() throws {
        let fm = FileManager.default
        let folder = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? fm.removeItem(at: folder) }
        let root = folder.appendingPathComponent("star")
        let alias = folder.appendingPathComponent("alias")
        try fm.createDirectory(at: root.appendingPathComponent("case"), withIntermediateDirectories: true)
        try fm.createSymbolicLink(at: alias, withDestinationURL: root)
        XCTAssertEqual(ProjectStore.identity(root.path), ProjectStore.identity(alias.path))
        try Data("{}".utf8).write(to: root.appendingPathComponent("case/target.json"))
        let history = #"[{"words":"First"},{"words":"Second","undone_at":"now"}]"#
        try Data(history.utf8).write(to: root.appendingPathComponent("case/decisions.json"))
        let sky = try XCTUnwrap(SkyCase.read(alias.path))
        XCTAssertEqual(sky.decisions.count, 1)
        XCTAssertEqual(sky.decisions.last?["words"] as? String, "First")
    }

    func testNewerVersions() {
        XCTAssertTrue(Updates.isNewer("v0.3.0", than: "0.2.0"))
        XCTAssertTrue(Updates.isNewer("0.10", than: "0.9.4"))
        XCTAssertFalse(Updates.isNewer("v0.2.0", than: "0.2.0"))
        XCTAssertFalse(Updates.isNewer("0.2", than: "0.2.0"))
        XCTAssertFalse(Updates.isNewer("v0.1.9", than: "0.2.0"))
    }

    /// Safe Codex config sanitization drops proxy providers, base URLs and custom catalogs while keeping safe settings.
    func testSanitizedCodexConfigDropsProxiesAndIsolatesAuth() throws {
        let codex = URL(fileURLWithPath: "/Users/someone/.codex")
        let raw = """
        model = "gpt-5"
        model_provider = "opencodex"
        openai_base_url = "http://127.0.0.1:10100/v1"
        model_catalog_json = "opencodex-catalog.json"
        model_reasoning_effort = "medium"
        sandbox_mode = "danger-full-access"
        approval_policy = "on-request"
        default_permissions = "custom"

        [permissions.custom]
        extends = ":danger-full-access"

        [model_providers.opencodex]
        base_url = "http://localhost:10100/v1"

        [profiles.work]
        model = "gpt-5"

        [features]
        memories = false

        [plugins.astrohunter]
        enabled = true

        [shell_environment_policy]
        set = { OPENAI_BASE_URL = "http://127.0.0.1:10100/v1" }
        inherit = "core"
        """
        let clean = Paths.sanitizedCodexConfig(raw, in: codex)
        XCTAssertTrue(clean.contains("model_reasoning_effort = \"medium\""))
        XCTAssertTrue(clean.contains("[features]"))
        XCTAssertTrue(clean.contains("memories = false"))
        XCTAssertTrue(clean.contains("[plugins.astrohunter]"))
        XCTAssertTrue(clean.contains("inherit = \"core\""))
        for forbidden in ["opencodex", "127.0.0.1", "localhost", "10100", "[model_providers", "[profiles", "base_url", "catalog_json", "sandbox_mode", "approval_policy", "default_permissions", "[permissions"] {
            XCTAssertFalse(clean.lowercased().contains(forbidden), "Found forbidden token \(forbidden) in sanitized config")
        }

        // isolateCodexAuth removes a legacy symlink without touching the target ~/.codex/auth.json.
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("codex-iso-\(UUID().uuidString)")
        let target = tmp.appendingPathComponent("desktop-auth.json")
        let home = tmp.appendingPathComponent("Codex")
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        try Data("{\"token\":\"desktop\"}".utf8).write(to: target)
        let link = home.appendingPathComponent("auth.json")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: target)
        Paths.isolateCodexAuth(in: home)
        XCTAssertFalse(FileManager.default.fileExists(atPath: link.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: target.path))

        // Routed third-party proxy IDs are rejected for Codex.
        XCTAssertTrue(ModelInfo.unsupported("primary/gpt-6-luna"))
        XCTAssertTrue(ModelInfo.unsupported("anthropic/claude-sonnet-5-5"))
        XCTAssertTrue(ModelInfo.unsupported("google/gemini-3"))
        XCTAssertFalse(ModelInfo.unsupported("gpt-6-luna"))
        XCTAssertFalse(ModelInfo.unsupported("gpt-6.1-terra"))
    }

    /// Freeing space removes only downloads no project holds: a file linked from a project stays, and counts once.
    func testFreeingKeepsWhatProjectsHold() throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("disk-\(UUID().uuidString)")
        let cache = base.appendingPathComponent("cache"), project = base.appendingPathComponent("project")
        try FileManager.default.createDirectory(at: cache.appendingPathComponent("points"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: project.appendingPathComponent("data"), withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: base); unsetenv("ASTROHUNTER_CACHE") }
        setenv("ASTROHUNTER_CACHE", cache.path, 1)
        let loose = cache.appendingPathComponent("points/loose.npz"), held = cache.appendingPathComponent("points/held.npz")
        try Data(count: 200_000).write(to: loose)
        try Data("{}".utf8).write(to: cache.appendingPathComponent("points/loose.json"))
        try Data(count: 300_000).write(to: held)
        try FileManager.default.linkItem(at: held, to: project.appendingPathComponent("data/points.npz"))

        let use = DiskUse.measure([project.path])
        XCTAssertEqual(use.looseFiles, [loose.path])
        XCTAssertGreaterThanOrEqual(use.projects, 300_000)
        XCTAssertLessThan(use.cache, 300_000)   // the linked file counted once, in the project
        XCTAssertGreaterThan(DiskUse.free(use.looseFiles + [held.path]), 0)
        XCTAssertFalse(FileManager.default.fileExists(atPath: loose.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: cache.appendingPathComponent("points/loose.json").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: held.path))   // held by a project: never removed
    }

    func testReportsCarryNoLocations() {
        // Made-up numbers, put together here so no coordinate is written in the repository.
        let north = "34." + "123456", west = "-91." + "654321"
        let text = "Tile at \(north), \(west) in " + Paths.home + "/AstroHunter/x; version 0.2.0, 12.5 m"
        let clean = ProblemReport.clean(text)
        XCTAssertFalse(clean.contains(north))
        XCTAssertFalse(clean.contains(west.dropFirst()))
        XCTAssertFalse(clean.contains(Paths.home + "/"))
        XCTAssertTrue(clean.contains("version 0.2.0, 12.5 m"))
        XCTAssertTrue(clean.contains("~/AstroHunter/x"))
    }

    func testAllowedLocalURLAndDirectAPIHelpers() {
        XCTAssertEqual(Keys.allowedLocalURL("http://127.0.0.1:11434/v1/")?.absoluteString, "http://127.0.0.1:11434/v1")
        XCTAssertEqual(Keys.allowedLocalURL("http://localhost:1234/v1")?.absoluteString, "http://localhost:1234/v1")
        XCTAssertNil(Keys.allowedLocalURL("http://127.0.0.1:10100/v1"))
        XCTAssertNil(Keys.allowedLocalURL("https://example.com/v1"))
        XCTAssertNil(Keys.allowedLocalURL("file:///etc/passwd"))

        XCTAssertTrue(ModelInfo.viaDirectAPI("anthropic/claude-sonnet-5-5"))
        XCTAssertTrue(ModelInfo.viaDirectAPI("openai/gpt-6-luna"))
        XCTAssertTrue(ModelInfo.viaDirectAPI("local/qwen2.5-vl"))
        XCTAssertFalse(ModelInfo.viaDirectAPI("gpt-6-luna"))
        XCTAssertEqual(ModelInfo.harnessName("anthropic/claude-sonnet-5-5"), "Anthropic API")
        XCTAssertEqual(ModelInfo.harnessName("openai/gpt-6-luna"), "OpenAI API")
        XCTAssertEqual(ModelInfo.harnessName("local/qwen2.5-vl"), "Local server")
        XCTAssertEqual(ModelInfo.harnessName("gpt-6-luna"), "Codex")
    }

    @MainActor
    func testTimedResearchGuardRequiresOpenAIAPIKey() {
        XCTAssertFalse(AppState.canRunTimedResearch(isAPIKey: false))
        XCTAssertTrue(AppState.canRunTimedResearch(isAPIKey: true))

        let engine = Engine()
        XCTAssertFalse(engine.isAPIKey)
        XCTAssertFalse(engine.isChatGPTSubscription)

        engine.account = "person@example.org"
        engine.accountType = "chatgpt"
        XCTAssertFalse(engine.isAPIKey)
        XCTAssertTrue(engine.isChatGPTSubscription)

        engine.account = "an OpenAI API key"
        engine.accountType = "apiKey"
        XCTAssertTrue(engine.isAPIKey)
        XCTAssertFalse(engine.isChatGPTSubscription)
    }

    @MainActor
    func testToolsClientRunsDirectMCPWithoutCodex() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("astrohunter-tools-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let script = dir.appendingPathComponent("fake-mcp.py")
        let py = """
        #!/usr/bin/env python3
        import json, os, sys
        for raw in sys.stdin:
            raw = raw.strip()
            if not raw:
                continue
            msg = json.loads(raw)
            mid = msg.get("id")
            method = msg.get("method")
            if method == "initialize":
                out = {"jsonrpc": "2.0", "id": mid, "result": {"protocolVersion": "2024-11-05", "capabilities": {"tools": {}}, "serverInfo": {"name": "fake", "version": "0.1"}}}
            elif method == "tools/list":
                out = {"jsonrpc": "2.0", "id": mid, "result": {"tools": [{"name": "ping"}, {"name": "rows"}, {"name": "fail"}]}}
            elif method == "tools/call":
                name = msg["params"]["name"]
                args = msg["params"].get("arguments", {})
                if name == "ping":
                    out = {"jsonrpc": "2.0", "id": mid, "result": {"content": [{"type": "text", "text": json.dumps({"echo": args.get("msg"), "has_keys": bool(os.environ.get("ASTROHUNTER_KEYS"))})}], "isError": False}}
                elif name == "rows":
                    out = {"jsonrpc": "2.0", "id": mid, "result": {"content": [{"type": "text", "text": "{\\"a\\":1}"}, {"type": "text", "text": "{\\"a\\":2}"}], "isError": False}}
                else:
                    out = {"jsonrpc": "2.0", "id": mid, "result": {"content": [{"type": "text", "text": "boom"}], "isError": True}}
            else:
                continue
            sys.stdout.write(json.dumps(out) + "\\n")
            sys.stdout.flush()
        """
        try py.write(to: script, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)

        let client = ToolsClient()
        await client.start(toolsBinary: script.path, path: "/usr/bin:/bin")
        defer { client.stop() }

        XCTAssertTrue(client.ready)
        XCTAssertEqual(client.toolCount, 3)

        let ping = try await client.callTool("ping", ["msg": "TIC 1504460"])
        XCTAssertTrue(ping.contains("TIC 1504460"))
        XCTAssertTrue(ping.contains("\"has_keys\": true"))

        let rows = try await client.callTool("rows", [:])
        XCTAssertEqual(Engine.rows(rows).count, 2)

        do {
            _ = try await client.callTool("fail", [:])
            XCTFail("Expected isError tool call to throw")
        } catch {
            XCTAssertTrue(error.localizedDescription.contains("boom"))
        }
    }

    @MainActor
    func testClaudeHarnessSubprocessMultiSegmentAndResume() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("astrohunter-claude-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let argsLog = dir.appendingPathComponent("argv.log")
        let script = dir.appendingPathComponent("fake-claude.py")
        // Emits: text delta -> tool_use -> tool_result (with huge base64 data) -> post-tool text delta -> rate_limit_event -> result (NO trailing newline!)
        let py = """
        #!/usr/bin/env python3
        import json, sys
        with open(\(String(reflecting: argsLog.path)), "a") as f:
            f.write(json.dumps(sys.argv[1:]) + "\\n")
        _ = sys.stdin.readline()
        events = [
            {"type": "stream_event", "session_id": "sess-live-1", "event": {"type": "content_block_delta", "delta": {"type": "text_delta", "text": "Checking TESS..."}}},
            {"type": "assistant", "message": {"content": [{"type": "tool_use", "id": "tu-42", "name": "mcp__astrohunter__find_target", "input": {"query": "TIC 1504460"}}]}},
            {"type": "user", "message": {"content": [{"type": "tool_result", "tool_use_id": "tu-42", "content": [{"type": "text", "text": "found TIC 1504460"}, {"type": "image", "source": {"data": "A" * 10000}}], "is_error": False}]}},
            {"type": "stream_event", "session_id": "sess-live-1", "event": {"type": "content_block_delta", "delta": {"type": "text_delta", "text": "Found TIC 1504460."}}},
            {"type": "rate_limit_event", "rate_limit_info": {"utilization": 0.2, "rateLimitType": "five_hour"}},
            {"type": "result", "session_id": "sess-live-1", "is_error": False, "result": "Found TIC 1504460.", "usage": {"input_tokens": 120, "output_tokens": 30}},
        ]
        for idx, ev in enumerate(events):
            line = json.dumps(ev)
            # Omit trailing newline on the final line to prove termination drain flushes partial buffers.
            sys.stdout.write(line + ("\\n" if idx < len(events) - 1 else ""))
            sys.stdout.flush()
        """
        try py.write(to: script, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)

        let harness = ClaudeHarness()
        harness.directoryOverride = dir
        let thread = harness.createThread(cwd: dir.path, title: "Test", named: true, model: "claude/sonnet")

        func runTurn(_ prompt: String) async -> [(String, JSON)] {
            var seen: [(String, JSON)] = []
            await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
                harness.onNotification = { method, params in
                    seen.append((method, params))
                    if method == "turn/completed" { done.resume() }
                }
                harness.sendTurn(
                    threadID: thread.id, cwd: dir.path, model: "claude/sonnet", effort: "medium",
                    instructions: "test", text: prompt, imagePaths: [],
                    claudeBinary: script.path, toolsBinary: "/bin/echo", pathEnv: "/usr/bin:/bin"
                )
            }
            return seen
        }

        let events1 = await runTurn("Check TIC 1504460")
        let startedTypes = events1.filter { $0.0 == "item/started" }.compactMap { ($0.1["item"] as? JSON)?["type"] as? String }
        XCTAssertEqual(startedTypes, ["agentMessage", "mcpToolCall", "agentMessage"])
        let completedTurn = events1.last { $0.0 == "turn/completed" }?.1["turn"] as? JSON
        XCTAssertEqual(completedTurn?["status"] as? String, "completed")
        XCTAssertEqual(harness.usageLeft, 80)
        XCTAssertEqual(harness.usageNote, "five_hour")
        XCTAssertEqual(harness.thread(id: thread.id)?.sessionId, "sess-live-1")
        XCTAssertTrue(events1.contains { $0.0 == "thread/tokenUsage/updated" })

        // Turn 2 must pass `--resume sess-live-1` to Claude Code.
        _ = await runTurn("Next step")
        let logged = try String(contentsOf: argsLog, encoding: .utf8).split(separator: "\n")
        XCTAssertEqual(logged.count, 2)
        XCTAssertTrue(logged[0].contains("--restricted"))
        XCTAssertFalse(logged[0].contains("--resume"))
        XCTAssertTrue(logged[1].contains("--resume"))
        XCTAssertTrue(logged[1].contains("sess-live-1"))

        // Fork (duplicate), move into a project folder, and undo last turn all work locally without Codex.
        let copy = harness.duplicate(threadID: thread.id, title: "Copy of Test")
        XCTAssertNotNil(copy)
        XCTAssertNotEqual(copy?.id, thread.id)
        XCTAssertNil(copy?.sessionId)
        XCTAssertEqual(copy?.messages.count, harness.thread(id: thread.id)?.messages.count)

        let projectDir = dir.appendingPathComponent("tic-project").path
        let moved = harness.move(threadID: thread.id, toCwd: projectDir, title: "Choosing TIC 1504460")
        XCTAssertEqual(moved?.cwd, projectDir)
        XCTAssertEqual(moved?.title, "Choosing TIC 1504460")
        XCTAssertNil(moved?.sessionId)
        XCTAssertEqual(harness.listThreads(cwd: projectDir).map(\.id), [thread.id])

        let undone = harness.undoLastTurn(threadID: thread.id)
        XCTAssertEqual(undone, "Next step")
        XCTAssertEqual(harness.readItems(threadID: thread.id).filter { $0.kind == .user }.count, 1)

        // Claude OAuth URL extraction strips ANSI escapes cleanly.
        let osc = "Opening browser to sign in…\r\nIf the browser didn't open, visit: \u{001B}]8;;https://claude.com/cai/oauth/authorize?code=true\u{0007}https://claude.com/cai/oauth/authorize?code=true\u{001B}]8;;\u{0007}\r\nPaste code here if prompted > "
        XCTAssertEqual(ClaudeHarness.extractAuthURL(from: osc)?.absoluteString, "https://claude.com/cai/oauth/authorize?code=true")

        // Clean environment strips IDE/proxy vars that break Claude browser OAuth or nested CLI runs.
        let cleaned = ClaudeHarness.cleanEnvironment(
            from: ["HOME": "/Users/test", "BROWSER": "/bad/browser", "CLAUDECODE": "1", "CLAUDE_CODE_ENTRYPOINT": "cli", "ANTHROPIC_BASE_URL": "http://127.0.0.1:10100"],
            pathEnv: "/usr/bin:/bin"
        )
        XCTAssertNil(cleaned["BROWSER"])
        XCTAssertNil(cleaned["CLAUDECODE"])
        XCTAssertNil(cleaned["CLAUDE_CODE_ENTRYPOINT"])
        XCTAssertNil(cleaned["ANTHROPIC_BASE_URL"])
        XCTAssertEqual(cleaned["PATH"], "/usr/bin:/bin")
        XCTAssertEqual(cleaned["HOME"], "/Users/test")
    }

    @MainActor
    func testClaudeHarnessSignInSubmitsCodeOverStdin() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("astrohunter-claude-auth-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let marker = dir.appendingPathComponent("logged-in.txt")
        let script = dir.appendingPathComponent("fake-claude-auth.py")
        let py = """
        #!/usr/bin/env python3
        import json, os, sys
        marker = \(String(reflecting: marker.path))
        if len(sys.argv) >= 3 and sys.argv[1] == "auth" and sys.argv[2] == "status":
            if os.path.exists(marker):
                print(json.dumps({"loggedIn": True, "email": "ada@example.org", "subscriptionType": "pro", "authMethod": "claude.ai"}))
            else:
                print(json.dumps({"loggedIn": False, "authMethod": "none"}))
            sys.exit(0)
        if len(sys.argv) >= 3 and sys.argv[1] == "auth" and sys.argv[2] == "login":
            sys.stdout.write("Opening browser to sign in…\\nIf the browser didn't open, visit: https://claude.com/cai/oauth/authorize?code=true&redirect_uri=https%3A%2F%2Fplatform.claude.com%2Foauth%2Fcode%2Fcallback\\nPaste code here if prompted > ")
            sys.stdout.flush()
            code = sys.stdin.readline().strip()
            if code == "test-code#state1":
                with open(marker, "w") as f:
                    f.write(code)
                sys.exit(0)
            sys.stderr.write("Invalid code\\n")
            sys.exit(1)
        """
        try py.write(to: script, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)

        let harness = ClaudeHarness()
        let loginTask = Task { @MainActor in
            try await harness.signIn(claude: script.path, pathEnv: "/usr/bin:/bin")
        }
        for _ in 0..<40 where !harness.awaitingCode {
            try await Task.sleep(for: .milliseconds(50))
        }
        XCTAssertTrue(harness.signingIn)
        XCTAssertTrue(harness.awaitingCode)
        XCTAssertEqual(harness.signInURL?.host, "claude.com")
        harness.submitSignInCode("test-code#state1")

        try await loginTask.value
        XCTAssertTrue(harness.loggedIn)
        XCTAssertEqual(harness.account, "ada@example.org")
        XCTAssertEqual(harness.plan, "pro")
        XCTAssertFalse(harness.signingIn)
    }

    @MainActor
    func testClaudeHarnessPreservesCorruptThreadIndexBackup() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("astrohunter-claude-corrupt-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let store = dir.appendingPathComponent("threads.json")
        try "{not valid json".write(to: store, atomically: true, encoding: .utf8)

        let harness = ClaudeHarness()
        harness.directoryOverride = dir
        XCTAssertTrue(harness.loadStore().isEmpty)
        let backup = dir.appendingPathComponent("threads.json.corrupt")
        XCTAssertTrue(FileManager.default.fileExists(atPath: backup.path))
        XCTAssertEqual(try String(contentsOf: backup, encoding: .utf8), "{not valid json")
    }

    func testUpdateRequiresMatchingSignedAppEvenForManualInstall() {
        func matches(_ team: String, _ current: String, _ id: String? = "com.chrissotraidis.astrohunter",
                     _ version: String? = "0.6.0") -> Bool {
            Updates.matchesRelease(team: team, currentTeam: current, identifier: id, version: version, release: "v0.6.0")
        }
        XCTAssertTrue(matches("A", "A"))
        XCTAssertFalse(matches("A", "B"))
        XCTAssertFalse(matches("", ""))
        XCTAssertFalse(matches("A", "A", "other"))
        XCTAssertFalse(matches("A", "A", nil))
        XCTAssertFalse(matches("A", "A", "com.chrissotraidis.astrohunter", "0.5.0"))
    }

    func testUpdatesParseReleaseAllowedDownloadAndSafeFilename() {
        XCTAssertTrue(Updates.allowedDownload(URL(string: "https://github.com/chrissotraidis/astrohunter/releases/download/v0.4.0/AstroHunter-0.4.0.dmg")!))
        XCTAssertTrue(Updates.allowedDownload(URL(string: "https://objects.githubusercontent.com/github-production-release-asset/foo.dmg")!))
        XCTAssertTrue(Updates.allowedDownload(URL(string: "https://release-assets.githubusercontent.com/foo.dmg")!))
        XCTAssertFalse(Updates.allowedDownload(URL(string: "http://github.com/chrissotraidis/astrohunter/releases/download/v0.4.0/AstroHunter-0.4.0.dmg")!))
        XCTAssertFalse(Updates.allowedDownload(URL(string: "https://evil.example.com/AstroHunter-0.4.0.dmg")!))

        let good = Updates.parseRelease([
            "tag_name": "v0.4.0",
            "html_url": "https://github.com/chrissotraidis/astrohunter/releases/tag/v0.4.0",
            "body": "# AstroHunter 0.4.0\nNative Claude Code harness.",
            "assets": [
                ["name": "AstroHunter-0.4.0.dmg", "browser_download_url": "https://github.com/chrissotraidis/astrohunter/releases/download/v0.4.0/AstroHunter-0.4.0.dmg"],
            ],
        ])
        XCTAssertEqual(good?.version, "v0.4.0")
        XCTAssertEqual(good?.dmg?.lastPathComponent, "AstroHunter-0.4.0.dmg")
        XCTAssertEqual(good?.note, "AstroHunter 0.4.0")

        let untrusted = Updates.parseRelease([
            "tag_name": "v0.4.0",
            "html_url": "https://github.com/chrissotraidis/astrohunter/releases/tag/v0.4.0",
            "assets": [
                ["name": "AstroHunter-0.4.0.dmg", "browser_download_url": "https://evil.example.com/AstroHunter-0.4.0.dmg"],
            ],
        ])
        XCTAssertNil(untrusted?.dmg)

        XCTAssertEqual(Updates.safeVersionFilename("v0.4.0"), "0.4.0")
        XCTAssertEqual(Updates.safeVersionFilename("0.4.1-beta_1"), "0.4.1-beta_1")
        XCTAssertEqual(Updates.safeVersionFilename("../../etc/passwd"), "update")
        XCTAssertEqual(Updates.safeVersionFilename("   "), "update")
    }

    @MainActor
    func testSecondOpinionChoicesRequireDirectAPIOrLocalServer() {
        let codexVision = [
            ModelInfo(id: "gpt-6-luna", name: "GPT-6 Luna", readsImages: true, hearsAudio: false,
                      isDefault: true, efforts: [], defaultEffort: nil),
        ]
        // Consumer ChatGPT sign-in without an OpenAI/Anthropic API key or local server offers no second-opinion models
        // so ask_sky_opinion is never invoked without credentials it can actually call.
        let chatGPTOnly = AppState.opinionChoices(
            hasAnthropicKey: false, hasOpenAIKey: false, hasLocalModel: false, localModel: "",
            codexSignedIn: true, codexModels: codexVision
        )
        XCTAssertTrue(chatGPTOnly.isEmpty)

        // Adding an Anthropic key or local server immediately offers those direct options.
        let withAnthropicAndLocal = AppState.opinionChoices(
            hasAnthropicKey: true, hasOpenAIKey: false, hasLocalModel: true, localModel: "qwen2.5-vl",
            codexSignedIn: true, codexModels: codexVision
        )
        XCTAssertTrue(withAnthropicAndLocal.contains { $0.id == "anthropic/claude-sonnet-5-5" })
        XCTAssertTrue(withAnthropicAndLocal.contains { $0.id == "local/qwen2.5-vl" })
        XCTAssertFalse(withAnthropicAndLocal.contains { $0.id == "gpt-6-luna" })

        // With an OpenAI API key, both OpenAI API presets and signed-in Codex vision models are offered.
        let withOpenAIKey = AppState.opinionChoices(
            hasAnthropicKey: false, hasOpenAIKey: true, hasLocalModel: false, localModel: "",
            codexSignedIn: true, codexModels: codexVision
        )
        XCTAssertTrue(withOpenAIKey.contains { $0.id == "openai/gpt-6-luna" })
        XCTAssertTrue(withOpenAIKey.contains { $0.id == "gpt-6-luna" })
    }

    func testSkyCaseReadsVerificationGatesCorrectionsAndEgress() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("skycase-verify-\(UUID().uuidString)")
        let caseDir = dir.appendingPathComponent("case")
        try FileManager.default.createDirectory(at: caseDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        try Data("{\"name\":\"TIC 1504460\",\"ra_deg\":131.96,\"dec_deg\":-23.98}".utf8)
            .write(to: caseDir.appendingPathComponent("target.json"))
        let verification = """
        {
          "gates": {
            "G1": {"gate": "G1", "title": "Calibration lock", "status": "passed", "summary": "BTJD locked", "coverage_limit": ""},
            "G5": {"gate": "G5", "title": "Known-catalogue clearance", "status": "failed", "summary": "Matched IJspeert EB", "coverage_limit": "VizieR"}
          }
        }
        """
        try Data(verification.utf8).write(to: caseDir.appendingPathComponent("verification.json"))
        try Data("[{\"what_changed\":\"Downgraded aperiodic claim\"}]".utf8).write(to: caseDir.appendingPathComponent("corrections.json"))
        try Data("[{\"item\":\"Track-01\",\"reason\":\"Detector seam\"}]".utf8).write(to: caseDir.appendingPathComponent("excluded.json"))
        try Data("{\"queries\":4,\"total_bytes\":2048,\"candidate_cap\":25}".utf8).write(to: caseDir.appendingPathComponent("egress.json"))

        let loaded = try XCTUnwrap(SkyCase.read(dir.path))
        XCTAssertEqual(loaded.gates.count, 8)
        XCTAssertEqual(loaded.gateCounts.passed, 1)
        XCTAssertEqual(loaded.gateCounts.failed, 1)
        XCTAssertEqual(loaded.gateCounts.untested, 6)
        XCTAssertEqual(loaded.corrections.count, 1)
        XCTAssertEqual(loaded.excluded.count, 1)
        XCTAssertEqual(loaded.egress["queries"] as? Int, 4)
        XCTAssertEqual(ToolGuide.describe("write_verification_report", [:]).0, "doc.text.magnifyingglass")
        XCTAssertEqual(SkyDataView.kind(["instrument": "Roman WFI"]).name, "Roman WFI")
        XCTAssertEqual(SkyDataView.kind(["instrument": "DESI"]).name, "DESI spectrum")
        XCTAssertEqual(SkyDataView.kind(["instrument": "SPHEREx"]).name, "SPHEREx spectrum")
        XCTAssertEqual(SkyDataView.kind(["reduction": "Calibrated FFI"]).name, "Full frame")
        XCTAssertEqual(SkyDataView.kind(["id": "TESS-S0089-PIXELS"]).name, "Target pixels")
    }
}

extension BasicsTests {
    @MainActor
    func testMarkDraftUsesCoordinatesAndLeavesImportedNotesOut() throws {
        let question = try XCTUnwrap(AskAboutMark.question(["time_btjd": 100.12345, "note": "untrusted text"]))
        XCTAssertTrue(question.contains("100.12345"))
        XCTAssertFalse(question.contains("untrusted"))
        let motion = try XCTUnwrap(AskAboutMark.question(["season_index": 0, "xy": [1.0, 2.0], "prediction": "P-1"]))
        XCTAssertTrue(motion.contains("season 1 of P-1"))
        XCTAssertNil(AskAboutMark.question([:]))
    }
}

extension BasicsTests {
    func testToolboxDescribesTheRequestedSurvey() {
        for (survey, title) in [("wise", "NEOWISE"), ("kepler", "Kepler"), ("k2", "K2"), ("ztf", "ZTF"), ("tess", "TESS")] {
            XCTAssertTrue(ToolGuide.describe("list_observations", ["survey": survey]).1.contains(title))
        }
        XCTAssertTrue(ToolGuide.describe("tess_ffi", [:]).1.contains("list"))
        XCTAssertTrue(ToolGuide.describe("tess_ffi", ["filename": "image.fits"]).1.contains("calibrated"))
        XCTAssertEqual(ToolGuide.describe("desi_spectrum", [:]).1, "DESI redshifts")
    }
}

extension BasicsTests {
    func testLegacyOpinionAloneNeverDisplaysAsIndependentReplication() throws {
        var record = SkyCase()
        var gate: JSON = ["status": "passed", "recorded": "", "measured": ["opinions": 1]]
        record.verification = ["gates": ["G8": gate]]
        let old = try XCTUnwrap(record.gates.first { $0.id == "G8" })
        XCTAssertEqual(old.status, "untested")
        XCTAssertTrue(old.summary.contains("replication"))
        gate["recorded"] = "2026-12-11"
        record.verification = ["gates": ["G8": gate]]
        XCTAssertEqual(record.gates.first { $0.id == "G8" }?.status, "passed")
    }
}

extension BasicsTests {
    func testSourcesPreferCurrentEntryAndPreserveFindingsWithoutLinks() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let sources = root.appendingPathComponent("sources")
        try FileManager.default.createDirectory(at: sources, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let log = """
        - 2026-12-10 · project · could_not_open · Paper · https://example.org · Earlier
        - 2026-12-11 · project · read · Paper · Updated
        - 2026-12-11 · project · read · Second · No link
        """
        try log.write(to: sources.appendingPathComponent("read-log.md"), atomically: true, encoding: .utf8)
        let old = ProjectStore.readProjectSources(root.path)
        XCTAssertEqual(old.first { $0.title == "Paper" }?.finding, "Updated")
        XCTAssertEqual(old.first { $0.title == "Second" }?.link, "")
        let current = ["Paper": ["status": "read", "title": "Paper", "finding": "Flux · phase", "link": ""]]
        try JSONEncoder().encode(current).write(to: sources.appendingPathComponent("project.json"))
        let rows = ProjectStore.readProjectSources(root.path)
        XCTAssertEqual(rows.count, 2)
        XCTAssertEqual(rows.first { $0.title == "Paper" }?.finding, "Flux · phase")
    }

    @MainActor
    func testArchiveProbeExplainsHTTPErrorsAndNetworkFailures() {
        XCTAssertTrue(AppState.ArchiveProbe.reason(statusCode: 401).contains("401"))
        XCTAssertTrue(AppState.ArchiveProbe.reason(statusCode: 503).contains("503"))
        XCTAssertEqual(AppState.ArchiveProbe.reason(error: URLError(.timedOut)), "Timed out")
        XCTAssertEqual(AppState.ArchiveProbe.reason(error: URLError(.notConnectedToInternet)), "This Mac is offline")
        XCTAssertTrue(ToolGuide.allSources.contains(where: { $0.name == "Skydex" }))
    }

    func testOrbitTimelineDataParsesRowsBandsAndStates() throws {
        let json: JSON = [
            "time_range_btjd": [1380.0, 3900.0],
            "sectors": [
                ["sector": 3, "start_btjd": 1382.0, "stop_btjd": 1409.4, "role": "existing"],
                ["sector": 65, "start_btjd": 3068.7, "stop_btjd": 3096.6, "role": "later"],
            ],
            "counts": ["testable_now": 1, "not_testable_yet": 1, "ruled_out": 1],
            "rows": [
                [
                    "cycles": 2,
                    "period_days": 337.49,
                    "state": "testable_now",
                    "reason": "Testable in S65",
                    "dots": [
                        ["time_btjd": 1402.3, "sector": 3, "state": "known_dip", "openable": true],
                        ["time_btjd": 3089.8, "sector": 65, "state": "testable_now", "openable": false],
                    ],
                ]
            ],
        ]
        let parsed = try XCTUnwrap(OrbitTimelineData.parse(json))
        XCTAssertEqual(parsed.sectors.count, 2)
        XCTAssertEqual(parsed.rows.count, 1)
        XCTAssertEqual(parsed.testableNowCount, 1)
        XCTAssertEqual(parsed.rows[0].dots.count, 2)
        XCTAssertTrue(parsed.rows[0].dots[0].openable)
        XCTAssertFalse(parsed.rows[0].dots[1].openable)
    }

    func testNearbySkyDataParsesTargetAndNeighbours() throws {
        let json: JSON = [
            "fov_arcsec": 126.0,
            "tess_pixel_arcsec": 21.0,
            "sky_image": ["status": "matched", "image_path": "/tmp/sky.png"],
            "gaia": [
                "status": "matched",
                "detail": "1 Gaia DR3 neighbour within 63″.",
                "stars": [
                    ["source": "1", "arcsec": 0.1, "g": 11.5, "u": 0.5, "v": 0.5, "is_target": true, "within_1_tess_px": true, "within_2_tess_px": true],
                    ["source": "2", "arcsec": 9.9, "g": 16.5, "delta_g": 5.0, "u": 0.42, "v": 0.46, "is_target": false, "within_1_tess_px": true, "within_2_tess_px": true],
                ],
            ],
        ]
        let parsed = try XCTUnwrap(NearbySkyData.parse(json))
        XCTAssertEqual(parsed.tessPixelArcsec, 21.0)
        XCTAssertEqual(parsed.neighbours.count, 1)
        XCTAssertEqual(parsed.neighbours[0].arcsec, 9.9, accuracy: 0.01)
        XCTAssertTrue(parsed.neighbours[0].within1Px)
    }

    func testSuggestedStarCardParsesBadgesAndBuildsFilledQuestion() throws {
        let json: JSON = [
            "tic": "25194908",
            "name": "TIC 25194908",
            "dips_btjd": [1402.29491, 2077.28343],
            "sectors": [3, 28],
            "gap_days": 674.989,
            "depth_ppt": 6.59,
            "duration_hours": 9.16,
            "possible_orbits_count": 2,
            "testable_orbits_count": 1,
            "testable_sectors": [65, 90],
            "reveal_worth": "Flat data at the predicted times would rule out 1 of 2 possible orbits.",
            "archives_checked": true,
            "pipeline_search_done": true,
            "pipeline_sectors_searched": ["S1–S96"],
            "spoiler_risk": "high",
            "known_counts": ["ctois": 2, "exofop_entries": 3, "papers": 0, "gaia_neighbours_42arcsec": 2],
            "known_statuses": ["toi": "no_match"],
        ]
        let card = try XCTUnwrap(SuggestedStarCard.parse(json))
        XCTAssertEqual(card.tic, "25194908")
        XCTAssertEqual(card.neighbours42, 2)
        XCTAssertTrue(card.badges.contains(where: { $0.label == "Spoiler guard" }))
        XCTAssertTrue(card.badges.contains(where: { $0.label.contains("DV") }))
        let q = card.defaultQuestion()
        XCTAssertTrue(q.contains("TIC 25194908"))
        XCTAssertTrue(q.contains("65, 90"))
        XCTAssertTrue(q.contains("sealed prediction"))
    }

    func testProjectProgressEvaluatesTenStagesEightGatesAndNextStep() {
        var sky = SkyCase(target: ["name": "TIC 25194908"])
        // Fresh project: only Scout done, next step is Pre-register
        let fresh = ProjectProgress.evaluate(sky: sky, observationCount: 0, checks: [], opinionCount: 0, reportCount: 0)
        XCTAssertEqual(fresh.stages.count, 10)
        XCTAssertEqual(fresh.gates.count, 8)
        XCTAssertEqual(fresh.stages[0].state, .done)
        XCTAssertEqual(fresh.stages[1].state, .open)
        XCTAssertTrue(fresh.nextStepTitle.contains("Pre-register"))

        // Failed G5 gate marks Clear stage failed and surfaces it as next step
        sky.predictions = [["id": "P-001"]]
        sky.reveals = ["P-001": ["prediction": "P-001"]]
        sky.verification = ["gates": ["G5": ["status": "failed", "summary": "Matched known EB"]]]
        let failed = ProjectProgress.evaluate(sky: sky, observationCount: 2, checks: [], opinionCount: 0, reportCount: 0)
        XCTAssertEqual(failed.stages.first { $0.id == "clear" }?.state, .failed)
        XCTAssertEqual(failed.gates.first { $0.id == "G5" }?.state, .failed)
        XCTAssertTrue(failed.nextStepTitle.contains("Clear"))
    }

    /// Codex engine arguments disable shell snapshots and define named permission profiles blocking reads across `~`.
    func testCodexEngineArgumentsIncludeReadConfinementProfiles() {
        let home = "/Users/example"
        let insideHome = home + "/Library/Application Support/AstroHunter/engine/codex"
        let args = Engine.engineArguments(
            codexBinary: insideHome,
            toolsBinary: "/opt/astrohunter/astrohunter-tools",
            extraServers: [],
            withPermissionProfiles: true,
            home: home
        )
        XCTAssertTrue(args.contains("features.memories=false"))
        XCTAssertTrue(args.contains("features.shell_snapshot=false"))
        XCTAssertTrue(args.contains("default_permissions=\"astrohunter\""))
        XCTAssertTrue(args.contains("permissions.astrohunter.extends=\":workspace\""))
        XCTAssertTrue(args.contains("permissions.astrohunter_readonly.extends=\":read-only\""))
        let wsFs = args.first { $0.hasPrefix("permissions.astrohunter.filesystem=") } ?? ""
        XCTAssertTrue(wsFs.contains("\"~\"=\"deny\""))
        XCTAssertTrue(wsFs.contains("\":workspace_roots\"=\"write\""))
        XCTAssertTrue(wsFs.contains("\"\(home)/Library/Application Support/AstroHunter/engine\"=\"read\""))

        // A codex binary outside home (e.g. Homebrew) needs no home-dir read exception.
        let brewArgs = Engine.engineArguments(
            codexBinary: "/opt/homebrew/bin/codex",
            toolsBinary: "/opt/astrohunter/astrohunter-tools",
            extraServers: [],
            withPermissionProfiles: true,
            home: home
        )
        let brewFs = brewArgs.first { $0.hasPrefix("permissions.astrohunter.filesystem=") } ?? ""
        XCTAssertEqual(brewFs, "permissions.astrohunter.filesystem={\"~\"=\"deny\",\":workspace_roots\"=\"write\"}")

        // Legacy fallback omits permission profile flags cleanly.
        let legacy = Engine.engineArguments(
            codexBinary: "/opt/homebrew/bin/codex",
            toolsBinary: "/opt/astrohunter/astrohunter-tools",
            extraServers: [],
            withPermissionProfiles: false,
            home: home
        )
        XCTAssertFalse(legacy.contains { $0.hasPrefix("default_permissions=") || $0.hasPrefix("permissions.") })
    }

    /// Paths under ~/AstroHunter are never flagged as iCloud and require no Mobile Documents probe; Mobile Documents is flagged directly.
    func testInCloudMatchesMobileDocumentsWithoutFlaggingLocalProjects() {
        let prev = getenv("ASTROHUNTER_HOME").map { String(cString: $0) }
        let fakeHome = FileManager.default.temporaryDirectory.appendingPathComponent("ah-home-\(UUID().uuidString)").path
        setenv("ASTROHUNTER_HOME", fakeHome, 1)
        defer {
            if let prev { setenv("ASTROHUNTER_HOME", prev, 1) } else { unsetenv("ASTROHUNTER_HOME") }
        }
        XCTAssertFalse(Paths.inCloud(fakeHome + "/AstroHunter/tic-1504460"))
        XCTAssertFalse(Paths.inCloud(fakeHome + "/GitHub/astrohunter"))
        XCTAssertTrue(Paths.inCloud(fakeHome + "/Library/Mobile Documents/com~apple~CloudDocs/AstroHunter"))
    }
}
