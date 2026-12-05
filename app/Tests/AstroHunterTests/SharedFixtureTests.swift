import XCTest
@testable import AstroHunter

/// What both apps must make of the same data. The files are in tests/fixtures/shared, and the Windows app's tests
/// (windows/AstroHunter.Tests) read the same ones, so a change on one side fails the other until it matches.
final class SharedFixtureTests: XCTestCase {
    static let shared = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("tests/fixtures/shared")

    static func json(_ name: String) throws -> JSON {
        let data = try Data(contentsOf: shared.appendingPathComponent(name))
        return try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? JSON)
    }

    static func rows(_ name: String) throws -> [[Any]] {
        try XCTUnwrap(try json("cases.json")[name] as? [[Any]])
    }

    /// A value from the file as text, or nil where the file says null.
    static func text(_ value: Any) -> String? { value as? String }

    // MARK: a saved chat

    @MainActor
    func testASavedChatShowsTheSameItemsAsOnWindows() throws {
        let saved = try Self.json("engine/find-place.json")
        let expected = try Self.json("engine/find-place.expected.json")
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

    // MARK: a project's records

    /// What the app makes of a project folder, in the words of project.expected.json. The Windows tests build the same.
    static func made(_ root: String) -> JSON {
        let s = ProjectStore.read(root, ProjectStore.look(root).records)
        let g = ProjectStore.glance(root)
        func orNull(_ value: Any?) -> Any { value ?? NSNull() }
        return [
            "terrains": s.terrains.map { ["id": $0.id, "name": $0.name, "is_own": $0.isOwn, "area": orNull($0.area), "res": $0.res, "area_km2": $0.areaKm2] as JSON },
            "tiles": s.tiles.map {
                ["id": $0.id, "short": $0.short, "terrain": $0.terrain, "row": $0.row, "col": $0.col, "rows": $0.rows, "cols": $0.cols,
                 "status": $0.status, "verdict": orNull($0.verdict)] as JSON
            },
            "finds": s.candidates.map { c in
                ["id": c.id, "name": c.name, "status": c.status, "label": c.statusLabel, "group": c.group.title, "rank": c.rank,
                 "agreement": c.agreement, "in_layer": c.inLayer, "waiting": c.waiting, "raised": c.raised, "likely": orNull(c.likely?.status),
                 "likely_by": orNull(c.likely?.by), "second_says_built": orNull(c.secondSaysBuilt), "height": Candidate.heightWords(c.checks),
                 "x": c.x, "y": c.y, "flagged_by": c.flaggedBy, "sources": c.sources.map(\.title), "links": c.sources.map(\.link),
                 "decisions": c.decisions.map { $0.components(separatedBy: " · ").dropFirst().joined(separator: " · ") }] as JSON
            },
            "needs_you": s.groups.needsYou.map(\.id),
            "to_agree": s.groups.toAgree.map(\.id),
            "on_map": s.groups.onMap,
            "kept_on_the_map": s.candidates.filter(\.inLayer).map(\.id),
            "worth_asking": ProjectStore.worthAsking(s.candidates),
            "tally": ["open": s.tally.open, "to_check": s.tally.toCheck, "to_ask": s.tally.toAsk, "to_search": s.tally.toSearch,
                      "unprepared": s.tally.unprepared, "report_ready": s.tally.reportReady, "checked": s.tally.checked,
                      "seconded": s.tally.seconded, "sourced": s.tally.sourced] as JSON,
            "all_sources": s.allSources.map(\.title),
            "project_sources": s.sources.map {
                ["title": $0.title, "status": $0.status, "status_label": $0.statusLabel, "finding": $0.finding, "link": $0.link, "host": $0.host] as JSON
            },
            "points": s.points.map { ["name": $0.name, "tile": orNull($0.tile), "x": $0.x, "y": $0.y] as JSON },
            "blind_test": s.blindTest,
            "glance": ["tiles": g.tiles, "unscreened": g.unscreened, "finds": g.finds, "undecided": g.undecided, "needs_you": g.needsYou,
                       "to_agree": g.toAgree,
                       "leads": g.leads.map { ["id": $0.id, "name": $0.name, "agreement": $0.agreement, "rank": $0.rank, "x": orNull($0.x), "y": orNull($0.y)] as JSON }] as JSON,
            "searched_boxes": ProjectStore.searchedBoxes([root]).count,
        ]
    }

    func testAProjectIsReadAsOnWindows() throws {
        let root = Self.shared.appendingPathComponent("project").path
        let expected = try Self.json("project.expected.json")
        let made = Self.made(root)
        for (key, want) in expected where key != "about" {
            XCTAssertEqual(made[key] as? NSObject, want as? NSObject, key)
        }
        XCTAssertEqual(Set(made.keys), Set(expected.keys).subtracting(["about"]))
    }

    func testTheAppAgreesWithTheToolsOnWhatIsKeptOnTheMap() throws {
        let root = Self.shared.appendingPathComponent("project").path
        let tools = try Self.json("project.tools.json")
        let finds = ProjectStore.read(root, ProjectStore.look(root).records).candidates
        XCTAssertEqual(finds.map(\.id), tools["finds"] as? [String])
        XCTAssertEqual(finds.filter(\.inLayer).map(\.id).sorted(), tools["kept_on_the_map"] as? [String])
        for c in finds {
            XCTAssertEqual(c.status, (tools["statuses"] as? [String: String])?[c.id])
            XCTAssertEqual(Candidate.heightWords(c.checks), (tools["height_words"] as? [String: String])?[c.id])
        }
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

    func testAPointFallsInThePlaceTheOpenDataNames() throws {
        for row in try Self.rows("reach_place") {
            let lon = (row[0] as? NSNumber)?.doubleValue ?? 0, lat = (row[1] as? NSNumber)?.doubleValue ?? 0
            XCTAssertEqual(Reach.place(lon: lon, lat: lat), row[2] as? String, "\(row)")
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
