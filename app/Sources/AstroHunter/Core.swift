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
    /// The seafloor from sonar, the same in every look.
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
    static func run(_ exe: String, _ args: [String], env: [String: String]? = nil, in folder: String? = nil, input: String? = nil) async -> (code: Int32, out: String) {
        await withCheckedContinuation { done in
            DispatchQueue.global().async {
                let p = Process()
                p.executableURL = URL(fileURLWithPath: exe)
                p.arguments = args
                if let env { p.environment = env }
                if let folder { p.currentDirectoryURL = URL(fileURLWithPath: folder) }
                let pipe = Pipe()
                p.standardOutput = pipe
                p.standardError = pipe
                let feed = input.map { _ in Pipe() }
                if let feed { p.standardInput = feed }
                do { try p.run() } catch {
                    done.resume(returning: (-1, error.localizedDescription))
                    return
                }
                if let feed, let input {
                    feed.fileHandleForWriting.write(Data(input.utf8))
                    try? feed.fileHandleForWriting.close()
                }
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                p.waitUntilExit()
                done.resume(returning: (p.terminationStatus, String(decoding: data, as: UTF8.self)))
            }
        }
    }
}

/// Free keys and tokens that some open data services ask for. They sit in one file only this person can read, where
/// the tools look for them (src/astrohunter/national.py, access_key).
enum Keys {
    static var file: URL { Paths.support.appendingPathComponent("keys.json") }

    static func read(_ name: String) -> String {
        guard let data = try? Data(contentsOf: file), let all = try? JSONSerialization.jsonObject(with: data) as? [String: String] else { return "" }
        return all[name] ?? ""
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
    /// to that service and nowhere else. Denmark's token is tried on a question about its ground model, which the
    /// service answers only for a known token; OpenAlex refuses an unknown key outright.
    static func accepted(_ name: String, _ key: String) async -> Bool? {
        var request: URLRequest
        switch name {
        case "dataforsyningen":
            var parts = URLComponents(string: "https://api.dataforsyningen.dk/dhm_wcs_DAF")
            parts?.queryItems = [URLQueryItem(name: "service", value: "WCS"), URLQueryItem(name: "version", value: "1.0.0"),
                                 URLQueryItem(name: "request", value: "DescribeCoverage"), URLQueryItem(name: "coverage", value: "dhm_terraen"),
                                 URLQueryItem(name: "token", value: key)]
            guard let url = parts?.url else { return nil }
            request = URLRequest(url: url)
        case "openalex":
            guard let url = URL(string: "https://api.openalex.org/works?per-page=1&select=id") else { return nil }
            request = URLRequest(url: url)
            request.setValue("Bearer " + key, forHTTPHeaderField: "Authorization")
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

    /// Set up the engine's folder before it starts. The sign-in is shared with Codex through a link to ~/.codex/auth.json,
    /// so signing in once (codex login) is enough and a refreshed sign-in serves both. From ~/.codex/config.toml it takes
    /// only how models are reached (the base URL, the model list, providers and profiles) and the plugins the person
    /// installed, not Codex's own projects, hooks or tool servers. Run at every launch, so a change to the router carries over.
    static func prepareCodexHome() {
        let fm = FileManager.default
        let codex = homeURL.appendingPathComponent(".codex")
        let home = codexHome
        for name in ["auth.json", "plugins"] {
            let source = codex.appendingPathComponent(name), link = home.appendingPathComponent(name)
            let present = (try? fm.attributesOfItem(atPath: link.path)) != nil || (try? fm.destinationOfSymbolicLink(atPath: link.path)) != nil
            if fm.fileExists(atPath: source.path), !present { try? fm.createSymbolicLink(at: link, withDestinationURL: source) }
        }
        guard let text = try? String(contentsOf: codex.appendingPathComponent("config.toml"), encoding: .utf8) else { return }
        let keep = ["model_providers", "profiles", "shell_environment_policy", "features", "plugins", "marketplaces"]
        var out = ["# Written by AstroHunter at each launch from ~/.codex/config.toml: how models are reached, and installed plugins.", ""]
        var table: String? = nil
        for line in text.components(separatedBy: "\n") {
            let t = line.trimmingCharacters(in: .whitespaces)
            if t.hasPrefix("["), t.hasSuffix("]") {
                table = t.trimmingCharacters(in: CharacterSet(charactersIn: "[] ")).replacingOccurrences(of: "\"", with: "")
            }
            if let table {
                if keep.contains(where: { table == $0 || table.hasPrefix($0 + ".") }) { out.append(line) }
            } else if !(t.hasPrefix("notify") || t.hasPrefix("model ") || t.hasPrefix("model=")) {
                // The top of the file: the base URL and the model list; AstroHunter chooses the model itself.
                out.append(anchored(line, in: codex))
            }
        }
        let written = out.joined(separator: "\n") + "\n"
        let target = home.appendingPathComponent("config.toml")
        if (try? String(contentsOf: target, encoding: .utf8)) != written { try? written.write(to: target, atomically: true, encoding: .utf8) }
    }

    /// A file named relative to ~/.codex (OpenCodex writes `model_catalog_json = "opencodex-catalog.json"`) would be
    /// looked for in AstroHunter's own Codex folder, where it is missing, and the engine stops. Such a path is written in full.
    static func anchored(_ line: String, in codex: URL) -> String {
        let parts = line.split(separator: "=", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
        guard parts.count == 2, parts[0].hasSuffix("_json") || parts[0].hasSuffix("_file"),
              parts[1].hasPrefix("\""), parts[1].hasSuffix("\""), parts[1].count > 2 else { return line }
        let path = String(parts[1].dropFirst().dropLast())
        guard !path.hasPrefix("/"), !path.hasPrefix("~") else { return line }
        return "\(parts[0]) = \"\(codex.appendingPathComponent(path).path)\""
    }

    /// Folders that macOS keeps in iCloud when Desktop and Documents sync is on. Files there go offline, and every read
    /// of one waits for a download, so AstroHunter offers to move projects out of them.
    static var cloudFolders: [String] {
        var out: [String] = []
        if FileManager.default.fileExists(atPath: home + "/Library/Mobile Documents/com~apple~CloudDocs/Documents") {
            out += [home + "/Documents", home + "/Desktop", home + "/Library/Mobile Documents"]
        }
        if let test = UserDefaults.standard.string(forKey: "cloudFolderForTest") { out.append(test) }
        return out
    }

    static func inCloud(_ path: String) -> Bool { cloudFolders.contains { path == $0 || path.hasPrefix($0 + "/") } }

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

    /// Google's models, through any route, no longer run through the router on this Mac, so AstroHunter never offers them.
    static func unsupported(_ id: String) -> Bool {
        let id = id.lowercased()
        return ["google", "gemini", "antigravity"].contains { id.contains($0) }
    }

    /// The second opinion, in the order AstroHunter tries them: each from a different maker than the GPT models that
    /// run searches, and each checked on a lidar tile through the router on 2026-11-21.
    /// Second opinions by default: Claude Sonnet through OpenCodex when it is offered, a different maker from the agent's,
    /// as Chris chose on 5 December 2026; otherwise GPT-6 Luna on the ChatGPT account (through OpenCodex's "primary", or
    /// the engine's own list), the lowest-cost model there that reads images. GLM and Kimi are not asked on their own: a
    /// fall-through to them used up other accounts without saying so.
    static let secondOpinionOrder = ["anthropic/claude-sonnet-5-5", "anthropic2/claude-sonnet-5-5", "primary/gpt-6-luna", "gpt-6-luna"]

    /// Claude models asked through Claude Code, on the person's own Claude plan, for second opinions only: the agent runs
    /// through Codex (EASE_LOOP E5). Sonnet found 19 of 24 published features on the known views; Haiku 9.
    static let claudeCode = [
        ModelInfo(id: "claude-code/claude-sonnet", name: "Claude Sonnet, through Claude Code", readsImages: true, hearsAudio: false,
                  isDefault: false, efforts: [], defaultEffort: nil),
        ModelInfo(id: "claude-code/claude-haiku", name: "Claude Haiku, through Claude Code", readsImages: true, hearsAudio: false,
                  isDefault: false, efforts: [], defaultEffort: nil),
    ]
    static func viaClaudeCode(_ id: String) -> Bool { id.hasPrefix("claude-code/") }

    /// Who makes a model, from its id: "anthropic/claude-sonnet-5-5" and "primary/gpt-6-luna" give "claude" and "gpt".
    static func maker(_ id: String) -> String {
        (id.split(separator: "/").last.map(String.init) ?? id).split(separator: "-").first.map { $0.lowercased() } ?? id
    }
}

struct ProjectRef: Identifiable, Codable, Hashable {
    var path: String
    var name: String
    var id: String { path }
}

struct Terrain: Identifiable {
    let id: String
    let dataset: String
    let areaKm2: Double
    let groundPerM2: Double
    var res = 0.5
    /// The corner and far corner of the terrain in its own metres, and the coordinate system they are in.
    var box: [Double] = []
    var epsg = 0
    var source = ""
    var collected = ""
    var file = ""
    var points: String?
    /// The area of the project this ground belongs to, when the agent named it (such as "Perry A1").
    var area: String?
    /// Its box in degrees: west, south, east, north. Empty for ground fetched before areas were kept.
    var lonlat: [Double] = []

    /// The survey's name, without the "usgs:" or "own:" in front.
    var name: String { dataset.split(separator: ":", maxSplits: 1).last.map(String.init) ?? dataset }
    var isOwn: Bool { dataset.hasPrefix("own:") }
}

struct Tile: Identifiable {
    let id: String
    let terrain: String
    let row: Int, col: Int, rows: Int, cols: Int
    let status: String
    let verdict: String?
    let note: String?
    let model: String?

    var short: String { id.split(separator: "-").last.map(String.init) ?? id }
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

/// One of the person's own points, from a CSV: its name and where it sits on its tile. Off the ground, it has no tile.
struct OwnPoint: Identifiable, Sendable {
    let id: Int
    let name: String
    let tile: String?
    let x: Double, y: Double
}

struct Candidate: Identifiable {
    let id: String
    let name: String
    let status: String
    let flagged: String
    let flaggedBy: String
    let tile: String
    let evidence: [String]
    let checks: JSON
    let sources: [Source]
    let decisions: [String]
    let folder: String
    /// The agent's suggested decision and its reason, if it left one.
    var suggestion: (status: String, reason: String, by: String)?
    /// A measured rise a person asked to decide, though it would be kept on the map.
    var raised = false
    /// A measured rise kept on the map rather than put to a person (ProjectStore.layer).
    var inLayer = false
    var x = 0.5, y = 0.5
    /// What happened to a lead after it was marked worth reporting: sent, answered, visited (OPEN_LOOP O9).
    var progress: [(date: String, step: String, by: String, note: String)] = []
    static let progressWords = ["sent": "Sent to the records office", "answered_known": "Answered: already on their record",
                                "answered_new": "Answered: recorded by them as new", "visited": "Visited"]

    /// The find's tile with it ringed: a JPEG for new finds, a PNG in projects from before.
    var relief: String {
        let jpg = "\(folder)/img/\(id)-relief.jpg", png = "\(folder)/img/\(id)-relief.png"
        if FileManager.default.fileExists(atPath: jpg) { return jpg }
        if tile.isEmpty || FileManager.default.fileExists(atPath: png) { return png }
        // A find not checked yet has no relief of its own (Decide showed "None yet" for thousands of measured rises);
        // its tile's picture, drawn when the ground was cut, is the same whole tile.
        let whole = (folder as NSString).deletingLastPathComponent + "/data/tiles/\(tile)-composite.png"
        return FileManager.default.fileExists(atPath: whole) ? whole : png
    }
    var section: String { "\(folder)/img/\(id)-section.png" }
    /// The same slice north to south (check_finds cuts both).
    var sectionNS: String { "\(folder)/img/\(id)-section-ns.png" }
    var file: String { "\(folder)/\(id).md" }

    static let labels: [String: String] = [
        "flagged": "Not yet checked",
        "ground_confirmed": "In the ground",
        "modern": "Modern feature",
        "natural": "Natural feature",
        "already_published": "Already published",
        "no_match_in_sources_read": "No match in the sources read",
        "reported": "Reported to the heritage authority",
    ]
    /// A flag with its section and its modern-features check on record is waiting for the person, not for more checks.
    var statusLabel: String {
        if waiting, let s = likely, let label = Self.labels[s.status] { return "Suggested: " + label.lowercased() }
        if status == "flagged", checks["section"] != nil, checks["modern"] != nil { return "Needs your decision" }
        return Self.labels[status] ?? status
    }

    /// One height, named for what it measures, as ledger.height_words says it: from the shape check, or from the slice
    /// (above the line between its ends) only when there is no shape check.
    static func heightWords(_ checks: JSON) -> String {
        let shape = checks["shape"] as? JSON ?? [:], sec = checks["section"] as? JSON ?? [:]
        func num(_ v: Any?) -> Double? { (v as? Double) ?? (v as? Int).map(Double.init) }
        if let rise = num(shape["rise_m"]) {
            if let sink = num(shape["sink_m"]), sink > max(0.2, rise) { return "\(sink.formatted()) m below the ground around it" }
            return "rises \(rise.formatted()) m above the ground around it"
        }
        if let h = num(sec["feature_height_m"]) { return "\(h.formatted()) m above the line between the slice's ends" }
        return "height not measured"
    }

    /// Still waiting for a person's decision.
    var waiting: Bool { status == "flagged" || status == "ground_confirmed" }

    /// What likely and group come to, worked out once when the project is read: in a large project they are asked
    /// tens of thousands of times a redraw, and likely searches the sources' words.
    private var settled: (likely: (status: String, reason: String, by: String)?, group: Group, agreement: Int)?
    mutating func settle() {
        settled = nil
        let l = findLikely()
        settled = (l, findGroup(l), countAgreement())
    }

    /// What the find probably is: the agent's suggestion, or else a read source whose finding names it, or the map check.
    var likely: (status: String, reason: String, by: String)? { settled.map(\.likely) ?? findLikely() }

    private func findLikely() -> (status: String, reason: String, by: String)? {
        if let s = suggestion { return s }
        if let named = sources.first(where: { $0.status == "read" && $0.finding.range(of: "\\b\(id)\\b", options: .regularExpression) != nil }) {
            return ("already_published", named.title, "the sources on its record")
        }
        if (checks["modern"] as? JSON)?["likely_modern"] as? Bool == true, sources.allSatisfy({ $0.status != "read" }),
           let summary = (checks["modern"] as? JSON)?["summary"] as? String,
           !summary.contains("historic places mapped") {
            // Roads and buildings beside a mapped historic place say nothing either way, so the map alone suggests nothing there.
            return ("modern", summary, "the map check")
        }
        return nil
    }

    /// Where the Records list puts a find: by what it probably is, so the obvious ones can be confirmed together.
    enum Group: Int, CaseIterable {
        case closer, lookAgain, open, published, notAncient, layer, decided
        var title: String {
            ["Worth a closer look", "Look again", "No suggestion yet", "Already published", "Modern or natural",
             "Kept on the map", "Decided"][rawValue]
        }
        /// Groups whose suggestions are routine enough to agree with in one step. A lead is always decided alone.
        var confirmable: Bool { self == .published || self == .notAncient }
    }

    /// How many of three independent checks point to something built: the shape check (a coherent, round rise, or a
    /// hollow with nothing against it), a model's eye (the agent or the bulk look marked it and the agent does not call
    /// it natural or modern) and the second model. A ranks for three, B for two, C for one or none. It orders finds;
    /// it never decides which ones wait for a person.
    var agreement: Int { settled?.agreement ?? countAgreement() }

    private func countAgreement() -> Int {
        let hints = ((checks["shape"] as? JSON)?["hints"] as? [String]) ?? []
        let shapeSays = hints == ["a coherent, round rise"] || (hints.count == 1 && hints[0].hasPrefix("a hollow"))
        let eyeSays = !flaggedBy.hasPrefix("measured") && !["natural", "modern"].contains(likely?.status ?? "")
        return [shapeSays, eyeSays, secondSaysBuilt == true].filter { $0 }.count
    }
    var rank: String { agreement >= 3 ? "A" : agreement == 2 ? "B" : "C" }

    /// Whether the second model called it built (nil when there is no second opinion yet).
    var secondSaysBuilt: Bool? { (checks["second_look"] as? JSON)?["agrees"] as? Bool }

    /// Leads first, then the finds where the agent and the second model disagree, then the routine ones. A find the agent
    /// calls natural that the second model calls built is a disagreement; a modern find is built, so "built" agrees with it.
    var group: Group { settled?.group ?? findGroup(likely) }

    private func findGroup(_ likely: (status: String, reason: String, by: String)?) -> Group {
        guard waiting else { return .decided }
        if inLayer { return .layer }
        switch likely?.status {
        case "already_published": return .published
        case "natural": return secondSaysBuilt == true ? .lookAgain : .notAncient
        case "modern": return .notAncient
        case "no_match_in_sources_read": return .closer
        default: return .open
        }
    }

    var statusColor: Color {
        switch status {
        case "flagged": return Theme.amber
        case "ground_confirmed", "no_match_in_sources_read", "reported": return Theme.accent
        case "already_published": return Theme.tan
        default: return Theme.faint
        }
    }

    var flaggedOn: String {
        let parse = DateFormatter()
        parse.dateFormat = "yyyy-MM-dd"
        guard let date = parse.date(from: flagged) else { return flagged }
        return date.formatted(date: .abbreviated, time: .omitted)
    }
}

struct RunStatus {
    var tiles = 0, unscreened = 0, screened = 0, unreadable = 0
    var candidates = 0
    var controls = 0, controlsFound = 0
    var needsPerson: [String] = []

    var readable: Int { tiles - unreadable }
    var progress: Double { readable > 0 ? Double(screened) / Double(readable) : 0 }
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

/// An open lidar survey from a public catalog.
struct Survey: Identifiable, Hashable {
    let id: String
    let title: String
    let collected: String
    let why: String
    let url: String
    let box: [Double]
    /// A small area inside the survey that is known to hold ground data.
    let start: [Double]
}

/// A tool server the person added to AstroHunter.
struct ToolServer: Identifiable, Codable, Hashable {
    var name: String
    var command: String
    var id: String { name }
    var key: String { name.lowercased().map { $0.isLetter || $0.isNumber ? String($0) : "_" }.joined() }
}

/// A place to begin: a known site to learn on, or an area where searching is still useful.
struct StartingPoint: Identifiable, Hashable {
    enum Kind { case learn, search, own, chat }
    let id: String
    let kind: Kind
    let title: String
    let place: String
    let about: String
    let source: String
    let name: String
    let question: String
    let box: [String]
    var dataset: String? = nil
    /// Where the New project map opens when no area is set yet, as latitude, longitude and span in degrees.
    var look: [Double]? = nil
    /// A place name to look up when the New project page opens, for a project started from typed text.
    var search: String? = nil
    /// The general chat this project is made from. It moves into the project once the project exists.
    var chat: String? = nil
    /// Why this area, as the chat settled it.
    var whyHere: String? = nil
    /// What the chat read and ruled out, and the chat itself in plain words: the project's first records.
    var sources: [String] = []
    var ruledOut: [String] = []
    var conversation: String? = nil
    /// Make the project in the person's GitHub folder rather than ~/AstroHunter. Only ever set because they asked.
    var inGitHub = false
    /// Run the whole search once the project is made, because the person asked for a search.
    var searchNow = false

    var centre: (lat: Double, lon: Double)? {
        let n = box.compactMap(Double.init)
        return n.count == 4 ? ((n[1] + n[3]) / 2, (n[0] + n[2]) / 2) : nil
    }
}

/// A project the agent offered from a general chat (suggest_project): what the New project page is filled in with.
struct ProjectOffer {
    var name: String
    var question: String
    var purpose = ""
    var feasibility = ""
    var whyHere = ""
    var place = ""
    var box: [Double]? = nil
    var sources: [String] = []
    var ruledOut: [String] = []
    var inGitHub = false
    var folder = ""
    var searchNow = false

    init(name: String, question: String) {
        self.name = name
        self.question = question
    }

    /// From the tool's reply.
    init?(reply: String?) {
        guard let data = reply?.data(using: .utf8), let info = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              info["offered"] as? Bool == true, let name = info["name"] as? String, let question = info["question"] as? String else { return nil }
        self.name = name
        self.question = question
        purpose = info["purpose"] as? String ?? ""
        feasibility = info["feasibility"] as? String ?? ""
        whyHere = info["why_here"] as? String ?? ""
        place = info["place"] as? String ?? ""
        box = (info["box"] as? [Any])?.compactMap { ($0 as? NSNumber)?.doubleValue }
        if box?.count != 4 { box = nil }
        sources = info["sources"] as? [String] ?? []
        ruledOut = info["ruled_out"] as? [String] ?? []
        inGitHub = info["work_in_github"] as? Bool ?? false
        folder = info["folder"] as? String ?? ""
        searchNow = info["search_now"] as? Bool ?? false
    }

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

    /// A square cut from a picture around a point given as fractions (0,0 top left), its side a fraction of the width.
    /// Kept inside the picture, so a find near an edge sits off centre rather than beside an empty band.
    static func crop(_ path: String, x: Double, y: Double, side: Double) -> NSImage? {
        let stamp = FileInfo.modified(path)?.timeIntervalSince1970 ?? 0
        let key = "\(path)#\(stamp)#\(x),\(y),\(side)" as NSString
        if let hit = cache.object(forKey: key) { return hit }
        guard let whole = load(path), let cg = whole.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        let w = Double(cg.width), h = Double(cg.height), s = min(max(side, 0.02), 1) * w
        let left = min(max(x * w - s / 2, 0), max(w - s, 0)), top = min(max(y * h - s / 2, 0), max(h - s, 0))
        guard let part = cg.cropping(to: CGRect(x: left, y: top, width: min(s, w), height: min(s, h))) else { return nil }
        let img = NSImage(cgImage: part, size: NSSize(width: part.width, height: part.height))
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
