import AppKit
import SwiftUI

/// Where a new project begins when nothing is chosen yet.
enum StartingPoints {
    static let own = StartingPoint(
        id: "own", kind: .own, title: "Your own target", place: "Anywhere on the sky",
        about: "Name a star or a position, or click one on the sky, and see which surveys observed it.",
        source: "", name: "", question: "", box: ["", "", "", ""])

    static func image(named id: String) -> NSImage? {
        guard let folder = Bundle.main.resourceURL?.appendingPathComponent("starts/\(id).jpg") else { return nil }
        return Images.load(folder.path)
    }
}

/// Home. A first visit shows what AstroHunter is and a first search to take; after that it opens on your own work: a
/// message box, where you left off, and the finds that wait for you. Ways to start a new search follow on both.
struct HomeView: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var store: ProjectStore
    /// A first visit: no project yet, or only one. Home then leads with the first example star.
    private var firstVisit: Bool { store.projects.count < 2 }
    @EnvironmentObject var engine: Engine

    private let cards = [GridItem(.flexible(), spacing: 12, alignment: .top), GridItem(.flexible(), spacing: 12, alignment: .top)]
    /// Three ways to start, always in one row that spans the column, like the chat box above them.
    /// Four ways to start, two by two.
    private let paths = Array(repeating: GridItem(.flexible(minimum: 160), spacing: 12, alignment: .top), count: 2)

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 32) {
                CloudNotice()
                UpdateLine()
                if !app.modelReady, app.searchesFromClaude, !app.starting { claudeOnly }
                if firstVisit {
                    hero.arrives()
                    // For a first visit, and for anyone part-way through: one real search, a step at a time.
                    StartTile(icon: "sparkles", title: app.startingExample == "tic-1504460" ? "Setting up TIC 1504460…" : "Start your first project",
                              text: "Ten minutes with TIC 1504460, a star that dipped twice: open the later TESS data its prediction is about, check it and decide. You can leave and come back.",
                              strong: true) { Task { await app.startExample("tic-1504460") } }
                        .padding(.top, -8)
                        .arrives(1)
                    if let problem = app.exampleProblem {
                        Label(problem, systemImage: "exclamationmark.triangle").font(.system(size: 13 * Theme.scale)).foregroundStyle(Theme.amber)
                    }
                    HowStrip().arrives(1)
                } else {
                    Desk()
                }
                ways.arrives(1)
                starts.arrives(2)
            }
            .padding(.horizontal, 32).padding(.top, 32).padding(.bottom, 48)
            .frame(maxWidth: 940, alignment: .leading).frame(maxWidth: .infinity)
        }
        .background(Theme.bg)
    }

    /// For a person with Claude alone: where the search is asked for, and what stays off here until an account is added.
    private var claudeOnly: some View {
        HStack(alignment: .center, spacing: 14) {
            IconTile(name: "asterisk", size: 38)
            VStack(alignment: .leading, spacing: 2) {
                Text("You search from Claude Code").font(.system(size: 15 * Theme.scale, weight: .semibold))
                Text("In Terminal, run claude and ask it to use AstroHunter on a place. The project appears in the sidebar, with its finds for you to decide. The chat and the searches on this page need ChatGPT or an OpenAI key.")
                    .font(.system(size: 13 * Theme.scale)).foregroundStyle(Theme.dim).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            Button("Add an account") { app.settingsSection = .account; app.show(.settings) }.buttonStyle(SecondaryButton())
        }
        .padding(14).panel()
    }

    private var hero: some View {
        VStack(spacing: 20) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .center, spacing: 24) {
                    pitch.frame(minWidth: 330, idealWidth: 330, maxWidth: .infinity, alignment: .leading)
                    reveal.frame(width: 440)
                }
                VStack(alignment: .leading, spacing: 16) {
                    pitch
                    reveal
                }
            }
            Composer()
        }
        .frame(maxWidth: .infinity)
    }

    private var pitch: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                TransitMark(lively: true).frame(width: 34, height: 25)
                Text("OPEN ASTRONOMY").font(.system(size: 12.5 * Theme.scale, weight: .bold)).kerning(1.5).foregroundStyle(Theme.tan)
            }
            Text("Help find what changed in the sky.").font(.system(size: 36 * Theme.scale, weight: .bold))
                .fixedSize(horizontal: false, vertical: true)
            Text("AstroHunter searches public telescope data for stars that dim and points that move. An AI agent does the slow work and writes down every step, so you can check it.")
                .font(.system(size: 17 * Theme.scale)).foregroundStyle(Theme.text.opacity(0.78)).lineSpacing(5).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 10) {
                FindSomething()
                Button("See how it works") { app.showHow() }.buttonStyle(SecondaryButton(large: true))
            }
        }
    }

    private var reveal: some View {
        VStack(alignment: .leading, spacing: 6) {
            HeroBlink()
            Text("WISE 0855−0714, a brown dwarf 7.4 light years away, in NEOWISE infrared images from 2014 to 2024. Drag the handle to step through the years.")
                .font(.system(size: 11.5 * Theme.scale)).foregroundStyle(Theme.faint).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
        }
    }

    /// Three ways to start a search, and a project folder to open.
    private var ways: some View {
        PageSection(title: firstVisit ? "" : "Start a new search") {
            LazyVGrid(columns: paths, spacing: 12) {
                StartChoice(icon: "sky.transit", title: "Pick a star",
                            text: "Name a star, a catalogue number or a position, and start a project there.", tint: Theme.sky) {
                    app.startProject()
                }
                .help("Opens New project.")
                StartChoice(icon: "sparkle.magnifyingglass", title: "Suggest a target",
                            text: "The agent weighs public data against what is on record and proposes three targets.", tint: Theme.clay) {
                    if let flow = ToolGuide.workflows.first(where: { $0.id == "research" }) { app.preview(flow) }
                }
                .help("Shows what the agent will do, with Start.")
                StartChoice(icon: "checkmark.seal", title: "Test it blind",
                            text: "Twelve cases whose answers are known: you review them blind, then see the score.", tint: Theme.amber) {
                    app.testPicking = true
                }
                .help("Runs the scorecard: known planets, eclipsing binaries, injected dips, artefacts, missing coverage and a known mover.")
                StartChoice(icon: "square.grid.3x3", title: "Screen many stars",
                            text: "Up to 24 two-dip stars, each predicted first and measured by code, ranked in a grid.", tint: Theme.sky) {
                    app.batchPicking = true
                }
                .help("Runs the batch screen with no model and ranks the stars by what their later windows showed.")
            }
            HStack(spacing: 8) {
                Button { app.practicing = true } label: { Label("Practice spotting dips", systemImage: "graduationcap") }
                    .help("Five real TESS windows, some with a dip added. Answer, then see what was there.")
                if !firstVisit { Button { app.showHow() } label: { Label("How a search works", systemImage: "list.number") } }
                // A project someone shared, or one from before: a folder, opened like any folder.
                Button { app.chooseProjectFolder() } label: { Label("Open a project folder…", systemImage: "folder") }
                    .help("A project is a folder of Markdown records, so it opens like any folder, yours or one someone shared.")
            }
            .buttonStyle(SecondaryButton())
        }
    }

    /// Where a project can begin: two real targets with their data ready, set up in one press.
    private var starts: some View {
        PageSection(title: "Stars to start with",
                    caption: "Two real targets with public data ready. One press sets up the project, with its prediction saved and the later data held back.") {
            LazyVGrid(columns: cards, alignment: .leading, spacing: 12) {
                ExampleCard(id: "tic-1504460", title: "TIC 1504460", text: "A star that dipped twice in TESS. Open the later sectors its orbit predicts.")
                ExampleCard(id: "wise-0855", title: "WISE 0855−0714", text: "A cold brown dwarf crossing ten years of NEOWISE images. Predict where it will be.")
            }
        }
    }

}

extension AppState {
    /// Open the Toolbox on its walk through one real search.
    func showHow(stage: Int? = nil) {
        if let stage { UserDefaults.standard.set(stage, forKey: "tourStage") }
        UserDefaults.standard.set(ToolboxView.Tab.how.rawValue, forKey: "toolboxPart")
        show(.toolbox)
    }
}

/// The one thing AstroHunter is for, one press away: the agent picks a region and searches it for as long as you choose.
private struct FindSomething: View {
    @EnvironmentObject var app: AppState

    var body: some View {
        Button {
            if let flow = ToolGuide.workflows.first(where: { $0.id == "timed-research" }) { app.run(flow) }
        } label: { Label("Find something", systemImage: "sparkle.magnifyingglass") }
        .buttonStyle(PrimaryButton(large: true))
        .help("The agent picks targets with public data and little on record, works on its own for as long as you choose, and brings back what needs your decision.")
    }
}

/// How a search goes, in three steps. Each opens the walk through a real search at that step.
private struct HowStrip: View {
    @EnvironmentObject var app: AppState

    private let steps: [(icon: String, title: String, text: String, stage: Int)] = [
        ("square.grid.3x3", "It searches", "The agent fetches public telescope data for the target and marks what changed.", 2),
        ("checklist", "It checks", "Each find gets its pixels checked, the catalogues searched and a second model's opinion.", 3),
        ("hand.raised", "You decide", "Every step is kept in a folder you can read. Nothing is called a discovery.", 5),
    ]

    var body: some View {
        PageSection(title: "How it works", caption: "A target with its data ready takes a few minutes. Press a step to see it in a real search.") {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(minimum: 160), spacing: 12, alignment: .top), count: 3), spacing: 12) {
                ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                    Button { app.showHow(stage: step.stage) } label: {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack(spacing: 10) {
                                IconTile(name: step.icon, size: 34, tint: [Theme.green, Theme.amber, Theme.tan][index % 3])
                                Text("\(index + 1). \(step.title)").font(.system(size: 14.5 * Theme.scale, weight: .semibold))
                            }
                            Text(step.text).font(.system(size: 12.5 * Theme.scale)).foregroundStyle(Theme.dim).lineSpacing(2)
                                .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(16).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    }
                    .buttonStyle(SurfaceButton())
                }
            }
        }
    }
}

/// For someone coming back: a greeting, the message box, the projects they last worked in, and the finds that wait.
private struct Desk: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var store: ProjectStore
    /// The last reading, kept while the app runs: Home shows it at once when you come back to it, and the page does not
    /// jump as 80 project folders are read again (EASE_LOOP E3).
    @MainActor private static var last = Reading()
    private struct Reading {
        var totals = ""
        var recents: [(ref: ProjectRef, standing: String)] = []
        var session: (text: String, foot: String)?
        var inbox: [ProjectRef] = []
    }
    @State private var totals = Desk.last.totals
    /// The projects worked in last, newest first, each with where it stands.
    @State private var recents: [(ref: ProjectRef, standing: String)] = Desk.last.recents
    @State private var session: (text: String, foot: String)? = Desk.last.session
    /// Stars whose predictions are all revealed and that wait for a person's decision.
    @State private var inbox: [ProjectRef] = Desk.last.inbox
    /// For each star's project on the list, what each window of its latest revealed prediction showed.
    @State private var windowStates: [String: [String]] = [:]

    private static func windowStates(_ paths: [String]) -> [String: [String]] {
        var out: [String: [String]] = [:]
        for path in paths {
            let folder = path + "/case/reveals"
            guard let latest = ((try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? []).filter({ $0.hasSuffix(".json") }).sorted().last,
                  let data = FileManager.default.contents(atPath: folder + "/" + latest),
                  let reveal = (try? JSONSerialization.jsonObject(with: data)) as? JSON else { continue }
            out[path] = (reveal["windows"] as? [JSON] ?? []).map { $0["state"] as? String ?? "" }
        }
        return out
    }
    private var greeting: String {
        let hour = Calendar.current.component(.hour, from: Date())
        let part = (5..<12).contains(hour) ? "Good morning" : (12..<18).contains(hour) ? "Good afternoon" : "Good evening"
        return app.firstName.isEmpty ? part + "." : "\(part), \(app.firstName)."
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            VStack(alignment: .leading, spacing: 16) {
                HStack(alignment: .center, spacing: 16) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(greeting).font(.system(size: 28 * Theme.scale, weight: .bold)).fixedSize(horizontal: false, vertical: true)
                        if !totals.isEmpty { Text(totals).font(.system(size: 13 * Theme.scale)).foregroundStyle(Theme.dim) }
                    }
                    Spacer(minLength: 12)
                    FindSomething()
                }
                if let session {
                    PathCard(icon: "clock", title: "Searching on its own", text: session.text, foot: session.foot) { app.showTimedSession() }
                        .help("Open the session's chat")
                }
                Composer()
            }
            .arrives()
            if !recents.isEmpty {
                PageSection(title: "Where you left off") {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(minimum: 160), spacing: 12, alignment: .top), count: min(recents.count, 3)), spacing: 12) {
                        ForEach(recents, id: \.ref.path) { row in
                            Button { app.open(row.ref) } label: {
                                HStack(alignment: .center, spacing: 12) {
                                    IconTile(name: "sky.transit", size: 34)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(row.ref.name).font(.system(size: 13.5 * Theme.scale, weight: .semibold))
                                            .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                                        Text(row.standing).font(.system(size: 12.5 * Theme.scale)).foregroundStyle(Theme.dim)
                                            .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                                    }
                                    Spacer(minLength: 0)
                                }
                                .padding(14).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                            }
                            .buttonStyle(SurfaceButton()).help("Open \(row.ref.name)")
                        }
                    }
                }
                .arrives(1)
            }
            if !inbox.isEmpty { waiting.arrives(1) }
        }
        .frame(maxWidth: .infinity)
        // The folders are read off the main thread: a project kept in iCloud can take a long time to answer.
        .task(id: store.projects.map(\.path)) {
            // Read again every half minute, so a session's progress moves while Home is showing.
            while !Task.isCancelled {
                await read()
                try? await Task.sleep(for: .seconds(30))
            }
        }
    }

    /// The stars that wait for a person's decision, each with what its windows showed.
    private var waiting: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Waiting for you").font(.system(size: 16 * Theme.scale, weight: .semibold))
                Text("Stars with every prediction revealed, waiting for your decision.")
                    .font(.system(size: 13 * Theme.scale)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
            }
                VStack(spacing: 0) {
                    ForEach(Array(inbox.prefix(5).enumerated()), id: \.element.path) { i, ref in
                        if i > 0 { Hairline() }
                        HStack(spacing: 12) {
                            Text(ref.name).font(.system(size: 13 * Theme.scale, weight: .medium)).lineLimit(1)
                                .frame(minWidth: 140, alignment: .leading)
                            // The latest revealed prediction's windows, one cell each, as on the star's Sky page.
                            if let states = windowStates[ref.path], !states.isEmpty {
                                HStack(spacing: 4) {
                                    ForEach(Array(states.prefix(16).enumerated()), id: \.offset) { _, state in
                                        let style = StarView.style(state)
                                        RoundedRectangle(cornerRadius: 3, style: .continuous)
                                            .fill(state == "too_little_data" ? Color.clear : style.color.opacity(0.7))
                                            .overlay(RoundedRectangle(cornerRadius: 3, style: .continuous)
                                                .strokeBorder(state == "too_little_data" ? Theme.faint.opacity(0.6) : .clear, style: StrokeStyle(lineWidth: 1, dash: [2, 2])))
                                            .frame(width: 10, height: 14)
                                    }
                                }
                                .help("What each window of the latest revealed prediction showed")
                            }
                            Spacer(minLength: 8)
                            Button("Decide") { app.decide(in: ref) }
                            .buttonStyle(SecondaryButton())
                        }
                        .padding(.horizontal, 14).padding(.vertical, 8)
                    }
                }
                .panel()
                .task(id: inbox.prefix(5).map(\.path)) { windowStates = Self.windowStates(inbox.prefix(5).map(\.path)) }
                if inbox.count > 5 {
                    Text("\(inbox.count - 5) more star\(inbox.count - 5 == 1 ? "" : "s") waiting, in the sidebar.")
                        .font(.system(size: 12 * Theme.scale)).foregroundStyle(Theme.faint)
                }
        }
    }

    /// What a running timed session has done so far: the stars it started and how many it has revealed.
    private func readSession() async -> (text: String, foot: String)? {
        guard let thread = UserDefaults.standard.string(forKey: "timedThread"), let status = app.chat.timed.status(for: thread) else { return nil }
        let start = Date(timeIntervalSince1970: UserDefaults.standard.double(forKey: "timedStart"))
        let refs = store.projects
        let (stars, revealed) = await Task.detached { () -> (Int, Int) in
            let made = refs.filter { (FileInfo.modified($0.path + "/case/target.json") ?? .distantPast) >= start }
            return (made.count, made.filter { !(SkyCase.read($0.path)?.reveals.isEmpty ?? true) }.count)
        }.value
        let ends = status.components(separatedBy: " · ").last ?? status
        return (stars == 0 ? "Choosing the first star." : "\(stars) star\(stars == 1 ? "" : "s") started, \(revealed) revealed so far.",
                ends.hasSuffix(".") ? ends : ends + ".")
    }

    /// Where a star's project stands, in a few words.
    nonisolated static func standing(root: String) -> String {
        guard let sky = SkyCase.read(root) else { return "No target yet" }
        let left = sky.predictions.count - sky.reveals.count
        return sky.predictions.isEmpty ? "No prediction yet"
            : left > 0 ? "\(left) prediction\(left == 1 ? "" : "s") to reveal"
            : sky.decisions.isEmpty ? "Waiting for your decision"
            : "Decided: \((sky.decisions.last?["words"] as? String) ?? "")"
    }

    private func read() async {
        let began = Date()
        defer { Perf.log("Home read \(store.projects.count) projects in \(Int(Date().timeIntervalSince(began) * 1000)) ms") }
        session = await readSession()
        let refs = store.projects
        let blind = Set(store.blindTests)
        let (newest, stars) = await Task.detached { () -> ([(ref: ProjectRef, standing: String)], [(ref: ProjectRef, sky: SkyCase)]) in
            func written(_ ref: ProjectRef) -> Date {
                ["/RESEARCH.md", "/PROJECT.md"].lazy.compactMap { FileInfo.modified(ref.path + $0) }.first ?? .distantPast
            }
            // The three projects whose records changed last.
            let newest = refs.map { (ref: $0, at: written($0)) }.sorted { $0.at > $1.at }.prefix(3)
            let stars = refs.compactMap { ref in SkyCase.read(ref.path).map { (ref: ref, sky: $0) } }
            return (newest.map { (ref: $0.ref, standing: Desk.standing(root: $0.ref.path)) }, stars)
        }.value
        recents = newest
        // A star whose predictions are all revealed and that is not decided waits for its one decision.
        inbox = stars.filter { !blind.contains($0.ref.path) && !$0.sky.predictions.isEmpty
            && $0.sky.reveals.count == $0.sky.predictions.count && $0.sky.decisions.isEmpty }.map(\.ref)
        func count(_ n: Int, _ word: String) -> String { "\(n.formatted()) \(word)\(n == 1 ? "" : "s")" }
        let revealed = stars.filter { !$0.sky.reveals.isEmpty }.count, decided = stars.filter { !$0.sky.decisions.isEmpty }.count
        totals = "\(count(refs.count, "project")) · \(revealed.formatted()) revealed · \(decided.formatted()) decided"
        Self.last = Reading(totals: totals, recents: recents, session: session, inbox: inbox)
    }
}

/// One of the ways in from Home.
private struct PathCard: View {
    let icon: String, title: String, text: String
    var foot = ""
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(alignment: .top, spacing: 14) {
                IconTile(name: icon, size: 38)
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.system(size: 15 * Theme.scale, weight: .semibold))
                    Text(text).font(.system(size: 12.5 * Theme.scale)).foregroundStyle(Theme.dim).lineSpacing(2)
                        .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                    if !foot.isEmpty {
                        Text(foot).font(.system(size: 12 * Theme.scale)).foregroundStyle(Theme.faint).padding(.top, 2)
                    }
                }
                Spacer(minLength: 0)
                Image(systemName: "arrow.right").font(.system(size: 12 * Theme.scale, weight: .semibold)).foregroundStyle(hover ? Theme.text : Theme.faint)
                    .offset(x: hover ? 3 : 0)
            }
            .padding(16).frame(maxWidth: .infinity, minHeight: 84, alignment: .topLeading)
            .surface(hover: hover)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .animation(.easeOut(duration: 0.12), value: hover)
    }
}

/// A place to begin, with a picture of its bare ground.
/// One of the four ways in on Home: an icon, a short title and one line on what happens.
private struct StartChoice: View {
    let icon: String, title: String, text: String
    var tint: Color = Theme.tan
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(alignment: .top, spacing: 12) {
                IconTile(name: icon, size: 34, tint: tint)
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(title).font(.system(size: 14.5 * Theme.scale, weight: .semibold))
                        Image(systemName: "arrow.right").font(.system(size: 11 * Theme.scale, weight: .semibold))
                            .foregroundStyle(hover ? tint : Theme.faint).offset(x: hover ? 3 : 0)
                    }
                    Text(text).font(.system(size: 12.5 * Theme.scale)).foregroundStyle(Theme.dim).lineSpacing(2)
                        .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            .padding(16).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(LinearGradient(colors: [tint.opacity(hover ? 0.2 : 0.1), tint.opacity(0.01)], startPoint: .topLeading, endPoint: .bottomTrailing)))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(tint.opacity(hover ? 0.75 : 0.24)))
            .surface(hover: hover)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .animation(.easeOut(duration: 0.12), value: hover)
    }
}

/// Projects kept in iCloud make AstroHunter freeze: their files go offline, and every read waits for a download.
/// This offers to move them to this Mac, once, and shows how far the move has got.
struct CloudNotice: View {
    @EnvironmentObject var store: ProjectStore
    @EnvironmentObject var chat: ChatModel

    var body: some View {
        let count = store.cloudProjects.count
        if count > 0 || store.moving != nil || store.moveProblem != nil {
            HStack(alignment: .top, spacing: 14) {
                Image(systemName: "icloud.slash").font(.system(size: 18 * Theme.scale)).foregroundStyle(Theme.amber).padding(.top, 2)
                VStack(alignment: .leading, spacing: 6) {
                    if let moving = store.moving {
                        Text("Moving \(moving.name), \(moving.done + 1) of \(moving.of)").font(.system(size: 14 * Theme.scale, weight: .semibold))
                        Text("iCloud is downloading the files that were offline. This can take a few minutes for each project. You can keep using AstroHunter.")
                            .font(.system(size: 12.5 * Theme.scale)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
                        ProgressView(value: Double(moving.done), total: Double(max(moving.of, 1))).tint(Theme.green)
                    } else if count > 0 {
                        Text("\(count) project\(count == 1 ? " is" : "s are") in iCloud").font(.system(size: 14 * Theme.scale, weight: .semibold))
                        Text("iCloud keeps their files offline, and AstroHunter freezes while it waits for them to download. Move them to \(Paths.localProjectsHome.path.tildePath) on this Mac; the originals go to the Trash once each copy is checked.")
                            .font(.system(size: 12.5 * Theme.scale)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
                    }
                    if let problem = store.moveProblem {
                        Text(problem).font(.system(size: 12.5 * Theme.scale)).foregroundStyle(Theme.amber).fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 0)
                if store.moving == nil, count > 0 {
                    Button("Move to this Mac") { Task { await store.moveOutOfCloud() } }
                        .buttonStyle(PrimaryButton()).disabled(chat.running)
                        .help(chat.running ? "Wait until the agent finishes its run." : "Copy each project to this Mac, check it, then put the original in the Trash.")
                }
            }
            .padding(16).panel()
        }
    }
}
