import Foundation
import XCTest
@testable import AstroHunter

final class HarnessSoakTests: XCTestCase {

    private func makeExecutable(_ script: String, in dir: URL, name: String) throws -> URL {
        let url = dir.appendingPathComponent(name)
        try script.write(to: url, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
        return url
    }

    /// 500 streamed text deltas (every line carrying `session_id` + split chunks + duplicate tool_use ID)
    /// must not trigger 500 synchronous disk rewrites of `threads.json`, and every delta must arrive intact.
    @MainActor
    func testClaudeHarness500DeltaStreamAvoidsPerTokenDiskRewriteStorm() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("ah-claude-soak-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let fakeClaude = try makeExecutable("""
        #!/usr/bin/env python3
        import json, sys, time
        _ = sys.stdin.readline()
        sid = "sess-soak-500"
        # Emit duplicate tool_use IDs to verify deduplication + 500 streamed deltas with session_id on every line.
        print(json.dumps({"type":"assistant","session_id":sid,"message":{"content":[
            {"type":"tool_use","id":"tu-dup","name":"Read","input":{"file_path":"NOTES.md"}},
            {"type":"tool_use","id":"tu-dup","name":"Read","input":{"file_path":"NOTES.md"}}
        ]}}), flush=True)
        print(json.dumps({"type":"user","session_id":sid,"message":{"content":[
            {"type":"tool_result","tool_use_id":"tu-dup","content":"line 1\\nline 2","is_error":False}
        ]}}), flush=True)
        for i in range(500):
            line = json.dumps({"type":"stream_event","session_id":sid,"event":{
                "type":"content_block_delta","delta":{"type":"text_delta","text":f"tok{i} "}
            }}) + "\\n"
            # Split some lines across writes to exercise partial-line buffering.
            if i % 50 == 0:
                mid = len(line) // 2
                sys.stdout.write(line[:mid]); sys.stdout.flush()
                time.sleep(0.002)
                sys.stdout.write(line[mid:]); sys.stdout.flush()
            else:
                sys.stdout.write(line)
                if i % 25 == 0:
                    sys.stdout.flush()
        sys.stdout.flush()
        print(json.dumps({"type":"result","session_id":sid,"is_error":False,"result":"done",
                          "usage":{"input_tokens":1200,"output_tokens":500},
                          "modelUsage":{"small":{"contextWindow":100000},"main":{"contextWindow":200000}}}), flush=True)
        """, in: dir, name: "fake-claude-500")

        let harness = ClaudeHarness()
        harness.directoryOverride = dir
        let thread = harness.createThread(cwd: dir.path, title: "Soak 500", named: true, model: "claude/sonnet")
        let writesBeforeTurn = harness.storeWriteCount

        var startedTools = 0
        var completedToolOutput = ""
        var deltaCount = 0
        var contextWindow = 0
        var finishedStatus = ""
        let done = expectation(description: "500-delta turn completed")

        harness.onNotification = { method, params in
            if method == "item/started", let item = params["item"] as? JSON, item["type"] as? String == "commandExecution" {
                startedTools += 1
            }
            if method == "item/completed", let item = params["item"] as? JSON, item["type"] as? String == "commandExecution" {
                completedToolOutput = item["aggregatedOutput"] as? String ?? ""
            }
            if method == "item/agentMessage/delta" {
                deltaCount += 1
            }
            if method == "thread/tokenUsage/updated",
               let win = (params["tokenUsage"] as? JSON)?["modelContextWindow"] as? Int {
                contextWindow = win
            }
            if method == "turn/completed" {
                finishedStatus = (params["turn"] as? JSON)?["status"] as? String ?? ""
                done.fulfill()
            }
        }

        harness.sendTurn(
            threadID: thread.id,
            cwd: dir.path,
            model: "claude/sonnet",
            effort: "low",
            instructions: "",
            text: "Stream 500 tokens",
            imagePaths: [],
            claudeBinary: fakeClaude.path,
            toolsBinary: "/usr/bin/true",
            pathEnv: "/usr/bin:/bin"
        )

        await fulfillment(of: [done], timeout: 15)
        let writesDuringTurn = harness.storeWriteCount - writesBeforeTurn
        XCTAssertEqual(finishedStatus, "completed")
        XCTAssertEqual(deltaCount, 500)
        XCTAssertEqual(startedTools, 1, "Duplicate tool_use IDs must be deduplicated")
        XCTAssertEqual(completedToolOutput, "line 1\nline 2", "Non-MCP tool result output must be preserved")
        XCTAssertEqual(contextWindow, 200_000, "Max contextWindow across modelUsage entries must be chosen")
        XCTAssertLessThanOrEqual(writesDuringTurn, 4, "threads.json must NOT be rewritten on every token (got \(writesDuringTurn) writes)")
        let stored = harness.thread(id: thread.id)
        XCTAssertEqual(stored?.sessionId, "sess-soak-500")
        XCTAssertTrue(stored?.messages.last?.text.contains("tok499") == true)
    }

    /// Rapidly superseding a running Claude turn on the same thread must ignore the superseded process's exit
    /// and never corrupt or prematurely end the newly started turn.
    @MainActor
    func testClaudeHarnessRapidSupersedePreventsStaleTerminationCorruption() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("ah-claude-supersede-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let fakeClaude = try makeExecutable("""
        #!/usr/bin/env python3
        import json, signal, sys, time
        raw = sys.stdin.readline()
        msg = json.loads(raw)
        prompt = msg["message"]["content"][-1]["text"]
        if "SLOW" in prompt:
            def on_term(signum, frame):
                # Emit stale noise as it dies after being superseded.
                time.sleep(0.08)
                print(json.dumps({"type":"result","is_error":True,"result":"stale slow failure"}), flush=True)
                sys.exit(1)
            signal.signal(signal.SIGTERM, on_term)
            time.sleep(5)
        else:
            time.sleep(0.25)
            print(json.dumps({"type":"stream_event","session_id":"sess-fast","event":{"type":"content_block_delta","delta":{"type":"text_delta","text":"fresh reply"}}}), flush=True)
            print(json.dumps({"type":"result","session_id":"sess-fast","is_error":False,"result":"fresh reply"}), flush=True)
        """, in: dir, name: "fake-claude-supersede")

        let harness = ClaudeHarness()
        harness.directoryOverride = dir
        let thread = harness.createThread(cwd: dir.path, title: "Supersede", named: true, model: "claude/sonnet")

        var completions: [(status: String, error: String?)] = []
        let done = expectation(description: "second turn finishes cleanly")

        harness.onNotification = { method, params in
            if method == "turn/completed" {
                let turn = params["turn"] as? JSON
                let status = turn?["status"] as? String ?? ""
                let err = (turn?["error"] as? JSON)?["message"] as? String
                completions.append((status, err))
                if status == "completed" { done.fulfill() }
            }
        }

        harness.sendTurn(threadID: thread.id, cwd: dir.path, model: "claude/sonnet", effort: nil, instructions: "",
                         text: "SLOW turn 1", imagePaths: [], claudeBinary: fakeClaude.path, toolsBinary: "/usr/bin/true", pathEnv: "/usr/bin:/bin")
        try await Task.sleep(for: .milliseconds(80))
        harness.sendTurn(threadID: thread.id, cwd: dir.path, model: "claude/sonnet", effort: nil, instructions: "",
                         text: "FAST turn 2", imagePaths: [], claudeBinary: fakeClaude.path, toolsBinary: "/usr/bin/true", pathEnv: "/usr/bin:/bin")

        await fulfillment(of: [done], timeout: 10)
        XCTAssertEqual(completions.count, 1, "Superseded turn 1 must not emit a stale turn/completed over turn 2")
        XCTAssertEqual(completions.first?.status, "completed")
        XCTAssertNil(completions.first?.error)
    }

    /// If Claude spawns a grandchild (e.g. an MCP server) that inherits stdout/stderr and outlives Claude,
    /// `turn/completed` must still fire promptly instead of hanging forever in `readDataToEndOfFile()`.
    @MainActor
    func testClaudeHarnessGrandchildHoldingPipeDoesNotHangTurnCompletion() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("ah-claude-grandchild-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let pidFile = dir.appendingPathComponent("grandchild.pid")
        let fakeClaude = try makeExecutable("""
        #!/usr/bin/env python3
        import json, subprocess, sys
        _ = sys.stdin.readline()
        # Spawn a grandchild inheriting stdout & stderr that sleeps for 20s
        child = subprocess.Popen([sys.executable, "-c", "import time; time.sleep(20)"])
        with open(\(String(reflecting: pidFile.path)), "w") as f:
            f.write(str(child.pid))
        print(json.dumps({"type":"stream_event","session_id":"sess-gc","event":{"type":"content_block_delta","delta":{"type":"text_delta","text":"ok with grandchild"}}}), flush=True)
        print(json.dumps({"type":"result","session_id":"sess-gc","is_error":False,"result":"ok with grandchild"}), flush=True)
        """, in: dir, name: "fake-claude-gc")

        defer {
            if let raw = try? String(contentsOf: pidFile, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines),
               let pid = Int32(raw), pid > 0 {
                kill(pid, SIGKILL)
            }
        }

        let harness = ClaudeHarness()
        harness.directoryOverride = dir
        let thread = harness.createThread(cwd: dir.path, title: "Grandchild", named: true, model: "claude/sonnet")

        let done = expectation(description: "turn finishes despite lingering grandchild")
        var status = ""
        harness.onNotification = { method, params in
            if method == "turn/completed" {
                status = (params["turn"] as? JSON)?["status"] as? String ?? ""
                done.fulfill()
            }
        }

        let t0 = Date()
        harness.sendTurn(threadID: thread.id, cwd: dir.path, model: "claude/sonnet", effort: nil, instructions: "",
                         text: "hello", imagePaths: [], claudeBinary: fakeClaude.path, toolsBinary: "/usr/bin/true", pathEnv: "/usr/bin:/bin")

        await fulfillment(of: [done], timeout: 5)
        XCTAssertEqual(status, "completed")
        XCTAssertLessThan(Date().timeIntervalSince(t0), 4.0, "Grandchild inheriting pipes must not block turn completion")
    }

    /// `stopAll()` must cleanly terminate all running Claude subprocesses (no orphaned child processes on quit).
    @MainActor
    func testClaudeHarnessStopAllTerminatesActiveProcessesCleanly() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("ah-claude-stopall-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let fakeClaude = try makeExecutable("""
        #!/usr/bin/env python3
        import os, sys, time
        _ = sys.stdin.readline()
        with open(sys.argv[-1] + ".pid", "w") as f:
            f.write(str(os.getpid()))
        time.sleep(30)
        """, in: dir, name: "fake-claude-sleep")

        let harness = ClaudeHarness()
        harness.directoryOverride = dir
        let t1 = harness.createThread(cwd: dir.path, title: "T1", named: true, model: "claude/sonnet")
        let t2 = harness.createThread(cwd: dir.path, title: "T2", named: true, model: "claude/sonnet")

        harness.sendTurn(threadID: t1.id, cwd: dir.path, model: "claude/sonnet", effort: nil, instructions: dir.appendingPathComponent("p1").path,
                         text: "sleep", imagePaths: [], claudeBinary: fakeClaude.path, toolsBinary: "/usr/bin/true", pathEnv: "/usr/bin:/bin")
        harness.sendTurn(threadID: t2.id, cwd: dir.path, model: "claude/sonnet", effort: nil, instructions: dir.appendingPathComponent("p2").path,
                         text: "sleep", imagePaths: [], claudeBinary: fakeClaude.path, toolsBinary: "/usr/bin/true", pathEnv: "/usr/bin:/bin")

        try await Task.sleep(for: .milliseconds(250))
        harness.stopAll()
        try await Task.sleep(for: .milliseconds(250))

        for name in ["p1.pid", "p2.pid"] {
            let pf = dir.appendingPathComponent(name)
            if let raw = try? String(contentsOf: pf, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines),
               let pid = Int32(raw), pid > 0 {
                XCTAssertNotEqual(kill(pid, 0), 0, "Process \(pid) from \(name) should be terminated by stopAll()")
            }
        }
    }

    /// `ToolsClient` must coalesce concurrent auto-restarts after a crash and time out on a hung startup handshake.
    @MainActor
    func testToolsClientCoalescesConcurrentAutoRestartAndTimesOutHungBinary() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("ah-tools-soak-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        // 1. Hung binary must time out cleanly instead of hanging forever.
        let hung = try makeExecutable("""
        #!/usr/bin/env python3
        import time
        time.sleep(30)
        """, in: dir, name: "hung-mcp")
        let hungClient = ToolsClient()
        let t0 = Date()
        await hungClient.start(toolsBinary: hung.path, path: "/usr/bin:/bin", handshakeTimeout: 0.4)
        XCTAssertFalse(hungClient.ready)
        XCTAssertLessThan(Date().timeIntervalSince(t0), 3.0)
        hungClient.stop()

        // 2. Concurrent callers after a crash must coalesce restart and all succeed.
        let startLog = dir.appendingPathComponent("starts.log")
        let mcp = try makeExecutable("""
        #!/usr/bin/env python3
        import json, os, sys, time
        with open(\(String(reflecting: startLog.path)), "a") as f:
            f.write(f"{os.getpid()}\\n")
        for line in sys.stdin:
            msg = json.loads(line)
            if "id" not in msg:
                continue
            m = msg.get("method")
            if m == "initialize":
                time.sleep(0.08)
                res = {"protocolVersion":"2024-11-05","capabilities":{},"serverInfo":{"name":"test","version":"1"}}
            elif m == "tools/list":
                res = {"tools":[{"name":"echo_num"}]}
            else:
                n = (msg.get("params") or {}).get("arguments", {}).get("n", 0)
                res = {"content":[{"type":"text","text":f"ok-{n}"}]}
            print(json.dumps({"jsonrpc":"2.0","id":msg["id"],"result":res}), flush=True)
        """, in: dir, name: "ok-mcp")

        let client = ToolsClient()
        var readyTransitions: [Bool] = []
        client.onReadyChanged = { readyTransitions.append($0) }
        await client.start(toolsBinary: mcp.path, path: "/usr/bin:/bin")
        defer { client.stop() }
        XCTAssertTrue(client.ready)

        // Simulate crash by stopping, then firing 5 concurrent calls that trigger auto-restart.
        client.stop()
        XCTAssertFalse(client.ready)

        let results = try await withThrowingTaskGroup(of: String.self) { group in
            for i in 1...5 {
                group.addTask { @MainActor in
                    try await client.callTool("echo_num", ["n": i], timeout: 5)
                }
            }
            var out: [String] = []
            for try await r in group { out.append(r) }
            return out.sorted()
        }
        XCTAssertEqual(results, ["ok-1", "ok-2", "ok-3", "ok-4", "ok-5"])
        let startLines = try String(contentsOf: startLog, encoding: .utf8)
            .split(whereSeparator: \.isNewline)
        XCTAssertEqual(startLines.count, 2, "5 concurrent callers after crash must coalesce into 1 restart (total 2 starts, got \(startLines.count))")
        XCTAssertTrue(readyTransitions.contains(false), "onReadyChanged must report crash/stop immediately")
    }

    /// `Engine.stop()` must drain all pending continuations without hanging, and `ChatModel.handleCodexEnded()`
    /// must clear Codex state while leaving live Claude threads untouched.
    @MainActor
    func testEngineStopDrainsContinuationsAndChatModelResetsOnlyCodexState() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("ah-engine-stop-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let fakeCodex = try makeExecutable("""
        #!/usr/bin/env python3
        import json, sys
        for line in sys.stdin:
            msg = json.loads(line)
            if "id" not in msg:
                continue
            m = msg.get("method")
            if m == "initialize":
                res = {"userAgent":"fake"}
            elif m == "account/read":
                res = {"account":{"type":"apiKey"}}
            elif m == "model/list":
                res = {"data":[{"id":"gpt-6.1-terra","displayName":"Terra","hidden":False,"inputModalities":["text","image"],"supportedReasoningEfforts":[]}],"nextCursor":None}
            elif m == "thread/start":
                res = {"thread":{"id":"svc-1"},"model":"gpt-6.1-terra"}
            elif m == "slow/hang":
                # Deliberately never reply so Engine.stop() must drain this waiter.
                continue
            else:
                res = {}
            print(json.dumps({"id":msg["id"],"result":res}), flush=True)
        """, in: dir, name: "fake-codex-hang")

        let engine = Engine()
        var endedCount = 0
        engine.onEnded = { endedCount += 1 }
        await engine.start(codex: fakeCodex.path, toolsBinary: "/usr/bin/true", path: "/usr/bin:/bin", extraServers: [], handshakeTimeout: 5)
        XCTAssertTrue(engine.ready)

        let chat = ChatModel()
        chat.handle("turn/started", ["threadId": "codex-1", "turn": ["id": "turn-c"]])
        chat.handle("turn/started", ["threadId": "claude-1", "turn": ["id": "cturn-1"]])
        chat.handle("thread/goal/updated", ["threadId": "codex-1", "goal": ["status": "active"]])
        chat.handle("thread/goal/updated", ["threadId": "claude-1", "goal": ["status": "active"]])
        chat.active = "codex-1"
        chat.running = true

        // Launch 3 hanging requests concurrently, then call stop().
        let waiters = (1...3).map { i in
            Task { () -> Bool in
                do {
                    _ = try await engine.request("slow/hang", ["n": i])
                    return false
                } catch {
                    return true
                }
            }
        }
        try await Task.sleep(for: .milliseconds(80))
        engine.stop()
        chat.handleCodexEnded()

        for task in waiters {
            let threw = await task.value
            XCTAssertTrue(threw, "Engine.stop() must fail every pending continuation instead of leaking/hanging")
        }
        XCTAssertEqual(endedCount, 1)
        XCTAssertNil(chat.live["codex-1"])
        XCTAssertEqual(chat.live["claude-1"], "cturn-1", "Codex crash must not disturb active Claude turns")
        XCTAssertFalse(chat.goals.contains("codex-1"))
        XCTAssertTrue(chat.goals.contains("claude-1"))
        XCTAssertFalse(chat.running)
    }

    /// `TimedResearch` resets 429 retry count after a turn succeeds and caps post-deadline tick failures.
    @MainActor
    func testTimedResearchResetsRetriesAfterSuccessAndCapsPostDeadlineFailures() async {
        let suite = "astrohunter.timed.soak.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }

        let timed = TimedResearch(defaults: defaults)
        var notices: [String] = []
        timed.announce = { _, msg in notices.append(msg) }

        let now = Date()
        timed.start("t-soak", model: "openai/gpt-6.1-terra", deadline: now.addingTimeInterval(3600), now: now)

        // Trigger 2 rate-limit retries, then a successful turn, then 2 more retries — must NOT hit the 3-retry block!
        for _ in 0..<2 {
            timed.failed("t-soak", error: ["message": "HTTP 429 Too Many Requests", "retryAfterSeconds": 10], now: now)
            // Simulate retry firing and turn succeeding
            timed.noteTurnSucceeded("t-soak")
            // Clear retryAt via tick with active goal
            timed.request = { method, _ in
                if method == "thread/goal/get" { return ["goal": ["status": "active"]] }
                return [:]
            }
            await timed.tick("t-soak", now: now.addingTimeInterval(30))
        }
        timed.failed("t-soak", error: ["message": "HTTP 429 Too Many Requests", "retryAfterSeconds": 10], now: now.addingTimeInterval(40))
        XCTAssertFalse(notices.contains { $0.contains("after three retries") }, "Successful turns must reset consecutive 429 retries")

        // Post-deadline failures must stop after 5 attempts instead of looping forever.
        timed.request = { _, _ in throw EngineError(message: "thread deleted") }
        let pastDeadline = now.addingTimeInterval(4000)
        for _ in 0..<5 {
            await timed.tick("t-soak", now: pastDeadline)
        }
        XCTAssertNil(timed.model(for: "t-soak"), "TimedResearch must remove session after 5 post-deadline check failures")
    }

    /// Concurrent external MCP approval prompts must queue FIFO instead of overwriting each other,
    /// and switching away from & back to a live Claude chat must preserve streamed text.
    @MainActor
    func testChatModelQueuesApprovalsAndPreservesLiveClaudeSwitch() async {
        let chat = ChatModel()
        chat.handleRequest(1, "mcpServer/elicitation/request", ["serverName": "external-a", "message": "Allow A?"])
        chat.handleRequest(2, "mcpServer/elicitation/request", ["serverName": "external-b", "message": "Allow B?"])
        XCTAssertEqual(chat.approval?.message, "Allow A?")
        chat.answer(true)
        XCTAssertEqual(chat.approval?.message, "Allow B?", "Second concurrent approval must be dequeued after first")
        chat.answer(false)
        XCTAssertNil(chat.approval)

        // Live Claude switch: streaming text in memory survives switching away and back.
        let claudeThread = ChatThread(id: "claude-live-1", title: "Live", named: true)
        chat.active = claudeThread.id
        chat.handle("turn/started", ["threadId": claudeThread.id, "turn": ["id": "ct-1"]])
        chat.handle("item/started", ["threadId": claudeThread.id, "turnId": "ct-1", "item": ["id": "m-1", "type": "agentMessage", "text": ""]])
        chat.handle("item/agentMessage/delta", ["threadId": claudeThread.id, "itemId": "m-1", "delta": "Streaming part 1"])
        // Switch away to a new empty chat, stream a chunk while away, then switch back to claude-live-1
        chat.newChat()
        chat.handle("item/agentMessage/delta", ["threadId": claudeThread.id, "itemId": "m-1", "delta": " (while away)"])
        await chat.select(claudeThread)
        XCTAssertTrue(chat.running)
        XCTAssertEqual(chat.items.last?.text, "Streaming part 1 (while away)")
        chat.handle("item/agentMessage/delta", ["threadId": claudeThread.id, "itemId": "m-1", "delta": " + part 2"])
        XCTAssertEqual(chat.items.last?.text, "Streaming part 1 (while away) + part 2")
    }

    /// High-frequency streaming deltas coalesce into batched UI publishes while flushing immediately on completion.
    @MainActor
    func testChatModelBatchesHighFrequencyStreamingDeltasAndFlushesOnCompletion() {
        let chat = ChatModel()
        chat.deltaBatchInterval = 0.05
        chat.active = "codex-burst"
        chat.handle("turn/started", ["threadId": "codex-burst", "turn": ["id": "t-1"]])
        chat.handle("item/started", ["threadId": "codex-burst", "turnId": "t-1", "item": ["id": "msg-1", "type": "agentMessage", "text": ""]])
        let before = chat.deltaPublishCount
        for i in 0..<250 {
            chat.handle("item/agentMessage/delta", ["threadId": "codex-burst", "itemId": "msg-1", "delta": "w\(i) "])
        }
        // Only the leading-edge token should have published immediately during a tight synchronous burst.
        let duringBurst = chat.deltaPublishCount - before
        XCTAssertLessThanOrEqual(duringBurst, 3, "250 rapid deltas must coalesce instead of publishing 250 times (got \(duringBurst))")
        // turn/completed must flush all buffered deltas cleanly.
        chat.handle("turn/completed", ["threadId": "codex-burst", "turn": ["id": "t-1", "status": "completed"]])
        XCTAssertTrue(chat.items.last?.text.contains("w0 ") == true)
        XCTAssertTrue(chat.items.last?.text.contains("w249 ") == true)
    }
}
