import XCTest
@testable import AstroHunter

/// What the app must make of saved data and small cases with one right answer. The files are in tests/fixtures/shared.
final class SharedFixtureTests: XCTestCase {
    static let shared = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("tests/fixtures/shared")

    static func json(_ name: String) throws -> JSON {
        let data = try Data(contentsOf: shared.appendingPathComponent(name))
        return try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? JSON)
    }

    @MainActor
    func testClaudeStreamFixture() throws {
        let text = try String(contentsOf: Self.shared.appendingPathComponent("claude-stream.jsonl"), encoding: .utf8)
        var tools: [String: (server: String?, tool: String, args: JSON)] = [:]
        var deltas: [String] = [], steps: [String] = []
        for line in text.split(separator: "\n") {
            let object = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(line.utf8)) as? JSON)
            let turn = ClaudeHarness.translateStreamJSON(object, threadID: "claude-test", turnID: "t", assistantItemID: "m", toolMeta: &tools)
            for (method, payload) in turn.events {
                if let delta = payload["delta"] as? String { deltas.append(delta) }
                if method == "item/started", let item = payload["item"] as? JSON, let tool = item["tool"] as? String { steps.append(tool) }
            }
            if object["type"] as? String == "rate_limit_event" { XCTAssertEqual(turn.usageLeft, 75) }
        }
        XCTAssertEqual(deltas, ["I will check.", "TIC 1504460 is ready."])
        XCTAssertEqual(steps, ["find_target"])
    }

    static func rows(_ name: String) throws -> [[Any]] {
        try XCTUnwrap(try json("cases.json")[name] as? [[Any]])
    }

    /// A value from the file as text, or nil where the file says null.
    static func text(_ value: Any) -> String? { value as? String }

    // MARK: a saved chat

    @MainActor
    func testASavedChatShowsItsItems() throws {
        let saved = try Self.json("engine/find-target.json")
        let expected = try Self.json("engine/find-target.expected.json")
        let thread = try XCTUnwrap(expected["thread"] as? String)
        let turn = try XCTUnwrap(expected["turn"] as? String)
        let raw = try JSONSerialization.data(withJSONObject: try XCTUnwrap(saved["messages"]))
        let filled = String(decoding: raw, as: UTF8.self)
            .replacingOccurrences(of: "{thread}", with: thread).replacingOccurrences(of: "{turn}", with: turn)
            .replacingOccurrences(of: "{text}", with: expected["text"] as? String ?? "").replacingOccurrences(of: "{cwd}", with: "")
        let messages = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(filled.utf8)) as? [JSON])

        let chat = ChatModel()
        chat.active = thread
        for message in messages {
            chat.handle(message["method"] as? String ?? "", message["params"] as? JSON ?? [:])
        }

        let want = try XCTUnwrap(expected["items"] as? [JSON])
        XCTAssertEqual(chat.items.count, want.count)
        for (item, w) in zip(chat.items, want) {
            XCTAssertEqual(String(describing: item.kind), w["kind"] as? String)
            XCTAssertEqual(item.text, w["text"] as? String)
            XCTAssertEqual(String(describing: item.state), w["state"] as? String)
            XCTAssertEqual(item.turn, turn)
            if let icon = w["icon"] as? String { XCTAssertEqual(item.icon, icon) }
            if let tool = w["tool"] as? String { XCTAssertEqual(item.tool, tool) }
            if let details = w["details"] as? [String] { XCTAssertEqual(item.details, details) }
        }
        XCTAssertEqual(chat.running, expected["running"] as? Bool)
        XCTAssertEqual(chat.usageLeft, expected["usage_left"] as? Int)
        XCTAssertEqual(chat.usage[thread]?.used, expected["tokens_used"] as? Int)
        XCTAssertEqual(chat.usage[thread]?.window, expected["context_window"] as? Int)
        XCTAssertEqual(chat.lastTool[thread], expected["last_tool"] as? String)
        XCTAssertTrue(chat.live.isEmpty)
    }

    // MARK: small questions with one right answer

    func testChatTitlesLoseBoxesAndCoordinates() throws {
        for row in try Self.rows("chat_titles") {
            XCTAssertEqual(ChatThread.withoutPlaces(row[0] as? String ?? ""), Self.text(row[1]))
        }
    }

    @MainActor
    func testTheNewerEngineWins() throws {
        for row in try Self.rows("newer_engine") {
            XCTAssertEqual(Setup.newer(row[0] as? String ?? "", than: row[1] as? String ?? ""), row[2] as? Bool, "\(row)")
        }
    }

    @MainActor
    func testAShellCommandGetsAPlainName() throws {
        for row in try Self.rows("command_words") {
            XCTAssertEqual(ChatModel.describe(command: row[0] as? String ?? ""), Self.text(row[1]))
        }
    }

    func testASlashCommandIsReadFromADraft() throws {
        for row in try Self.rows("slash_parse") {
            let parsed = SlashCommands.parse(row[0] as? String ?? "")
            XCTAssertEqual(parsed?.name, Self.text(row[1]), "\(row)")
            XCTAssertEqual(parsed?.argument, Self.text(row[2]), "\(row)")
        }
        for row in try Self.rows("slash_matches") {
            XCTAssertEqual(SlashCommands.matches(row[0] as? String ?? "").map(\.id), row[1] as? [String], "\(row)")
        }
    }

    @MainActor
    func testAModelsTitleForAChatIsTidied() throws {
        for row in try Self.rows("clean_titles") {
            XCTAssertEqual(AppState.cleanTitle(row[0] as? String ?? ""), Self.text(row[1]), "\(row)")
        }
    }

    func testLinksFromDataServicesGoToThePageAPersonReads() throws {
        for row in try Self.rows("readable_links") {
            XCTAssertEqual(Source.readable(row[0] as? String ?? ""), Self.text(row[1]))
        }
    }

    @MainActor
    func testACommandIsSplitIntoWords() throws {
        for row in try Self.rows("command_split") {
            XCTAssertEqual(Engine.words(row[0] as? String ?? ""), row[1] as? [String])
        }
    }

    @MainActor
    func testTheUsageLeftIsThatOfTheTighterWindow() throws {
        for row in try Self.rows("usage_left") {
            XCTAssertEqual(ChatModel.left(row[0] as? JSON ?? [:]), row[1] as? Int, "\(row)")
        }
    }

    func testMentionsAreReadFromADraft() throws {
        for row in try Self.rows("mentions_visible") {
            XCTAssertEqual(Mentions.visible(row[0] as? String ?? ""), Self.text(row[1]))
        }
        for row in try Self.rows("mention_query") {
            XCTAssertEqual(Mentions.query(row[0] as? String ?? ""), Self.text(row[1]))
        }
    }

    func testAToolCallGetsAnIconAndASentence() throws {
        for row in try Self.rows("tool_lines") {
            let line = ToolGuide.describe(row[0] as? String ?? "", row[1] as? JSON ?? [:])
            XCTAssertEqual(line.0, Self.text(row[2]))
            XCTAssertEqual(line.1, Self.text(row[3]))
        }
    }

    func testAMessageSentByAWorkflowShowsItsName() throws {
        for row in try Self.rows("workflow_names") {
            XCTAssertEqual(ToolGuide.workflow(sentAs: row[0] as? String ?? "")?.title, Self.text(row[1]))
        }
    }

    @MainActor
    func testARetryWaitsAsLongAsTheProviderAsks() throws {
        for row in try Self.rows("retry_delay") {
            let wait = TimedResearch.retryDelay(error: row[0] as? JSON ?? [:], attempt: row[1] as? Int ?? 0, now: Date())
            XCTAssertEqual(wait, (row[2] as? NSNumber)?.doubleValue ?? -1, accuracy: 0.001, "\(row)")
        }
    }

    func testANewerReleaseIsToldByItsNumbers() throws {
        for row in try Self.rows("newer_release") {
            XCTAssertEqual(Updates.isNewer(Self.text(row[0]) ?? "", than: Self.text(row[1]) ?? ""), row[2] as? Bool, "\(row)")
        }
    }

    func testAProblemReportLosesItsCoordinates() throws {
        for row in try Self.rows("clean_report") {
            XCTAssertEqual(ProblemReport.clean(Self.text(row[0]) ?? ""), Self.text(row[1]))
        }
    }
}
