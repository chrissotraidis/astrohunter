import AppKit

/// The projects this app knows about, and the sources of the one that is open.
@MainActor
final class ProjectStore: ObservableObject {
    @Published var projects: [ProjectRef] = []
    @Published var current: ProjectRef?
    /// Every source the open project lists: the papers and pages logged, and the catalogues its checks searched.
    private(set) var allSources: [Source] = []

    private var signature = ""
    private var timer: Timer?

    nonisolated static func identity(_ path: String) -> String {
        URL(fileURLWithPath: path).resolvingSymlinksInPath().standardizedFileURL.path
    }

    func project(at path: String) -> ProjectRef? {
        if let match = projects.first(where: { $0.path == path }) { return match }
        let key = Self.identity(path)
        return projects.first { Self.identity($0.path) == key }
    }

    init() {
        if let data = UserDefaults.standard.data(forKey: "projects"),
           let saved = try? JSONDecoder().decode([ProjectRef].self, from: data) {
            // A project can be renamed while the app is closed (the tools' name_project), so names are read again at launch.
            var seen = Set<String>()
            projects = saved.filter { FileManager.default.fileExists(atPath: $0.path + "/PROJECT.md") && seen.insert(Self.identity($0.path)).inserted }
                .map { ProjectRef(path: $0.path, name: Self.savedName(of: $0.path) ?? $0.name) }
            for i in projects.indices { projects[i].name = listed(projects[i].name, for: projects[i].path, among: projects[..<i]) }
        }
        if let last = UserDefaults.standard.string(forKey: "currentProject") {
            current = project(at: last)
        }
        var ticks = 0
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            ticks += 1
            let look = ticks % 5 == 0
            Task { @MainActor in
                self?.reloadIfChanged()
                // Every ten seconds, any project another harness has made since.
                if look { self?.adoptNew() }
            }
        }
        reloadIfChanged()
        adoptNew()
        // Projects made outside the app (from Claude Code, or the tools in another harness) are listed when it comes forward.
        NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.adoptNew() }
        }
    }

    /// List the projects in the projects folder that the list does not have yet: those made outside the app, by Claude
    /// Code or the tools in another harness. A project the person removed from the list stays off it.
    func adoptNew() {
        let home = Paths.projectsHome.path
        // Never enumerate the user's home folder itself (would touch Desktop, Documents, Music, etc.).
        if URL(fileURLWithPath: home).standardizedFileURL.path == URL(fileURLWithPath: Paths.home).standardizedFileURL.path { return }
        let removed = Set((UserDefaults.standard.stringArray(forKey: "removedProjects") ?? []).map(Self.identity))
        // Only folders made since this was added: before, a project taken off the list was not remembered, and it
        // should not come back.
        let since = UserDefaults.standard.object(forKey: "adoptSince") as? Date ?? {
            UserDefaults.standard.set(Date(), forKey: "adoptSince")
            return Date()
        }()
        let fm = FileManager.default
        for name in ((try? fm.contentsOfDirectory(atPath: home)) ?? []).sorted() where !name.hasPrefix(".") {
            let path = home + "/" + name
            guard !projects.contains(where: { $0.path == path }),
                  fm.fileExists(atPath: path + "/PROJECT.md"), fm.fileExists(atPath: path + "/private/state/project.json"),
                  let made = (try? fm.attributesOfItem(atPath: path + "/PROJECT.md"))?[.creationDate] as? Date, made > since, !removed.contains(Self.identity(path)) else { continue }
            register(path: path)
        }
    }

    /// Add a project folder to the list without opening it.
    func register(path: String) {
        guard FileManager.default.fileExists(atPath: path + "/PROJECT.md"), project(at: path) == nil else { return }
        // Opened on purpose, so it is no longer one the person removed.
        UserDefaults.standard.set((UserDefaults.standard.stringArray(forKey: "removedProjects") ?? []).filter { Self.identity($0) != Self.identity(path) }, forKey: "removedProjects")
        let state = json(path + "/private/state/project.json") as? JSON
        // A project someone shared has no private state, so its name comes from the heading of PROJECT.md.
        let heading = (try? String(contentsOfFile: path + "/PROJECT.md", encoding: .utf8))?.split(separator: "\n").first
            .flatMap { $0.hasPrefix("# ") ? String($0.dropFirst(2)).trimmingCharacters(in: .whitespaces) : nil }
        let name = state?["name"] as? String ?? heading ?? URL(fileURLWithPath: path).lastPathComponent
        projects.append(ProjectRef(path: path, name: listed(name, for: path, among: projects[...])))
        if let data = try? JSONEncoder().encode(projects) { UserDefaults.standard.set(data, forKey: "projects") }
    }

    /// The name a project is listed under: its own, or numbered like a chat when another project in the list
    /// already has it (Find something can search the same region twice). Only the list changes; the project's files keep their name.
    private func listed(_ name: String, for path: String, among others: ArraySlice<ProjectRef>) -> String {
        let taken = Set(others.lazy.filter { $0.path != path }.map(\.name))
        guard taken.contains(name) else { return name }
        var n = 2
        while taken.contains("\(name) \(n)") { n += 1 }
        return "\(name) \(n)"
    }

    /// Projects kept in an iCloud folder, whose files can go offline.
    var cloudProjects: [ProjectRef] { projects.filter { Paths.inCloud($0.path) } }
    /// While projects move out of iCloud: which one, of how many. Nil when nothing is moving.
    @Published var moving: (done: Int, of: Int, name: String)?
    @Published var moveProblem: String?

    /// Copy each project kept in iCloud to this Mac, check the copy, then put the original in the Trash.
    /// The copy is made by ditto, which waits for iCloud to download each offline file; that can take minutes.
    func moveOutOfCloud() async {
        let todo = cloudProjects
        guard moving == nil, !todo.isEmpty else { return }
        let home = Paths.localProjectsHome
        try? FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        moveProblem = nil
        for (i, ref) in todo.enumerated() {
            moving = (i, todo.count, ref.name)
            let name = URL(fileURLWithPath: ref.path).lastPathComponent
            var target = home.appendingPathComponent(name).path
            var n = 2
            while FileManager.default.fileExists(atPath: target) { target = home.appendingPathComponent("\(name)-\(n)").path; n += 1 }
            let copy = await Shell.run("/usr/bin/ditto", [ref.path, target])
            let same = await Task.detached { Self.sameFiles(ref.path, target) }.value
            guard copy.code == 0, same else {
                moveProblem = "\(ref.name) could not be copied, so it was left where it is. " + String(copy.out.prefix(200))
                continue
            }
            try? FileManager.default.trashItem(at: URL(fileURLWithPath: ref.path), resultingItemURL: nil)
            if let at = projects.firstIndex(of: ref) { projects[at].path = target }
            if current == ref { current = ProjectRef(path: target, name: ref.name); UserDefaults.standard.set(target, forKey: "currentProject") }
            if let data = try? JSONEncoder().encode(projects) { UserDefaults.standard.set(data, forKey: "projects") }
        }
        if !Paths.inCloud(home.path) { UserDefaults.standard.set(home.path, forKey: "projectsHome") }
        moving = nil
        signature = ""
        reloadIfChanged()
    }

    /// Whether two folders hold the same files at the same sizes.
    nonisolated static func sameFiles(_ a: String, _ b: String) -> Bool {
        func list(_ root: String) -> [String: Int] {
            var out: [String: Int] = [:]
            let url = URL(fileURLWithPath: root)
            guard let walk = FileManager.default.enumerator(at: url, includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey]) else { return out }
            for case let file as URL in walk {
                guard let v = try? file.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey]), v.isRegularFile == true else { continue }
                out[String(file.path.dropFirst(url.path.count))] = v.fileSize ?? 0
            }
            return out
        }
        let (x, y) = (list(a), list(b))
        return !x.isEmpty && x == y
    }

    /// Leave the open project, back to the general chat.
    func close() {
        current = nil
        UserDefaults.standard.removeObject(forKey: "currentProject")
        signature = ""
        reloadIfChanged()
    }

    func remove(_ ref: ProjectRef) {
        projects.removeAll { $0 == ref }
        UserDefaults.standard.set((UserDefaults.standard.stringArray(forKey: "removedProjects") ?? []) + [ref.path], forKey: "removedProjects")
        if let data = try? JSONEncoder().encode(projects) { UserDefaults.standard.set(data, forKey: "projects") }
        if current == ref { close() }
    }

    func open(_ ref: ProjectRef) {
        current = ref
        UserDefaults.standard.set(ref.path, forKey: "currentProject")
        signature = ""
        reloadIfChanged()
    }

    /// Read the open project again if anything it shows changed: its case record, its sources or its name.
    func reloadIfChanged() {
        guard let root = current?.path else {
            if !allSources.isEmpty { allSources = []; objectWillChange.send() }
            return
        }
        let watched = ["/case/checks.json", "/case/reveals", "/case/decisions.json", "/sources/read-log.md", "/sources/project.json", "/private/state/project.json"]
        let now = watched.map { "\($0)@\(FileInfo.modified(root + $0)?.timeIntervalSince1970 ?? 0)" }.joined(separator: "|") + root
        guard now != signature else { return }
        signature = now
        followName(root)
        allSources = Self.readProjectSources(root)
        objectWillChange.send()
    }

    /// The name in a project's own state, which name_project changes.
    nonisolated static func savedName(of path: String) -> String? {
        guard let data = FileManager.default.contents(atPath: path + "/private/state/project.json"),
              let info = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let name = info["name"] as? String, !name.isEmpty else { return nil }
        return name
    }

    /// Show a project under its new name everywhere, as soon as the agent renames it.
    private func followName(_ root: String) {
        guard let saved = Self.savedName(of: root), let i = projects.firstIndex(where: { $0.path == root }) else { return }
        let name = projects[i].name == saved || projects[i].name.hasPrefix(saved + " ") && Int(projects[i].name.dropFirst(saved.count + 1)) != nil
            ? projects[i].name : listed(saved, for: root, among: projects[...])
        guard projects[i].name != name else { return }
        projects[i].name = name
        if current?.path == root { current = projects[i] }
        if let data = try? JSONEncoder().encode(projects) { UserDefaults.standard.set(data, forKey: "projects") }
    }

    /// The read log's lines for the project as a whole: "- date · project · status · title · link · what it says".
    nonisolated static func readProjectSources(_ root: String) -> [Source] {
        let data = FileManager.default.contents(atPath: root + "/sources/project.json")
        let entries = data.flatMap { try? JSONDecoder().decode([String: [String: String]].self, from: $0) } ?? [:]
        var seen = Set(entries.keys)
        var logged = entries.keys.sorted().compactMap { title -> Source? in
            guard let row = entries[title] else { return nil }
            return Source(title: title, status: row["status"] ?? "", finding: row["finding"] ?? "", link: row["link"] ?? "")
        }
        // Handovers can have only the chronological log. Older lines omitted the empty link column.
        let log = (try? String(contentsOfFile: root + "/sources/read-log.md", encoding: .utf8)) ?? ""
        for line in log.split(separator: "\n").reversed() where line.hasPrefix("- ") {
            let parts = line.dropFirst(2).components(separatedBy: " · ")
            guard parts.count >= 5, parts[1] == "project", seen.insert(parts[3]).inserted else { continue }
            let linked = parts.count > 5 && (parts[4].isEmpty || parts[4].hasPrefix("https://") || parts[4].hasPrefix("http://"))
            logged.append(Source(title: parts[3], status: parts[2],
                                 finding: parts.dropFirst(linked ? 5 : 4).joined(separator: " · "), link: linked ? parts[4] : ""))
        }
        return logged + catalogueChecks(root, seen: &seen)
    }

    /// A star's catalogue checks (SIMBAD, the variable star index, arXiv, the NASA Exoplanet Archive and the rest) are
    /// sources too: each says what that archive holds for the target. The pixel and quality checks are measurements
    /// of the project's own files, so they stay on the Sky page.
    nonisolated static func catalogueChecks(_ root: String, seen: inout Set<String>) -> [Source] {
        guard let data = FileManager.default.contents(atPath: root + "/case/checks.json"),
              let checks = (try? JSONSerialization.jsonObject(with: data)) as? [JSON] else { return [] }
        let links = ["simbad": "https://simbad.cds.unistra.fr/simbad/", "vsx": "https://www.aavso.org/vsx/",
                     "literature": "https://arxiv.org/", "toi": "https://exoplanetarchive.ipac.caltech.edu/",
                     "tess_eb": "https://vizier.cds.unistra.fr/viz-bin/VizieR-3?-source=J/ApJS/258/16", "skybot": "https://ssp.imcce.fr/webservices/skybot/"]
        let statuses = ["matched": "read", "no_match": "read", "could_not_check": "could_not_open"]
        return checks.compactMap { c -> Source? in
            guard let kind = c["check"] as? String, !["pixels", "quality"].contains(kind),
                  let title = c["source"] as? String, seen.insert(title).inserted else { return nil }
            return Source(title: title, status: statuses[c["status"] as? String ?? ""] ?? "read", finding: c["words"] as? String ?? "",
                          link: (c["papers"] as? [JSON])?.first?["link"] as? String ?? links[kind] ?? "")
        }
    }

    private func json(_ path: String) -> Any? {
        guard let data = FileManager.default.contents(atPath: path) else { return nil }
        return try? JSONSerialization.jsonObject(with: data)
    }
}
