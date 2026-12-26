import AppKit
import Observation
import SwiftUI
import UniformTypeIdentifiers

typealias JSON = [String: Any]

/// A colour scheme for the whole app.
/// Each look's faint text keeps at least 4.6:1 contrast on every surface it sits on (bg, side, raised, pop).
struct Palette {
    let bg, side, raised, pop, ink, text, dim, faint, accent, accentDeep, tan, green, amber, primary: Color

    private static func rgb(_ hex: UInt32) -> Color {
        Color(red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }

    /// The colours of the app icon: a midnight sky, starlight cream, the pale cyan of data and the amber of the dip.
    /// `tan` is the warm label colour and `green` means "passed" or "looks real", as in Dighouse.
    static let night = Palette(
        bg: rgb(0x111829), side: rgb(0x0B101D), raised: rgb(0x1B2439), pop: rgb(0x1F2940), ink: rgb(0xD6E4FF),
        text: rgb(0xEEF1F7), dim: rgb(0xAEB8CC), faint: rgb(0x8892A8), accent: rgb(0x8FD3FF), accentDeep: rgb(0x2E6F97),
        tan: rgb(0xF0C987), green: rgb(0x72D6A0), amber: rgb(0xF2A33A), primary: rgb(0xF3E9D2))
    /// The sky just after sunset: violet and warm gold.
    static let dusk = Palette(
        bg: rgb(0x1A1630), side: rgb(0x120F23), raised: rgb(0x262140), pop: rgb(0x2A2447), ink: rgb(0xE8E0FF),
        text: rgb(0xF1EEF8), dim: rgb(0xBDB4D2), faint: rgb(0x968DAC), accent: rgb(0xF0C987), accentDeep: rgb(0x8A6A35),
        tan: rgb(0xF0C987), green: rgb(0x72D6A0), amber: rgb(0xF2A33A), primary: rgb(0xF1ECF9))
    static let graphite = Palette(
        // Its own colour for menus. It used to borrow the theme's, which the theme was still working out when the app
        // started in this look, so the app stopped before its window opened.
        bg: Color(white: 0.129), side: Color(white: 0.09), raised: Color(white: 0.185), pop: Color(white: 0.2), ink: .white,
        text: Color(white: 0.925), dim: Color(white: 0.7), faint: Color(white: 0.612), accent: rgb(0x5CA6FF), accentDeep: rgb(0x2B6EDB),
        tan: rgb(0xDBB075), green: rgb(0x5CC76B), amber: rgb(0xF5AD42), primary: .white)
}

/// The looks a person can pick in Settings.
enum Look: String, CaseIterable {
    case night = "Night", dusk = "Dusk", graphite = "Graphite"

    var palette: Palette {
        switch self {
        case .night: return .night
        case .dusk: return .dusk
        case .graphite: return .graphite
        }
    }

    var note: String {
        switch self {
        case .night: return "Midnight blue"
        case .dusk: return "Violet and gold"
        case .graphite: return "Neutral grey"
        }
    }
}

/// The text sizes, smallest first. ⌘+ and ⌘− step through them, and Settings › How it looks lists them.
enum TextSize {
    static let all: [(id: String, name: String, scale: CGFloat)] = [
        ("small", "Small", 0.92), ("standard", "Standard", 1), ("large", "Large", 1.1), ("larger", "Larger", 1.2), ("largest", "Largest", 1.3),
    ]

    static func scale(_ id: String) -> CGFloat { all.first { $0.id == id }?.scale ?? 1 }
}

/// Movement is short and quiet, and there is none when the Mac is set to reduce motion.
enum Motion {
    static var reduce: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    static func ease(_ seconds: Double = 0.2) -> Animation? { reduce ? nil : .easeOut(duration: seconds) }

    /// A small overshoot, for a tick that lands or a number that changes.
    static var settle: Animation? { reduce ? nil : .spring(response: 0.35, dampingFraction: 0.62) }
}

/// The text size, observed: a view that reads Theme.scale while it is drawn is drawn again when the size changes, and only
/// that view. Before, a change rebuilt the whole window, so ⌘+ froze it for most of a second on a large project and lost
/// the map's place and the open sheets (EASE_LOOP E2).
@Observable
final class TextScale: @unchecked Sendable {
    static let shared = TextScale()   // set only on the main thread, from AppState.textSize
    var value: CGFloat = TextSize.scale(UserDefaults.standard.string(forKey: "textSize") ?? "standard")
}

/// The window's size, observed: only the sheets and menus that size themselves to the window read it, so a resize redraws
/// them and not the whole app. On AppState, every step of a resize redrew every page.
@Observable
final class WindowSize: @unchecked Sendable {
    static let shared = WindowSize()   // set only on the main thread, from MainView
    var value = CGSize(width: 1380, height: 880)
}

/// The look, observed like the text size: a view that reads a colour while it is drawn is drawn again when the look
/// changes, in place. Before, a new look rebuilt the whole window, so every page arrived again and lost its scroll.
@Observable
final class LookNow: @unchecked Sendable {
    static let shared = LookNow()   // set only on the main thread, from AppState.look
    var palette = (Look(rawValue: UserDefaults.standard.string(forKey: "look") ?? "") ?? .night).palette
}

enum Theme {
    /// How large text is drawn, from ⌘+ and ⌘− or Settings › How it looks. Every font size is multiplied by it.
    static var scale: CGFloat { TextScale.shared.value }

    static var palette: Palette {
        get { LookNow.shared.palette }
        set { LookNow.shared.palette = newValue }
    }

    static var bg: Color { palette.bg }
    static var side: Color { palette.side }
    static var raised: Color { palette.raised }
    /// The surface of menus that float over a page.
    static var pop: Color { palette.pop }
    /// The light colour that is laid over the background, faintly, for fills and outlines.
    static var ink: Color { palette.ink }
    static var hover: Color { palette.ink.opacity(0.07) }
    static var line: Color { palette.ink.opacity(0.1) }
    static var text: Color { palette.text }
    static var dim: Color { palette.dim }
    static var faint: Color { palette.faint }
    static var accent: Color { palette.accent }
    static var accentDeep: Color { palette.accentDeep }
    static var tan: Color { palette.tan }
    static var green: Color { palette.green }
    static var amber: Color { palette.amber }
    /// A cool blue for data that is not the star's own, the same in every look.
    static let water = Color(red: 0.38, green: 0.62, blue: 0.86)
    /// Two more colours for telling choices apart, the same in every look.
    static let violet = Color(red: 0.68, green: 0.6, blue: 0.92)
    static let rose = Color(red: 0.9, green: 0.55, blue: 0.56)
    /// Fired clay: a warm colour that sits with the tan and the green in every look.
    static let clay = Color(red: 0.89, green: 0.6, blue: 0.47)
    /// A sky seen through haze: the cool colour among the warm ones, quieter than the water.
    static let sky = Color(red: 0.55, green: 0.72, blue: 0.84)
    /// The fill of the one main button on a screen.
    static var primary: Color { palette.primary }
}

enum Shell {
    /// Run a program and collect what it prints.
    static func run(
        _ exe: String,
        _ args: [String],
        env: [String: String]? = nil,
        in folder: String? = nil,
        input: String? = nil,
        mergeStderr: Bool = true,
        timeout: TimeInterval? = nil
    ) async -> (code: Int32, out: String) {
        final class Box: @unchecked Sendable {
            let lock = NSLock()
            var process: Process?
            var cancelled = false
            func set(_ p: Process) -> Bool {
                lock.lock(); defer { lock.unlock() }
                if cancelled { return false }
                process = p
                return true
            }
            func terminate() {
                lock.lock()
                cancelled = true
                let p = process
                lock.unlock()
                if let p, p.isRunning { p.terminate() }
            }
        }
        let box = Box()
        var timer: Task<Void, Never>?
        if let timeout, timeout > 0 {
            timer = Task {
                try? await Task.sleep(for: .seconds(timeout))
                guard !Task.isCancelled else { return }
                box.terminate()
            }
        }
        defer { timer?.cancel() }
        return await withTaskCancellationHandler {
            await withCheckedContinuation { done in
                DispatchQueue.global().async {
                    let p = Process()
                    p.executableURL = URL(fileURLWithPath: exe)
                    p.arguments = args
                    if let env { p.environment = env }
                    if let folder { p.currentDirectoryURL = URL(fileURLWithPath: folder) }
                    let pipe = Pipe()
                    p.standardOutput = pipe
                    p.standardError = mergeStderr ? pipe : FileHandle.nullDevice
                    let feed = input.map { _ in Pipe() }
                    if let feed { p.standardInput = feed } else { p.standardInput = FileHandle.nullDevice }
                    guard box.set(p) else {
                        done.resume(returning: (-1, "Cancelled"))
                        return
                    }
                    do { try p.run() } catch {
                        done.resume(returning: (-1, error.localizedDescription))
                        return
                    }
                    if let feed, let input {
                        try? feed.fileHandleForWriting.write(contentsOf: Data(input.utf8))
                        try? feed.fileHandleForWriting.close()
                    }
                    let data = pipe.fileHandleForReading.readDataToEndOfFile()
                    p.waitUntilExit()
                    done.resume(returning: (p.terminationStatus, String(decoding: data, as: UTF8.self)))
                }
            }
        } onCancel: {
            box.terminate()
        }
    }
}

/// API keys and open-data tokens kept in one file only this person can read (mode 600), where the tools look for them
/// (src/astrohunter/system.py, access_key).
enum Keys {
    static var file: URL { Paths.support.appendingPathComponent("keys.json") }

    static func read(_ name: String) -> String {
        guard let data = try? Data(contentsOf: file), let all = try? JSONSerialization.jsonObject(with: data) as? [String: String] else { return "" }
        return all[name] ?? ""
    }

    static func has(_ name: String) -> Bool { !read(name).isEmpty }

    /// Validate a local OpenAI-compatible vision server URL (Ollama, LM Studio, MLX): loopback only, never port 10100 (OpenCodex).
    nonisolated static func allowedLocalURL(_ raw: String) -> URL? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme),
              let host = url.host?.lowercased(), ["127.0.0.1", "localhost", "::1"].contains(host),
              url.port != 10100 else { return nil }
        return url
    }

    static func write(_ name: String, _ value: String) {
        var all = ((try? Data(contentsOf: file)).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: String] }) ?? [:]
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        all[name] = trimmed.isEmpty ? nil : trimmed
        guard let data = try? JSONSerialization.data(withJSONObject: all, options: [.prettyPrinted, .sortedKeys]) else { return }
        FileManager.default.createFile(atPath: file.path, contents: data, attributes: [.posixPermissions: 0o600])
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
    }

    /// Whether a key's own service takes it: true, false, or nil when the service gave no clear answer. The key goes
    /// to that service and nowhere else.
    static func accepted(_ name: String, _ key: String) async -> Bool? {
        var request: URLRequest
        switch name {
        case "openalex":
            guard let url = URL(string: "https://api.openalex.org/works?per-page=1&select=id") else { return nil }
            request = URLRequest(url: url)
            request.setValue("Bearer " + key, forHTTPHeaderField: "Authorization")
        case "openai_api_key":
            guard let url = URL(string: "https://api.openai.com/v1/models") else { return nil }
            request = URLRequest(url: url)
            request.setValue("Bearer " + key, forHTTPHeaderField: "Authorization")
        case "anthropic_api_key":
            guard let url = URL(string: "https://api.anthropic.com/v1/models") else { return nil }
            request = URLRequest(url: url)
            request.setValue(key, forHTTPHeaderField: "x-api-key")
            request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
        default:
            return nil
        }
        request.timeoutInterval = 15
        guard let status = ((try? await URLSession.shared.data(for: request))?.1 as? HTTPURLResponse)?.statusCode else { return nil }
        return status == 200 ? true : [401, 403].contains(status) ? false : nil
    }
}

/// The icon an app connected in Codex ships with, read from its plugin folder on this Mac, so a card for Gmail or
/// Notion wears that app's own mark. Nothing is fetched.
@MainActor
enum PluginIcons {
    private static var found: [String: NSImage?] = [:]

    static func icon(_ plugin: String) -> NSImage? {
        if let known = found[plugin] { return known }
        let fm = FileManager.default
        let cache = Paths.codexHome.appendingPathComponent("plugins/cache")
        var image: NSImage?
        search: for market in ((try? fm.contentsOfDirectory(atPath: cache.path)) ?? []).sorted() {
            let folder = cache.appendingPathComponent(market).appendingPathComponent(plugin)
            for version in ((try? fm.contentsOfDirectory(atPath: folder.path)) ?? []).sorted().reversed() {
                let root = folder.appendingPathComponent(version).standardizedFileURL
                guard let data = try? Data(contentsOf: root.appendingPathComponent(".codex-plugin/plugin.json")),
                      let face = (try? JSONSerialization.jsonObject(with: data) as? JSON)?["interface"] as? JSON else { continue }
                for key in ["logo", "composerIcon"] {
                    // The path comes from the plugin's own file, so it is kept inside the plugin's folder.
                    guard let name = face[key] as? String else { continue }
                    let file = root.appendingPathComponent(name).standardizedFileURL
                    if file.path.hasPrefix(root.path + "/"), let read = NSImage(contentsOf: file) {
                        image = read
                        break search
                    }
                }
            }
        }
        found[plugin] = image
        return image
    }
}

enum Paths {
    /// The home folder. ASTROHUNTER_HOME points a copy of the app at another, empty home, so a first run can be tried
    /// without touching the real one. macOS's own folder lookups ignore HOME, so everything here goes through this.
    static var home: String { ProcessInfo.processInfo.environment["ASTROHUNTER_HOME"] ?? NSHomeDirectory() }
    static var homeURL: URL { URL(fileURLWithPath: home) }

    static var support: URL {
        let base = ProcessInfo.processInfo.environment["ASTROHUNTER_HOME"] != nil
            ? homeURL.appendingPathComponent("Library/Application Support")
            : FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let dir = base.appendingPathComponent("AstroHunter")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    /// Where chats that belong to no project run.
    static var general: URL {
        let dir = support.appendingPathComponent("General")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    /// The engine's own folder. Codex saves every chat in its home folder, and the Codex app lists that folder, so with
    /// the shared ~/.codex AstroHunter's chats filled the Codex sidebar. Here they stay in AstroHunter.
    static var codexHome: URL {
        let dir = support.appendingPathComponent("Codex")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    /// Set up AstroHunter's own Codex folder before the engine starts (SAFE_LOOP S1).
    /// AstroHunter keeps its own sign-in file (never symlinking ~/.codex/auth.json, so Codex and AstroHunter cannot
    /// race on token refreshes or overwrite each other) and never imports third-party proxy providers, base URLs or
    /// model catalogs from ~/.codex/config.toml. Only safe settings (plugins, marketplaces, shell policy, features)
    /// carry over.
    static func prepareCodexHome() {
        let fm = FileManager.default
        let codex = homeURL.appendingPathComponent(".codex")
        let home = codexHome
        isolateCodexAuth(in: home)
        let pluginsSource = codex.appendingPathComponent("plugins"), pluginsLink = home.appendingPathComponent("plugins")
        let present = (try? fm.attributesOfItem(atPath: pluginsLink.path)) != nil || (try? fm.destinationOfSymbolicLink(atPath: pluginsLink.path)) != nil
        if fm.fileExists(atPath: pluginsSource.path), !present { try? fm.createSymbolicLink(at: pluginsLink, withDestinationURL: pluginsSource) }
        let raw = (try? String(contentsOf: codex.appendingPathComponent("config.toml"), encoding: .utf8)) ?? ""
        let written = sanitizedCodexConfig(raw, in: codex)
        let target = home.appendingPathComponent("config.toml")
        if (try? String(contentsOf: target, encoding: .utf8)) != written { try? written.write(to: target, atomically: true, encoding: .utf8) }
    }

    /// Remove any legacy symlink from AstroHunter's Codex folder to ~/.codex/auth.json without touching the target file.
    static func isolateCodexAuth(in home: URL) {
        let fm = FileManager.default
        let auth = home.appendingPathComponent("auth.json")
        if let attrs = try? fm.attributesOfItem(atPath: auth.path), (attrs[.type] as? FileAttributeType) == .typeSymbolicLink {
            try? fm.removeItem(at: auth)
        }
    }

    /// Keep only non-proxy Codex settings from ~/.codex/config.toml so AstroHunter's Codex engine talks only to
    /// OpenAI's official endpoints and never inherits OpenCodex or custom reverse-proxy routing.
    static func sanitizedCodexConfig(_ text: String, in codex: URL) -> String {
        let keep = ["shell_environment_policy", "features", "plugins", "marketplaces"]
        var out = ["# Written by AstroHunter at each launch from ~/.codex/config.toml: safe settings and installed plugins only (no proxies).", ""]
        var table: String? = nil
        for line in text.components(separatedBy: "\n") {
            let t = line.trimmingCharacters(in: .whitespaces)
            if t.hasPrefix("["), t.hasSuffix("]") {
                table = t.trimmingCharacters(in: CharacterSet(charactersIn: "[] ")).replacingOccurrences(of: "\"", with: "")
            }
            let lower = t.lowercased()
            if let table {
                if !keep.contains(where: { table == $0 || table.hasPrefix($0 + ".") }) { continue }
                if ["127.0.0.1", "localhost", "10100", "opencodex", "base_url", "model_provider"].contains(where: { lower.contains($0) }) { continue }
                out.append(line)
            } else {
                let key = lower.split(separator: "=", maxSplits: 1).first?.trimmingCharacters(in: .whitespaces) ?? ""
                let blockedKey = ["notify", "model", "model_provider", "model_catalog_json", "openai_base_url", "chatgpt_base_url", "base_url", "sandbox_mode", "approval_policy", "default_permissions"].contains(key)
                    || key.hasSuffix("_base_url") || key.hasSuffix("_catalog_json")
                let blockedValue = lower.contains("127.0.0.1") || lower.contains("localhost") || lower.contains("10100") || lower.contains("opencodex")
                if !t.isEmpty, !t.hasPrefix("#"), !blockedKey, !blockedValue {
                    out.append(anchored(line, in: codex))
                }
            }
        }
        return out.joined(separator: "\n") + "\n"
    }

    /// A relative file path named in ~/.codex/config.toml is written in full so AstroHunter's isolated Codex folder finds it.
    static func anchored(_ line: String, in codex: URL) -> String {
        let parts = line.split(separator: "=", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
        guard parts.count == 2, parts[0].hasSuffix("_json") || parts[0].hasSuffix("_file"),
              parts[1].hasPrefix("\""), parts[1].hasSuffix("\""), parts[1].count > 2 else { return line }
        let path = String(parts[1].dropFirst().dropLast())
        guard !path.hasPrefix("/"), !path.hasPrefix("~") else { return line }
        return "\(parts[0]) = \"\(codex.appendingPathComponent(path).path)\""
    }

    /// Whether a path sits inside a folder macOS keeps in iCloud (iCloud Drive, or Desktop/Documents when synced).
    /// Checks path prefixes first so paths under ~/AstroHunter never touch ~/Library/Mobile Documents or trigger macOS
    /// iCloud Drive permission prompts.
    static func inCloud(_ path: String) -> Bool {
        func inside(_ folder: String) -> Bool { path == folder || path.hasPrefix(folder + "/") }
        if let test = UserDefaults.standard.string(forKey: "cloudFolderForTest"), inside(test) { return true }
        if inside(home + "/Library/Mobile Documents") { return true }
        guard inside(home + "/Documents") || inside(home + "/Desktop") else { return false }
        if (try? URL(fileURLWithPath: path).resourceValues(forKeys: [.isUbiquitousItemKey]))?.isUbiquitousItem == true { return true }
        return FileManager.default.fileExists(atPath: home + "/Library/Mobile Documents/com~apple~CloudDocs/Documents")
    }

    /// Where projects go when they leave iCloud: the chosen projects folder if it is on this Mac, else ~/AstroHunter.
    static var localProjectsHome: URL {
        let chosen = UserDefaults.standard.string(forKey: "projectsHome")
        if let chosen, !inCloud(chosen) { return URL(fileURLWithPath: chosen) }
        return homeURL.appendingPathComponent("AstroHunter")
    }

    /// Where new projects go: ~/AstroHunter, or the folder the person chose in Settings if it is not kept in iCloud.
    /// Projects made earlier stay where they are; Home offers to move any that sit in iCloud.
    static var projectsHome: URL {
        if let custom = UserDefaults.standard.string(forKey: "projectsHome"), !inCloud(custom) { return URL(fileURLWithPath: custom) }
        return homeURL.appendingPathComponent("AstroHunter")
    }

    /// The person's GitHub folder, used for a project only when they ask to work out of it.
    static var githubHome: URL {
        if let custom = UserDefaults.standard.string(forKey: "githubHome") { return URL(fileURLWithPath: custom) }
        return homeURL.appendingPathComponent("GitHub")
    }

    /// Why the GitHub folder can't hold projects, or nil when it can.
    static var githubProblem: String? {
        let path = githubHome.resolvingSymlinksInPath().path
        if inCloud(path) { return "Your GitHub folder is kept in iCloud, where files go offline, so projects can't go there." }
        if !FileManager.default.fileExists(atPath: path) { return "There is no GitHub folder in your home folder." }
        return nil
    }

    /// A path as a person reads it, with the home folder as ~.
    static func short(_ path: String) -> String {
        return path.hasPrefix(home + "/") ? "~" + path.dropFirst(home.count) : path
    }
}

// MARK: - What the app shows

struct ModelInfo: Identifiable, Hashable {
    let id: String
    let name: String
    let readsImages: Bool
    let hearsAudio: Bool
    let isDefault: Bool
    let efforts: [String]
    let defaultEffort: String?
    /// What the model list says each thinking step is for, by step.
    var effortNotes: [String: String] = [:]

    /// Routed third-party proxy models (any id with "/") and Google/Gemini routes are never offered through Codex
    /// (SAFE_LOOP S1): Codex talks only to OpenAI's official backend.
    static func unsupported(_ id: String) -> Bool {
        let id = id.lowercased()
        return id.contains("/") || ["google", "gemini", "antigravity"].contains { id.contains($0) }
    }

    /// The preferred second-opinion order (SAFE_LOOP S3): Claude Sonnet over Anthropic's official API when a key is
    /// set, else GPT-6 Luna over OpenAI's official API, else Codex's own GPT-6 Luna.
    static let secondOpinionOrder = ["anthropic/claude-sonnet-5-5", "openai/gpt-6-luna", "gpt-6-luna"]

    /// Claude models asked directly over Anthropic's official Messages API with an Anthropic API key (SAFE_LOOP S3).
    static let anthropicAPI = [
        ModelInfo(id: "anthropic/claude-sonnet-5-5", name: "Claude Sonnet 5.5 (Anthropic API)", readsImages: true, hearsAudio: false,
                  isDefault: false, efforts: [], defaultEffort: nil),
        ModelInfo(id: "anthropic/claude-haiku-5-5", name: "Claude Haiku 5.5 (Anthropic API)", readsImages: true, hearsAudio: false,
                  isDefault: false, efforts: [], defaultEffort: nil),
    ]

    /// OpenAI vision models asked directly over OpenAI's official Responses API with an OpenAI API key (SAFE_LOOP S3).
    static let openAIAPI = [
        ModelInfo(id: "openai/gpt-6-luna", name: "GPT-6 Luna (OpenAI API)", readsImages: true, hearsAudio: false,
                  isDefault: false, efforts: [], defaultEffort: nil),
        ModelInfo(id: "openai/gpt-5.4-mini", name: "GPT-5.4 mini (OpenAI API)", readsImages: true, hearsAudio: false,
                  isDefault: false, efforts: [], defaultEffort: nil),
    ]

    /// Claude models run interactively inside AstroHunter through Anthropic's official Claude Code CLI harness
    /// (never proxied through Codex).
    static let claudeHarness = [
        ModelInfo(id: "claude/sonnet", name: "Claude Sonnet 5.5", readsImages: true, hearsAudio: false,
                  isDefault: true, efforts: ["low", "medium", "high"], defaultEffort: "medium",
                  effortNotes: ["low": "Fast replies for quick checks.", "medium": "Balanced for everyday searches.", "high": "Deeper reasoning on tricky light curves."]),
        ModelInfo(id: "claude/haiku", name: "Claude Haiku 5.5", readsImages: true, hearsAudio: false,
                  isDefault: false, efforts: ["low", "medium", "high"], defaultEffort: "low",
                  effortNotes: ["low": "Fastest and lightest on usage.", "medium": "Balanced.", "high": "More thorough."]),
        ModelInfo(id: "claude/opus", name: "Claude Opus 5.5", readsImages: true, hearsAudio: false,
                  isDefault: false, efforts: ["low", "medium", "high"], defaultEffort: "medium",
                  effortNotes: ["low": "Lighter Opus reasoning.", "medium": "Strongest reasoning on complex cases.", "high": "Deepest analysis (uses plan quota fastest)."]),
    ]

    static func viaClaudeHarness(_ id: String) -> Bool { id.hasPrefix("claude/") }
    static func claudeAlias(_ id: String) -> String { String(id.dropFirst("claude/".count)) }
    static func viaDirectAPI(_ id: String) -> Bool { id.hasPrefix("anthropic/") || id.hasPrefix("openai/") || id.hasPrefix("local/") }
    static func viaAnthropicAPI(_ id: String) -> Bool { id.hasPrefix("anthropic/") }
    static func viaOpenAIAPI(_ id: String) -> Bool { id.hasPrefix("openai/") }
    static func viaLocalAPI(_ id: String) -> Bool { id.hasPrefix("local/") }

    /// Which official harness or direct endpoint runs a model, shown transparently in Settings and the chat box.
    nonisolated static func harnessName(_ id: String) -> String {
        if id.hasPrefix("claude/") { return "Claude Code" }
        if id.hasPrefix("anthropic/") { return "Anthropic API" }
        if id.hasPrefix("openai/") { return "OpenAI API" }
        if id.hasPrefix("local/") { return "Local server" }
        return "Codex"
    }

    static func localModel(_ name: String) -> ModelInfo {
        let display = name.hasSuffix(":latest") ? String(name.dropLast(":latest".count)) : name
        return ModelInfo(id: "local/\(name)", name: display, readsImages: true, hearsAudio: false,
                         isDefault: false, efforts: ["minimal", "low", "medium", "high"], defaultEffort: "low",
                         effortNotes: [
                             "minimal": "Fastest local replies for routine checks.",
                             "low": "Recommended default for local models such as Tyche-1.",
                             "medium": "Deeper reasoning for careful vetting.",
                             "high": "Slowest; may think longer on local hardware.",
                         ])
    }

    /// Who makes a model, from its id: "anthropic/claude-sonnet-5-5" and "openai/gpt-6-luna" give "claude" and "gpt".
    static func maker(_ id: String) -> String {
        (id.split(separator: "/").last.map(String.init) ?? id).split(separator: "-").first.map { $0.lowercased() } ?? id
    }
}

struct ProjectRef: Identifiable, Codable, Hashable {
    var path: String
    var name: String
    var id: String { path }
}

struct Source: Identifiable {
    let id = UUID()
    let title: String, status: String, finding: String
    let link: String

    init(title: String, status: String, finding: String, link: String = "") {
        self.title = title
        self.status = status
        self.finding = finding
        self.link = Self.readable(link)
    }

    /// "could_not_open" reads "Could not open".
    var statusLabel: String {
        let words = status.replacingOccurrences(of: "_", with: " ")
        return words.prefix(1).uppercased() + words.dropFirst()
    }

    /// The site the link goes to, such as "doi.org" or "mesoweb.com".
    var host: String { URL(string: link)?.host?.replacingOccurrences(of: "www.", with: "") ?? "" }

    /// The page a person reads for a link an agent copied from a data service: a DOI from DataCite or Crossref's
    /// API goes to doi.org, an OpenAlex work to its page. Older records hold such links, so they are mended here.
    static func readable(_ link: String) -> String {
        guard let url = URL(string: link.trimmingCharacters(in: .whitespaces)), let host = url.host?.lowercased() else { return link }
        let path = url.path.removingPercentEncoding ?? url.path
        func doi(after prefix: String) -> String? {
            guard let range = path.range(of: prefix) else { return nil }
            let rest = String(path[range.upperBound...])
            return rest.hasPrefix("10.") ? "https://doi.org/" + rest : nil
        }
        if host == "api.datacite.org", let d = doi(after: "/dois/") { return d }
        if host == "api.crossref.org", let d = doi(after: "/works/") { return d }
        if host == "api.openalex.org", path.hasPrefix("/works/") {
            let id = String(path.dropFirst("/works/".count))
            if id.lowercased().hasPrefix("https://doi.org/") { return id }
            if id.lowercased().hasPrefix("doi:") { return "https://doi.org/" + id.dropFirst(4) }
            return "https://openalex.org/" + id
        }
        return link
    }
}

struct PlanStep: Hashable {
    let text: String
    let status: String
}

struct ChatItem: Identifiable {
    enum Kind { case user, agent, step, plan, note }
    enum State { case running, done, failed }
    let id: String
    var kind: Kind
    var text: String
    var icon = "circle"
    var state = State.done
    var tool: String?
    var details: [String] = []
    var result: String?
    var images: [String] = []
    var showsImage = false
    var plan: [PlanStep] = []
    var projectPath: String?
    var files: [String] = []
    /// The engine's turn this belongs to, so a chat can be copied up to here.
    var turn: String?
}

/// Something attached to a message: an image, a sound, a video, or any other file.
struct Attachment: Identifiable, Hashable {
    enum Kind { case image, audio, video, file }
    let path: String
    var id: String { path }
    var name: String { URL(fileURLWithPath: path).lastPathComponent }

    var kind: Kind {
        guard let type = UTType(filenameExtension: URL(fileURLWithPath: path).pathExtension) else { return .file }
        if type.conforms(to: .image) { return .image }
        if type.conforms(to: .movie) || type.conforms(to: .video) { return .video }
        if type.conforms(to: .audio) { return .audio }
        return .file
    }

    var icon: String {
        switch kind {
        case .image: return "photo"
        case .audio: return "waveform"
        case .video: return "film"
        case .file: return "doc"
        }
    }
}

/// A tool server the person added to AstroHunter.
struct ToolServer: Identifiable, Codable, Hashable {
    var name: String
    var command: String
    var id: String { name }
    var key: String { name.lowercased().map { $0.isLetter || $0.isNumber ? String($0) : "_" }.joined() }
}

/// How New project opens: empty, or with a star or position typed elsewhere to look up at once.
struct StartingPoint: Identifiable, Hashable {
    let id: String
    /// A star or position to look up when the New project page opens.
    var search: String? = nil
    var quickLook = false
}

/// A chat as a record for the project it made.
enum ChatTranscript {
    /// A chat in plain words for the project's notes: what the person said, what the agent answered, and each step.
    static func conversation(_ items: [ChatItem]) -> String {
        let lines: [String] = items.compactMap { item in
            switch item.kind {
            case .user: return "**Person:** " + item.text
            case .agent: return item.text.isEmpty ? nil : "**Agent:** " + item.text
            case .step: return item.tool == "thinking" ? nil : "- " + item.text
            default: return nil
            }
        }
        return String(lines.joined(separator: "\n\n").prefix(40_000))
    }
}

enum Images {
    private static let cache = NSCache<NSString, NSImage>()

    static func load(_ path: String) -> NSImage? {
        let stamp = FileInfo.modified(path)?.timeIntervalSince1970 ?? 0
        let key = "\(path)#\(stamp)" as NSString
        if let hit = cache.object(forKey: key) { return hit }
        guard stamp > 0, let img = NSImage(contentsOfFile: path) else { return nil }
        cache.setObject(img, forKey: key)
        return img
    }

}

extension String {
    /// Inline Markdown (bold, code, links) rendered as text; falls back to the plain string.
    var inlineMarkdown: AttributedString {
        (try? AttributedString(markdown: self, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
            ?? AttributedString(self)
    }
}


extension String {
    /// A path with the home folder shortened to ~, for showing to a person.
    var tildePath: String { (self as NSString).abbreviatingWithTildeInPath }
}


/// A file's modification date and size from stat(2). FileManager.attributesOfItem also reads extended attributes,
/// which can hang for a long time on a folder kept in iCloud; stat does not.
enum FileInfo {
    static func modified(_ path: String) -> Date? {
        var s = stat()
        guard stat(path, &s) == 0 else { return nil }
        return Date(timeIntervalSince1970: TimeInterval(s.st_mtimespec.tv_sec) + TimeInterval(s.st_mtimespec.tv_nsec) / 1e9)
    }

    static func size(_ path: String) -> Int? {
        var s = stat()
        return stat(path, &s) == 0 ? Int(s.st_size) : nil
    }
}
