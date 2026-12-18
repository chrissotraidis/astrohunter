import XCTest
@testable import AstroHunter

final class LocalHarnessTests: XCTestCase {
    @MainActor
    func testLocalModelAppearsInAvailableModelsAndSurvivesReconcile() {
        let app = AppState(startEngine: false)
        app.localBaseURL = "http://127.0.0.1:11434/v1"
        app.localModel = "tyche-1:latest"
        XCTAssertTrue(app.hasLocalModel)
        XCTAssertTrue(app.availableModels.contains { $0.id == "local/tyche-1:latest" })

        app.modelID = "local/tyche-1:latest"
        app.reconcileModels()
        XCTAssertEqual(app.modelID, "local/tyche-1:latest")
        XCTAssertEqual(app.model?.id, "local/tyche-1:latest")
        XCTAssertEqual(app.model?.name, "tyche-1")
        XCTAssertEqual(app.activeHarnessName, "Local server")
        XCTAssertEqual(app.model?.defaultEffort, "low")
    }

    func testTranslateAgentJSONToolAndAssistantEvents() {
        var meta: [String: (tool: String, args: JSON)] = [:]
        let tc = LocalHarness.translateAgentJSON(
            ["type": "tool_call", "call_id": "call_1", "name": "whats_known", "arguments": ["query": "TIC 1504460"]],
            threadID: "local-1", turnID: "lturn-1", assistantItemID: "lmsg-0", toolMeta: &meta
        )
        XCTAssertEqual(tc.events.count, 1)
        XCTAssertEqual(tc.events[0].0, "item/started")
        let startItem = tc.events[0].1["item"] as? JSON
        XCTAssertEqual(startItem?["type"] as? String, "mcpToolCall")
        XCTAssertEqual(startItem?["tool"] as? String, "whats_known")

        let tr = LocalHarness.translateAgentJSON(
            ["type": "tool_result", "call_id": "call_1", "name": "whats_known", "is_error": false, "text": "{\"ok\":true}"],
            threadID: "local-1", turnID: "lturn-1", assistantItemID: "lmsg-0", toolMeta: &meta
        )
        XCTAssertEqual(tr.events.count, 1)
        XCTAssertEqual(tr.events[0].0, "item/completed")
        let doneItem = tr.events[0].1["item"] as? JSON
        XCTAssertEqual(doneItem?["status"] as? String, "completed")

        let txt = LocalHarness.translateAgentJSON(
            ["type": "assistant_text", "text": "Prior art checked."],
            threadID: "local-1", turnID: "lturn-1", assistantItemID: "lmsg-1", toolMeta: &meta
        )
        XCTAssertEqual(txt.assistantText, "Prior art checked.")
        XCTAssertEqual(txt.events.map(\.0), ["item/started", "item/completed"])

        let usage = LocalHarness.translateAgentJSON(
            ["type": "spend", "turn_usage": ["input_tokens": 1200, "output_tokens": 300]],
            threadID: "local-1", turnID: "lturn-1", assistantItemID: "lmsg-1", toolMeta: &meta
        )
        XCTAssertEqual(usage.events.count, 1)
        XCTAssertEqual(usage.events[0].0, "thread/tokenUsage/updated")

        let rDelta = LocalHarness.translateAgentJSON(
            ["type": "reasoning_delta", "delta": "Checking dips..."],
            threadID: "local-1", turnID: "lturn-1", assistantItemID: "lmsg-think-0", toolMeta: &meta
        )
        XCTAssertEqual(rDelta.events.map(\.0), ["item/reasoning/delta"])

        let rDone = LocalHarness.translateAgentJSON(
            ["type": "reasoning_done", "text": "Checking dips..."],
            threadID: "local-1", turnID: "lturn-1", assistantItemID: "lmsg-think-0", toolMeta: &meta
        )
        XCTAssertEqual(rDone.events.map(\.0), ["item/completed"])

        let aDelta = LocalHarness.translateAgentJSON(
            ["type": "assistant_delta", "delta": "Done."],
            threadID: "local-1", turnID: "lturn-1", assistantItemID: "lmsg-2", toolMeta: &meta
        )
        XCTAssertEqual(aDelta.events.map(\.0), ["item/agentMessage/delta"])
    }

    @MainActor
    func testLocalHarnessThreadStoreLifecycle() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("local-harness-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let harness = LocalHarness()
        harness.directoryOverride = dir

        let created = harness.createThread(cwd: "/tmp/proj", title: "Tyche check", named: true, model: "local/tyche-1:latest")
        XCTAssertTrue(ChatModel.isLocalThread(created.id))
        XCTAssertEqual(harness.listThreads(cwd: "/tmp/proj").map(\.id), [created.id])

        harness.rename(threadID: created.id, to: "Renamed check")
        XCTAssertEqual(harness.thread(id: created.id)?.title, "Renamed check")

        let copy = try XCTUnwrap(harness.duplicate(threadID: created.id, title: "Copy"))
        XCTAssertEqual(harness.listThreads(cwd: "/tmp/proj").count, 2)

        harness.setArchived(threadID: copy.id, archived: true)
        XCTAssertEqual(harness.listThreads(cwd: "/tmp/proj").count, 1)
        XCTAssertEqual(harness.listThreads(cwd: "/tmp/proj", archived: true).map(\.id), [copy.id])
    }
}
