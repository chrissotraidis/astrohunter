import AppKit
import SwiftUI
import UserNotifications

// What a downloaded app needs on its first day (OPEN_LOOP O1 to O5): keeping the Mac awake while it works, saying when
// work is done, saying when a newer version is out, showing what it keeps on disk, and a way to report a problem.

/// Keeps the Mac from sleeping while a search, a timed session or second opinions run. The screen may still sleep.
@MainActor
enum Awake {
    private static var activity: NSObjectProtocol?

    static func set(_ working: Bool) {
        if working, activity == nil {
            activity = ProcessInfo.processInfo.beginActivity(options: [.userInitiated, .idleSystemSleepDisabled],
                                                             reason: "AstroHunter is working")
        } else if !working, let held = activity {
            ProcessInfo.processInfo.endActivity(held)
            activity = nil
        }
    }

    static var holding: Bool { activity != nil }
}

/// One notification when work a person waits for is done, and only when AstroHunter is not in front.
@MainActor
enum Notify {
    /// Asked once, the first time AstroHunter starts work, so the question comes with a reason.
    static func ask() {
        guard !UserDefaults.standard.bool(forKey: "notifyAsked") else { return }
        UserDefaults.standard.set(true, forKey: "notifyAsked")
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    static func say(_ title: String, _ body: String) {
        guard !NSApp.isActive else { return }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
    }
}

/// Whether a newer release is out, asked of GitHub at most once a day (or on demand from Settings). Supports
/// one-click download, signature verification, and install for signed GitHub `.dmg` releases (SAFE_LOOP S8).
@MainActor @Observable
final class Updates {
    struct Release: Equatable {
        let version: String
        let page: URL
        let dmg: URL?
        let note: String
    }

    static let shared = Updates()
    static let repository = "chrissotraidis/astrohunter"
    /// The newer version, release page, and verified `.dmg` asset URL when one is out.
    var newer: Release?
    var checking = false
    var installing = false
    var status: String?
    var problem: String?
    /// Quiet feedback shown in Settings › About after a manual "Check now".
    var checkedNote: String?

    static var current: String { Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0" }
    static var on: Bool { UserDefaults.standard.object(forKey: "checkUpdates") as? Bool ?? true }

    /// "v0.3.0" or "0.3" as numbers, so 0.10 comes after 0.9.
    nonisolated static func numbers(_ version: String) -> [Int] {
        version.trimmingCharacters(in: CharacterSet(charactersIn: "vV ")).split(separator: ".").map { Int($0.prefix { $0.isNumber }) ?? 0 }
    }

    nonisolated static func isNewer(_ latest: String, than current: String) -> Bool {
        let a = numbers(latest), b = numbers(current)
        for i in 0..<max(a.count, b.count) {
            let x = i < a.count ? a[i] : 0, y = i < b.count ? b[i] : 0
            if x != y { return x > y }
        }
        return false
    }

    /// Only accept HTTPS update downloads from GitHub's own release hosts.
    nonisolated static func allowedDownload(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https", let host = url.host?.lowercased() else { return false }
        return host == "github.com" || host == "objects.githubusercontent.com" || host == "release-assets.githubusercontent.com"
    }

    /// Parse a GitHub `/releases/latest` JSON payload into a Release, picking the signed `.dmg` asset if present.
    nonisolated static func parseRelease(_ info: [String: Any]) -> Release? {
        guard let tag = info["tag_name"] as? String,
              let page = (info["html_url"] as? String).flatMap(URL.init(string:)) else { return nil }
        let assets = info["assets"] as? [[String: Any]] ?? []
        let dmg = assets.first {
            let name = ($0["name"] as? String ?? "").lowercased()
            return name.hasPrefix("astrohunter-") && name.hasSuffix(".dmg")
        }.flatMap { ($0["browser_download_url"] as? String).flatMap(URL.init(string:)) }
            .flatMap { allowedDownload($0) ? $0 : nil }
        let body = (info["body"] as? String ?? "")
            .split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "#*- >").union(.whitespaces)) }
            .first { !$0.isEmpty } ?? ""
        return Release(version: tag, page: page, dmg: dmg, note: String(body.prefix(140)))
    }

    func check(force: Bool = false) async {
        let defaults = UserDefaults.standard
        // -fakeLatest 9.9.9 shows the line without a release, for checking it.
        if let fake = defaults.string(forKey: "fakeLatest"), let page = URL(string: "https://github.com/\(Self.repository)/releases") {
            newer = Self.isNewer(fake, than: Self.current) ? Release(version: fake, page: page, dmg: nil, note: "") : nil
            return
        }
        guard force || Self.on else { newer = nil; return }
        // A kept answer for a day unless checked on demand: one request a day, from one address, is all GitHub sees.
        if !force, let kept = defaults.string(forKey: "latestVersion"), let page = defaults.url(forKey: "latestPage"),
           Date().timeIntervalSince1970 - defaults.double(forKey: "latestChecked") < 86_400 {
            let dmg = defaults.url(forKey: "latestDMG").flatMap { Self.allowedDownload($0) ? $0 : nil }
            let note = defaults.string(forKey: "latestNote") ?? ""
            newer = Self.isNewer(kept, than: Self.current) ? Release(version: kept, page: page, dmg: dmg, note: note) : nil
            return
        }
        guard let url = URL(string: "https://api.github.com/repos/\(Self.repository)/releases/latest") else { return }
        checking = true
        if force { checkedNote = nil }
        defer { checking = false }
        var request = URLRequest(url: url, timeoutInterval: 10)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        // Offline, private or with no release yet: nothing is shown and nothing is kept, so it asks again next launch.
        guard let (data, reply) = try? await URLSession.shared.data(for: request), (reply as? HTTPURLResponse)?.statusCode == 200,
              let info = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let release = Self.parseRelease(info) else {
            if force { checkedNote = "Could not check GitHub right now." }
            return
        }
        defaults.set(release.version, forKey: "latestVersion")
        defaults.set(release.page, forKey: "latestPage")
        if let dmg = release.dmg { defaults.set(dmg, forKey: "latestDMG") } else { defaults.removeObject(forKey: "latestDMG") }
        defaults.set(release.note, forKey: "latestNote")
        defaults.set(Date().timeIntervalSince1970, forKey: "latestChecked")
        newer = Self.isNewer(release.version, than: Self.current) ? release : nil
        if force, newer == nil { checkedNote = "You have the latest version (\(Self.current))." }
    }

    /// Keep only safe version filename characters (`0-9`, `A-Z`, `a-z`, `.`, `_`, `-`) so a release tag can never traverse paths.
    nonisolated static func safeVersionFilename(_ version: String) -> String {
        let stripped = version.trimmingCharacters(in: CharacterSet(charactersIn: "vV "))
        let clean = String(stripped.filter { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "." || $0 == "-" || $0 == "_") })
        return clean.isEmpty || clean.contains("..") ? "update" : clean
    }

    nonisolated static func matchesRelease(team: String, currentTeam: String, identifier: String?,
                                           version: String?, release: String) -> Bool {
        guard !team.isEmpty, team == currentTeam, identifier == "com.chrissotraidis.astrohunter",
              let version, !version.isEmpty else { return false }
        return version == release.trimmingCharacters(in: CharacterSet(charactersIn: "vV "))
    }

    /// Download the latest signed `.dmg`, verify its code signature, and replace & relaunch when running from a
    /// writable matching-team app bundle; otherwise open the verified `.dmg` in Finder.
    func install() async {
        guard let release = newer, let dmgURL = release.dmg, Self.allowedDownload(dmgURL), !installing else { return }
        installing = true
        problem = nil
        let cleanVer = Self.safeVersionFilename(release.version)
        status = "Downloading AstroHunter \(cleanVer)…"
        defer { installing = false }
        let fm = FileManager.default
        let work = fm.temporaryDirectory.appendingPathComponent("astrohunter-update-\(UUID().uuidString)")
        var mountPath: String?
        defer {
            if let mounted = mountPath {
                Task.detached { _ = await Shell.run("/usr/bin/hdiutil", ["detach", mounted, "-quiet"]) }
            }
            try? fm.removeItem(at: work)
        }
        do {
            try fm.createDirectory(at: work, withIntermediateDirectories: true)
            let (downloaded, response) = try await URLSession.shared.download(from: dmgURL)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
                throw EngineError(message: "GitHub did not hand out the update file.")
            }
            if let finalURL = http.url, !Self.allowedDownload(finalURL) {
                try? fm.removeItem(at: downloaded)
                throw EngineError(message: "Update download redirected outside GitHub and was refused.")
            }
            let dmgFile = work.appendingPathComponent("AstroHunter-\(cleanVer).dmg")
            try? fm.removeItem(at: dmgFile)
            try fm.moveItem(at: downloaded, to: dmgFile)

            status = "Verifying signature…"
            let mountBase = work.appendingPathComponent("mount")
            try fm.createDirectory(at: mountBase, withIntermediateDirectories: true)
            let attach = await Shell.run("/usr/bin/hdiutil", ["attach", "-nobrowse", "-readonly", "-mountrandom", mountBase.path, dmgFile.path])
            guard attach.code == 0,
                  let mounted = attach.out.split(separator: "\n").compactMap({ line -> String? in
                      let cols = line.split(separator: "\t").map { $0.trimmingCharacters(in: .whitespaces) }
                      return cols.last(where: { $0.hasPrefix(mountBase.path) })
                  }).first else {
                throw EngineError(message: "Could not open the downloaded disk image.")
            }
            mountPath = mounted
            let mountedApp = URL(fileURLWithPath: mounted).appendingPathComponent("AstroHunter.app")
            guard fm.fileExists(atPath: mountedApp.path) else {
                throw EngineError(message: "The update disk image did not contain AstroHunter.app.")
            }
            let verify = await Shell.run("/usr/bin/codesign", ["--verify", "--deep", "--strict", mountedApp.path])
            guard verify.code == 0 else {
                throw EngineError(message: "Update failed signature verification and was discarded.")
            }

            let newTeam = await Self.teamID(of: mountedApp.path)
            let currentApp = Bundle.main.bundleURL
            let currentTeam = await Self.teamID(of: currentApp.path)
            let candidate = Bundle(url: mountedApp)
            guard Self.matchesRelease(team: newTeam, currentTeam: currentTeam, identifier: candidate?.bundleIdentifier,
                                      version: candidate?.infoDictionary?["CFBundleShortVersionString"] as? String,
                                      release: release.version) else {
                throw EngineError(message: "The update did not match AstroHunter’s signing team, app identifier or release version.")
            }
            let canReplace = currentApp.pathExtension == "app"
                && fm.isWritableFile(atPath: currentApp.deletingLastPathComponent().path)

            if canReplace {
                status = "Installing and relaunching…"
                let staged = currentApp.deletingLastPathComponent().appendingPathComponent(".AstroHunter-update-\(UUID().uuidString).app")
                let copy = await Shell.run("/usr/bin/ditto", [mountedApp.path, staged.path])
                _ = await Shell.run("/usr/bin/hdiutil", ["detach", mounted, "-quiet"])
                mountPath = nil
                guard copy.code == 0 else {
                    try? fm.removeItem(at: staged)
                    throw EngineError(message: "Could not stage the new version.")
                }
                let pid = ProcessInfo.processInfo.processIdentifier
                let backup = currentApp.deletingLastPathComponent().appendingPathComponent(".AstroHunter-old-\(UUID().uuidString).app")
                let script = """
                while kill -0 \(pid) 2>/dev/null; do sleep 0.2; done
                if mv "$1" "$3"; then
                  if mv "$2" "$1"; then
                    rm -rf "$3"
                    open -n "$1"
                  else
                    mv "$3" "$1"
                  fi
                fi
                """
                let swap = Process()
                swap.executableURL = URL(fileURLWithPath: "/bin/sh")
                swap.arguments = ["-c", script, "_", currentApp.path, staged.path, backup.path]
                try swap.run()
                NSApp.terminate(nil)
            } else {
                _ = await Shell.run("/usr/bin/hdiutil", ["detach", mounted, "-quiet"])
                mountPath = nil
                let downloads = fm.urls(for: .downloadsDirectory, in: .userDomainMask).first ?? work
                let dest = downloads.appendingPathComponent("AstroHunter-\(cleanVer).dmg")
                try fm.copyItem(at: dmgFile, to: dest)
                NSWorkspace.shared.open(dest)
                status = "Opened AstroHunter-\(cleanVer).dmg. Drag AstroHunter into Applications."
            }
        } catch {
            status = nil
            problem = error.localizedDescription
        }
    }

    private static func teamID(of appPath: String) async -> String {
        let info = await Shell.run("/usr/bin/codesign", ["-dvv", appPath])
        for line in info.out.split(separator: "\n") where line.hasPrefix("TeamIdentifier=") {
            let value = String(line.dropFirst("TeamIdentifier=".count)).trimmingCharacters(in: .whitespaces)
            return value == "not set" ? "" : value
        }
        return ""
    }
}

/// The quiet line that says a newer version is out, on Home and in Settings, with one-click verified update.
struct UpdateLine: View {
    private var updates = Updates.shared

    var body: some View {
        if let newer = updates.newer {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Image(systemName: "arrow.down.circle").foregroundStyle(Theme.tan)
                    Text("AstroHunter \(newer.version.trimmingCharacters(in: CharacterSet(charactersIn: "vV"))) is out. You have \(Updates.current).")
                        .foregroundStyle(Theme.dim)
                    if updates.installing {
                        TransitIndicator(size: 12)
                        if let status = updates.status { Text(status).foregroundStyle(Theme.dim) }
                    } else {
                        if newer.dmg != nil {
                            Button("Update now") { Task { await updates.install() } }
                                .buttonStyle(SecondaryButton())
                        }
                        Button("What is new") { NSWorkspace.shared.open(newer.page) }
                            .buttonStyle(.plain).foregroundStyle(Theme.tan).fontWeight(.semibold)
                    }
                }
                if let problem = updates.problem {
                    Text(problem).foregroundStyle(Theme.amber).fixedSize(horizontal: false, vertical: true)
                } else if let status = updates.status, !updates.installing {
                    Text(status).foregroundStyle(Theme.green).fixedSize(horizontal: false, vertical: true)
                }
            }
            .font(.system(size: 12.5 * Theme.scale))
        }
    }
}

/// What AstroHunter keeps on disk: the projects' folders, and the cache of downloads. A file linked from both (a project's
/// points are a link to the cache's copy) counts once, in the project.
struct DiskUse: Sendable {
    var projects: Int64 = 0, cache: Int64 = 0
    /// Downloaded points in the cache that no project holds: fetched again if a search needs them.
    var loose: Int64 = 0, looseFiles: [String] = []
    /// Each project's folder and what it takes, largest first.
    var byProject: [(path: String, bytes: Int64)] = []
    /// What the cache's folders take, by name: files, national, quicklook, points, and "other" for its catalogs.
    var kept: [String: Int64] = [:]

    nonisolated static var cacheFolder: String {
        ProcessInfo.processInfo.environment["ASTROHUNTER_CACHE"] ?? Paths.home + "/.cache/astrohunter"
    }

    nonisolated static func measure(_ projects: [String]) -> DiskUse {
        var out = DiskUse(), seen = Set<String>()
        func walk(_ root: String, _ add: (Int64) -> Void) {
            guard let items = FileManager.default.enumerator(atPath: root) else { return }
            for case let item as String in items {
                var s = stat()
                guard lstat(root + "/" + item, &s) == 0, (s.st_mode & S_IFMT) == S_IFREG,
                      seen.insert("\(s.st_dev):\(s.st_ino)").inserted else { continue }
                add(Int64(s.st_blocks) * 512)
            }
        }
        for root in projects {
            var size: Int64 = 0
            walk(root) { size += $0 }
            out.projects += size
            out.byProject.append((root, size))
        }
        out.byProject.sort { $0.bytes > $1.bytes }
        for name in (try? FileManager.default.contentsOfDirectory(atPath: cacheFolder)) ?? [] {
            var isFolder: ObjCBool = false
            FileManager.default.fileExists(atPath: cacheFolder + "/" + name, isDirectory: &isFolder)
            if isFolder.boolValue {
                walk(cacheFolder + "/" + name) { out.kept[name, default: 0] += $0; out.cache += $0 }
            } else {
                var s = stat()
                guard lstat(cacheFolder + "/" + name, &s) == 0 else { continue }
                out.kept["other", default: 0] += Int64(s.st_blocks) * 512
                out.cache += Int64(s.st_blocks) * 512
            }
        }
        // Small folders of lists count with the catalogs.
        for name in out.kept.keys where !["files", "national", "quicklook", "points", "other"].contains(name) {
            out.kept["other", default: 0] += out.kept.removeValue(forKey: name) ?? 0
        }
        let points = cacheFolder + "/points"
        for name in (try? FileManager.default.contentsOfDirectory(atPath: points)) ?? [] where name.hasSuffix(".npz") {
            var s = stat()
            guard stat(points + "/" + name, &s) == 0, s.st_nlink == 1 else { continue }
            out.loose += Int64(s.st_blocks) * 512
            out.looseFiles.append(points + "/" + name)
        }
        return out
    }

    /// Remove the cache's points no project holds, with the note each has beside it. Nothing a project holds is touched:
    /// a project's points are a second link to the same file, so their count of links is above one.
    nonisolated static func free(_ files: [String]) -> Int64 {
        var freed: Int64 = 0
        for file in files {
            var s = stat()
            guard stat(file, &s) == 0, s.st_nlink == 1, file.hasPrefix(cacheFolder + "/points/") else { continue }
            if (try? FileManager.default.removeItem(atPath: file)) != nil {
                freed += Int64(s.st_blocks) * 512
                try? FileManager.default.removeItem(atPath: String(file.dropLast(4)) + ".json")
            }
        }
        return freed
    }

    /// Empty one of the cache's folders of downloads: files, national or quicklook. Each is fetched again when needed.
    nonisolated static func clear(_ folder: String) -> Int64 {
        guard ["files", "national", "quicklook"].contains(folder) else { return 0 }
        let root = cacheFolder + "/" + folder
        var freed: Int64 = 0
        for name in (try? FileManager.default.contentsOfDirectory(atPath: root)) ?? [] {
            var size: Int64 = 0
            if let items = FileManager.default.enumerator(atPath: root + "/" + name) {
                for case let item as String in items {
                    var s = stat()
                    if lstat(root + "/" + name + "/" + item, &s) == 0, (s.st_mode & S_IFMT) == S_IFREG { size += Int64(s.st_blocks) * 512 }
                }
            }
            var s = stat()
            if lstat(root + "/" + name, &s) == 0, (s.st_mode & S_IFMT) == S_IFREG { size += Int64(s.st_blocks) * 512 }
            if (try? FileManager.default.removeItem(atPath: root + "/" + name)) != nil { freed += size }
        }
        return freed
    }

    nonisolated static func words(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }
}

/// A new GitHub issue, filled in with what helps and nothing private. The person reads it and sends it.
enum ProblemReport {
    /// Coordinates and the home folder are taken out of anything put in a report.
    nonisolated static func clean(_ text: String) -> String {
        text.replacingOccurrences(of: #"-?\d{1,3}\.\d{4,}"#, with: "[removed]", options: .regularExpression)
            .replacingOccurrences(of: Paths.home, with: "~")
    }

    @MainActor
    static func draft(app: AppState) -> URL? {
        let os = ProcessInfo.processInfo.operatingSystemVersion
        // The issue URL leaves the Mac when it opens. Never interpolate logs, model names or errors.
        func version(_ raw: String) -> String {
            if raw.isEmpty { return "not found" }
            guard let match = raw.wholeMatch(of: #/(?:codex-cli )?([0-9]{1,5}(?:\.[0-9]{1,5}){0,3})(?: \(Claude Code\))?/#) else {
                return "unknown"
            }
            return String(match.1)
        }
        let details = [
            "AstroHunter \(version(Updates.current)) (\(version(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?")))",
            "macOS \(os.majorVersion).\(os.minorVersion).\(os.patchVersion)",
            "Codex \(version(app.setup.codexVersion))",
            "Claude Code \(version(app.setup.claudeVersion))",
            "Local tools ready: \(app.engine.directToolsReady ? "yes" : "no")",
            "Engine reported an error: \(app.engine.problem == nil ? "no" : "yes")",
        ]
        let body = "**What happened**\n\nSay what you did, what you expected, and what you saw. Leave out keys and personal details.\n\n**Details**\n\n"
            + "~~~\n" + clean(details.joined(separator: "\n")) + "\n~~~\n"
        var parts = URLComponents(string: "https://github.com/\(Updates.repository)/issues/new")
        parts?.queryItems = [URLQueryItem(name: "title", value: ""), URLQueryItem(name: "body", value: body)]
        return parts?.url
    }

    @MainActor
    static func open(app: AppState) {
        if let url = draft(app: app) { NSWorkspace.shared.open(url) }
    }
}
