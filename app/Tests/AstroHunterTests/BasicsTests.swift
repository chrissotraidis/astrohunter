import XCTest
@testable import AstroHunter

/// The day-one basics that can be checked without the window: telling versions apart, and keeping locations out of
/// a problem report.
final class BasicsTests: XCTestCase {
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
        for forbidden in ["opencodex", "127.0.0.1", "localhost", "10100", "[model_providers", "[profiles", "base_url", "catalog_json"] {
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
}
