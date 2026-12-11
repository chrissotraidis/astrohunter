import Foundation

/// Official Claude Code MCP integration (SAFE_LOOP S2): gives the person's own Claude Code CLI AstroHunter's tools and
/// search guide so Claude subscriptions stay strictly inside Anthropic's official harness. AstroHunter never spawns
/// `claude -p` subprocesses over a consumer subscription.
enum ClaudeCode {
    /// Whether Claude Code has AstroHunter's tool server.
    static func connected(_ claude: String) async -> Bool {
        await Shell.run(claude, ["mcp", "get", "astrohunter"]).code == 0
    }

    private static var skillFile: URL { Paths.homeURL.appendingPathComponent(".claude/skills/astrohunter/SKILL.md") }

    /// Give Claude Code, for this person, AstroHunter's tool server and its search guide as a skill. Returns a problem in
    /// words, or nil. A guide already there is kept, unless it is AstroHunter's own.
    static func connect(_ claude: String, tools: String, skill: String) async -> String? {
        let add = await Shell.run(claude, ["mcp", "add", "--scope", "user", "astrohunter",
                                           "-e", "ASTROHUNTER_PROJECTS_HOME=\(Paths.projectsHome.path)",
                                           "-e", "ASTROHUNTER_KEYS=\(Keys.file.path)", "--", tools])
        guard add.code == 0 else { return "Claude Code did not take the tools: " + add.out.trimmingCharacters(in: .whitespacesAndNewlines).prefix(200) }
        let existing = (try? String(contentsOf: skillFile, encoding: .utf8)) ?? ""
        if !skill.isEmpty, existing.isEmpty || existing.contains("name: astrohunter") {
            try? FileManager.default.createDirectory(at: skillFile.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? skill.write(to: skillFile, atomically: true, encoding: .utf8)
        }
        return nil
    }

    /// Take the tool server out of Claude Code, and move AstroHunter's guide to the Trash.
    static func disconnect(_ claude: String) async -> String? {
        let remove = await Shell.run(claude, ["mcp", "remove", "--scope", "user", "astrohunter"])
        if ((try? String(contentsOf: skillFile, encoding: .utf8)) ?? "").contains("name: astrohunter") {
            try? FileManager.default.trashItem(at: skillFile.deletingLastPathComponent(), resultingItemURL: nil)
        }
        return remove.code == 0 ? nil : "Claude Code did not remove the tools: " + remove.out.trimmingCharacters(in: .whitespacesAndNewlines).prefix(200)
    }
}
