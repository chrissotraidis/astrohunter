import SwiftUI
import WebKit

/// The workspace beside the chat: a star's Sky page, its case record, notes, sources and data.
struct WorkspaceView: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var store: ProjectStore

    var body: some View {
        VStack(spacing: 0) {
            // Words when there is room; icons with their counts when the workspace is narrow, never "M… N…".
            ViewThatFits(in: .horizontal) {
                tabBar(icons: false)
                tabBar(icons: true)
            }
            .animation(Motion.ease(0.15), value: app.tab)
            .padding(.horizontal, 12).frame(height: 46)
            Hairline()
            switch app.tab {
            case .map: StarView()
            case .records: SkyRecordsView()
            case .notes: NotesView()
            case .sources: SourcesView()
            case .data: SkyDataView()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.bg)
    }
}

extension WorkspaceView {
    private static let icons: [WorkTab: String] = [.map: "sparkles", .records: "list.bullet.rectangle", .notes: "doc.text",
                                                     .sources: "books.vertical", .data: "externaldrive"]

    private func count(_ tab: WorkTab) -> Int? {
        if tab == .sources, case let n = store.allSources.count, n > 0 { return n }
        return nil
    }

    fileprivate func tabBar(icons: Bool) -> some View {
        HStack(spacing: 4) {
            ForEach(WorkTab.allCases, id: \.self) { tab in
                Button { app.tab = tab } label: {
                    HStack(spacing: 4) {
                        if icons { Image(systemName: Self.icons[tab] ?? "circle") } else { Text(tab.rawValue) }
                        if let n = count(tab) { Text("\(n)").foregroundStyle(Theme.faint) }
                    }
                    .font(.system(size: 13 * Theme.scale, weight: .medium))
                    .foregroundStyle(app.tab == tab ? Theme.text : Theme.dim)
                    .padding(.horizontal, icons ? 9 : 12).frame(height: 30)
                    .background(Capsule().fill(app.tab == tab ? Theme.ink.opacity(0.1) : .clear))
                    .contentShape(Capsule())
                    .fixedSize()
                }
                .buttonStyle(.plain)
                .help(tab.rawValue)
                .accessibilityLabel(tab.rawValue + (count(tab).map { ", \($0)" } ?? ""))
            }
            Spacer(minLength: 0)
        }
    }
}

/// A centred message for a pane with nothing in it yet.
private struct EmptyPane<Action: View>: View {
    let icon: String, title: String, text: String
    @ViewBuilder let action: () -> Action

    var body: some View {
        VStack(spacing: 12) {
            EmptyDrawing(name: icon, size: 76)
            Text(title).font(.system(size: 18 * Theme.scale, weight: .semibold)).padding(.top, 4)
            Text(text).font(.system(size: 13.5 * Theme.scale)).foregroundStyle(Theme.dim)
                .multilineTextAlignment(.center).frame(maxWidth: 380)
            action().padding(.top, 6)
        }
        .padding(24).frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - Notes

/// The project's own Markdown: the brief, the run notes, the log of sources read, and any draft reports.
struct NotesView: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var store: ProjectStore
    @State private var picked: String?
    private var part: String { app.notesPart }

    /// The project's notes in three parts: the method the agent follows, the run summaries, and the running log.
    private func files(_ part: String) -> [String] {
        guard let root = store.current?.path else { return [] }
        let fm = FileManager.default
        let notes = ((try? fm.contentsOfDirectory(atPath: root + "/notes")) ?? []).filter { $0.hasSuffix(".md") }.sorted().reversed()
        switch part {
        case "record": return ["RESEARCH.md"].filter { fm.fileExists(atPath: root + "/" + $0) }
        case "method": return ["METHODOLOGY.md", "PROJECT.md"].filter { fm.fileExists(atPath: root + "/" + $0) }
        case "runs": return notes.filter { $0.contains("-run-") }.map { "notes/" + $0 }
        default:
            let reports = ((try? fm.contentsOfDirectory(atPath: root + "/reports")) ?? []).filter { $0.hasSuffix(".md") }.sorted().map { "reports/" + $0 }
            return notes.filter { !$0.contains("-run-") && $0 != "INDEX.md" }.map { "notes/" + $0 }
                + ["sources/read-log.md"].filter { fm.fileExists(atPath: root + "/" + $0) } + reports
        }
    }

    private func label(_ file: String) -> String {
        let name = URL(fileURLWithPath: file).deletingPathExtension().lastPathComponent
        if name == "METHODOLOGY" { return "Method" }
        if name == "RESEARCH" { return "Research record" }
        if name == "PROJECT" { return "Question and rules" }
        if name == "read-log" { return "Sources read" }
        if name.contains("-run-") {
            let p = name.components(separatedBy: "-run-")
            return p[0] + " " + (p.count > 1 && p[1].count == 4 ? String(p[1].prefix(2)) + ":" + String(p[1].suffix(2)) : "")
        }
        return name
    }

    var body: some View {
        let list = files(part)
        let file = picked.flatMap { list.contains($0) ? $0 : nil } ?? app.notesFile.flatMap { list.contains($0) ? $0 : nil } ?? list.first
        let root = store.current?.path ?? ""
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                HStack(spacing: 2) {
                    ForEach([("record", "Record"), ("runs", "Runs"), ("method", "Method"), ("log", "Log")], id: \.0) { item in
                        Button { app.notesPart = item.0; picked = nil } label: {
                            Text(item.1).font(.system(size: 12.5 * Theme.scale, weight: part == item.0 ? .semibold : .medium))
                                .foregroundStyle(part == item.0 ? Theme.text : Theme.dim)
                                .padding(.horizontal, 12).frame(height: 26)
                                .background(RoundedRectangle(cornerRadius: 6).fill(part == item.0 ? Theme.raised : .clear))
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(2).background(RoundedRectangle(cornerRadius: 8).fill(Theme.ink.opacity(0.06)))
                if list.count > 1 {
                    PillMenu(title: file.map(label) ?? "", quiet: true) {
                        list.map { f in MenuEntry(title: label(f), icon: "doc.text", checked: f == file) { picked = f } }
                    }
                }
                Spacer()
                Button { NSWorkspace.shared.selectFile(file.map { root + "/" + $0 }, inFileViewerRootedAtPath: root) } label: {
                    Image(systemName: "folder")
                }
                .buttonStyle(IconButton(size: 26)).help("Show the file in Finder")
            }
            .padding(.horizontal, 12).frame(height: 44)
            Hairline()
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    // The record introduces itself, so it needs no line from the app above it.
                    if part != "record" {
                        Text(part == "runs" ? "What each run did and found, newest first."
                             : file == "PROJECT.md" ? "The project's question, why this area, the rules agents follow, and how the folder is kept."
                             : part == "method" ? "How searches in this project are done. The agent reads this before every run and follows it; edit it to change the method."
                             : "The running log the tools write as work happens, the sources read, and report drafts.")
                            .font(.system(size: 12.5 * Theme.scale)).foregroundStyle(Theme.faint).fixedSize(horizontal: false, vertical: true)
                    }
                    if let file, FileManager.default.fileExists(atPath: root + "/" + file) {
                        FileMarkdown(path: root + "/" + file).id(root + "/" + file)
                    } else if part == "record" {
                        EmptyLine(icon: "checklist", text: "The record is written the next time this project opens, when a run ends, or when a decision is recorded.")
                    } else if part == "method" {
                        Text("This project was made before projects had a method file.").font(.system(size: 13 * Theme.scale)).foregroundStyle(Theme.dim)
                        Button { app.ask("Write METHODOLOGY.md for this project: the order of work AstroHunter follows (read, get the ground, look at the tiles, mark finds, check, search what is published, suggest decisions, summarise), the rules, and a Lessons section with anything the notes so far have taught. No coordinates.") } label: {
                            Label("Ask the agent to write it", glyph: "sky.transit")
                        }
                        .buttonStyle(SecondaryButton())
                    } else {
                        EmptyLine(icon: "checklist", text: part == "runs" ? "No run summaries yet. A run writes one when it ends." : "Nothing logged yet.")
                    }
                }
                .padding(24).frame(maxWidth: 720, alignment: .leading).frame(maxWidth: .infinity)
            }
            // A link to a candidate opens its record here; a link to another of the project's files opens that file.
            .environment(\.openURL, OpenURLAction { url in
                guard url.scheme == nil || url.isFileURL else { return .systemAction }
                let path = url.relativePath
                if path.hasPrefix("candidates/"), path.hasSuffix(".md") {
                    app.showRecords(URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent)
                } else if path.hasPrefix("reports/"), path.hasSuffix("-search-report.md") {
                    app.reportShown = root + "/" + path
                } else if FileManager.default.fileExists(atPath: root + "/" + path) {
                    let part = path.hasPrefix("notes/") ? (path.contains("-run-") ? "runs" : "log") : path == "RESEARCH.md" ? "record" : "method"
                    app.notesPart = part
                    picked = path
                }
                return .handled
            })
        }
    }
}


// MARK: - Sources

/// A web page inside the app.
/// Lets the Sources tab read the page the browser is showing.
final class WebHandle: ObservableObject {
    weak var view: WKWebView?

    /// The visible text of the page, after any sign-in or check the person passed.
    func text() async -> String? {
        guard let view else { return nil }
        return try? await view.evaluateJavaScript("document.body ? document.body.innerText : ''") as? String
    }
}

struct WebPage: NSViewRepresentable {
    let url: URL?
    var handle: WebHandle?

    func makeNSView(context: Context) -> WKWebView {
        let view = WKWebView()
        view.allowsBackForwardNavigationGestures = true
        view.navigationDelegate = context.coordinator
        handle?.view = view
        return view
    }

    func updateNSView(_ view: WKWebView, context: Context) {
        if let url, Memory.allowed(url), view.url != url, context.coordinator.last != url {
            context.coordinator.last = url
            view.load(URLRequest(url: url))
        }
    }

    func makeCoordinator() -> Memory { Memory() }

    /// Remembers the last page asked for, and keeps the browser on the web: links written into a record or a page can
    /// name a file on this Mac or another app, and those are not followed.
    final class Memory: NSObject, WKNavigationDelegate {
        var last: URL?

        static func allowed(_ url: URL) -> Bool { ["http", "https", "about"].contains(url.scheme?.lowercased() ?? "") }

        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void) {
            decisionHandler(action.request.url.map(Self.allowed) ?? false ? .allow : .cancel)
        }
    }
}

/// What the agent has read for this project, and a browser to open any of it yourself.
struct SourcesView: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var store: ProjectStore
    @State private var address = ""
    @State private var handing = false
    @State private var handProblem: String?
    @State private var showUnrelated = false
    @StateObject private var web = WebHandle()

    /// Save what the person can see, then ask the agent to read it and log it.
    private func handOver(_ url: URL) {
        guard let root = store.current?.path else { return }
        handing = true
        handProblem = nil
        Task { @MainActor in
            defer { handing = false }
            guard let text = await web.text(), text.trimmingCharacters(in: .whitespacesAndNewlines).count > 200 else {
                handProblem = "This page shows almost no text yet. If it is asking you to sign in or prove you are human, do that first."
                return
            }
            let folder = URL(fileURLWithPath: root).appendingPathComponent("sources/pages")
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let slug = (url.host ?? "page").replacingOccurrences(of: ".", with: "-")
            let name = "page-\(slug)-\(Int(Date().timeIntervalSince1970)).txt"
            do {
                try ("Address: \(url.absoluteString)\n" + text).write(to: folder.appendingPathComponent(name), atomically: true, encoding: .utf8)
            } catch {
                handProblem = error.localizedDescription
                return
            }
            app.ask("I opened \(url.absoluteString) myself and saved the text I could see. Read it with read_source using the name \(name), "
                    + "say what it shows about this project's finds, and log it with log_source on the records it bears on, "
                    + "with its real title and status read. If it was logged before as could not open, logging it again under the same title replaces that entry.")
        }
    }

    private func color(_ status: String) -> Color {
        status == "read" ? Theme.green : status == "could_not_open" ? Theme.amber : Theme.faint
    }

    private func go(_ text: String) {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return }
        let full = trimmed.contains("://") ? trimmed : trimmed.contains(".") && !trimmed.contains(" ")
            ? "https://" + trimmed : "https://duckduckgo.com/?q=" + (trimmed.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? "")
        app.browserURL = URL(string: full)
        address = full
    }

    var body: some View {
        let all = store.allSources
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "globe").font(.system(size: 12 * Theme.scale)).foregroundStyle(Theme.faint)
                TextField("Open a web address, or search", text: $address).textFieldStyle(.plain).font(.system(size: 13 * Theme.scale)).onSubmit { go(address) }
                if let url = app.browserURL {
                    Button { NSWorkspace.shared.open(url) } label: { Image(systemName: "arrow.up.forward.square") }
                        .buttonStyle(IconButton(size: 26)).help("Open in your browser")
                    if handing { TransitIndicator() }
                    Button { handOver(url) } label: {
                        Text("Give this page to the agent").font(.system(size: 12 * Theme.scale))
                    }
                    .buttonStyle(SecondaryButton()).disabled(handing)
                    .help("Saves the text you can see into the project, so the agent can read a page that refused it, and log it on the records.")
                }
            }
            .padding(.horizontal, 12).frame(height: 42)
            Hairline()
            if app.browserURL != nil {
                WebPage(url: app.browserURL, handle: web)
            } else if all.isEmpty {
                EmptyPane(icon: "magnifyingglass", title: "No sources yet",
                          text: "Each source the agent logs appears here as read, could not open, or not relevant. You can also open a web address above and give the page to the agent.") {
                    if let flow = ToolGuide.workflows.first(where: { $0.id == "prior" }), app.state(of: flow).ready {
                        Button(flow.title) { app.run(flow) }.buttonStyle(PrimaryButton())
                    }
                }
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        Text("\(all.count) source\(all.count == 1 ? "" : "s") for this project").font(.system(size: 20 * Theme.scale, weight: .bold))
                        Text("Each archive the checks searched, and each paper or page the agent read. Click one to open it here. Publishers often refuse a program and let a person in, so the ones marked could not open are worth opening yourself, then giving to the agent.")
                            .font(.system(size: 13 * Theme.scale)).foregroundStyle(Theme.dim).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
                        HStack(spacing: 8) {
                            ForEach([("read", "Read"), ("could_not_open", "Could not open"), ("not_relevant", "Not relevant")], id: \.0) { status, words in
                                let n = all.filter { $0.status == status }.count
                                if n > 0 { Badge(text: "\(words) \(n)", color: color(status)) }
                            }
                        }
                        // What was read first, then what a person may open themselves; the off-topic ones fold away.
                        let order = ["read": 0, "could_not_open": 1]
                        let useful = all.filter { $0.status != "not_relevant" }.enumerated()
                            .sorted { (order[$0.element.status] ?? 2, $0.offset) < (order[$1.element.status] ?? 2, $1.offset) }.map(\.element)
                        let unrelated = all.filter { $0.status == "not_relevant" }
                        let checked = useful.filter { Self.isArchive($0.title) }
                        let read = useful.filter { !Self.isArchive($0.title) }
                        if !checked.isEmpty { group("Catalogues and archives checked", checked) }
                        if !read.isEmpty { group("Papers and pages read", read) }
                        // What to do next for what is published: the agent's search, or a page the person opens.
                        HStack(alignment: .center, spacing: 12) {
                            IconTile(name: "books.vertical", size: 32)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Read more of what is published").font(.system(size: 13.5 * Theme.scale, weight: .semibold))
                                Text("The agent searches arXiv and OpenAlex for this target and logs each paper. Or open an address above and give the page to the agent.")
                                    .font(.system(size: 12.5 * Theme.scale)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
                            }
                            Spacer(minLength: 8)
                            if let flow = ToolGuide.workflows.first(where: { $0.id == "prior" }), app.state(of: flow).ready {
                                Button(flow.title) { app.run(flow) }.buttonStyle(SecondaryButton())
                            }
                        }
                        .padding(14).panel()
                        if !unrelated.isEmpty {
                            Button { showUnrelated.toggle() } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: "chevron.right").font(.system(size: 9 * Theme.scale, weight: .bold))
                                        .rotationEffect(.degrees(showUnrelated ? 90 : 0))
                                    Text("\(unrelated.count) not relevant: about another place or topic")
                                }
                                .font(.system(size: 12.5 * Theme.scale)).foregroundStyle(Theme.dim).contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            if showUnrelated { list(unrelated) }
                        }
                    }
                    .padding(24).frame(maxWidth: 860, alignment: .leading).frame(maxWidth: .infinity)
                }
            }
        }
        .onChange(of: app.browserURL) { address = app.browserURL?.absoluteString ?? "" }
        .onAppear { address = app.browserURL?.absoluteString ?? "" }
        .overlay(alignment: .bottomLeading) {
            if app.browserURL != nil {
                HStack(spacing: 10) {
                    Button("Back to the list") { app.browserURL = nil }.buttonStyle(SecondaryButton())
                        .background(Capsule().fill(Theme.bg))
                    if let handProblem {
                        Text(handProblem).font(.system(size: 12 * Theme.scale)).foregroundStyle(Theme.amber)
                            .padding(.horizontal, 10).padding(.vertical, 6)
                            .background(RoundedRectangle(cornerRadius: 8).fill(Theme.bg))
                    }
                }
                .padding(12)
            }
        }
    }

    /// Names of the archives and catalogues the checks search, so they list apart from papers and pages.
    private static let archives = ["arxiv", "simbad", "vizier", "exoplanet archive", "skybot", "exofop", "mast", "irsa", "gaia", "openalex", "tns", "minor planet"]

    static func isArchive(_ title: String) -> Bool {
        let lower = title.lowercased()
        return archives.contains { lower.contains($0) }
    }

    private func group(_ title: String, _ sources: [Source]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.system(size: 14 * Theme.scale, weight: .semibold))
            list(sources)
        }
    }

    private func list(_ all: [Source]) -> some View {
        LazyVStack(spacing: 0) {
            ForEach(Array(all.enumerated()), id: \.element.id) { index, source in
                if index > 0 { Hairline() }
                Button { if !source.link.isEmpty { go(source.link) } } label: {
                    HStack(alignment: .top, spacing: 12) {
                        Image(systemName: Self.isArchive(source.title) ? "cylinder.split.1x2" : "doc.text")
                            .font(.system(size: 13 * Theme.scale)).foregroundStyle(Theme.tan)
                            .frame(width: 30, height: 30).background(RoundedRectangle(cornerRadius: 8).fill(Theme.ink.opacity(0.06)))
                        VStack(alignment: .leading, spacing: 4) {
                            Text(source.title).font(.system(size: 13 * Theme.scale, weight: .medium)).multilineTextAlignment(.leading)
                            Text(source.finding).font(.system(size: 12.5 * Theme.scale)).foregroundStyle(Theme.dim).lineLimit(3).multilineTextAlignment(.leading)
                        }
                        Spacer(minLength: 8)
                        Badge(text: source.statusLabel, color: color(source.status))
                        if !source.link.isEmpty { Image(systemName: "chevron.right").font(.system(size: 10 * Theme.scale, weight: .semibold)).foregroundStyle(Theme.faint).padding(.top, 6) }
                    }
                    .padding(.horizontal, 6).padding(.vertical, 6)
                }
                .buttonStyle(RowButton()).disabled(source.link.isEmpty)
            }
        }
        .padding(4).panel(radius: 12)
    }
}
