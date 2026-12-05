import AppKit
import SwiftUI

// MARK: - Do something

/// The Toolbox's first part: everything AstroHunter can do, each one a card that runs it (EASE_LOOP E4). Starting a search,
/// then the steps of a search in the open project, then what the person's other apps add.
struct ActTab: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var store: ProjectStore

    private let projectSteps = ["full", "terrain", "screen", "check", "second", "prior", "decide", "report", "records"]
    private let two = [GridItem(.flexible(), spacing: 10, alignment: .top), GridItem(.flexible(), spacing: 10, alignment: .top)]

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            section("Start a search", "The agent chooses the star, or you do.") {
                StartChoices()
            }
            section("In a project", store.current.map { "Each step of a search in \($0.name). Steps that are done or waiting say so." }
                    ?? "The steps of a search, in order. They run on the open project.") {
                let steps = projectSteps.compactMap { id in ToolGuide.workflows.first { $0.id == id } }
                if store.current == nil {
                    // No project is open: the steps as a short row to read, and a way to open a project, in place of nine cards
                    // that can do nothing.
                    VStack(alignment: .leading, spacing: 12) {
                        Flow(spacing: 6) {
                            ForEach(steps) { flow in
                                HStack(spacing: 6) {
                                    Glyph(name: flow.icon, size: 12 * Theme.scale).foregroundStyle(Theme.tan)
                                    Text(flow.title).font(.system(size: 12.5 * Theme.scale))
                                }
                                .padding(.horizontal, 10).frame(height: 28)
                                .background(Capsule().fill(Theme.ink.opacity(0.05)))
                                .help(flow.summary)
                            }
                        }
                        Hairline()
                        HStack(spacing: 12) {
                            Text(store.projects.isEmpty ? "No project yet. Start a search above, and its steps show here." : "Open a project to see where it stands on each step.")
                                .font(.system(size: 13 * Theme.scale)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 8)
                            if !store.projects.isEmpty {
                                PillMenu(title: "Open a project", width: 300) {
                                    // The sidebar's own projects, in its order: blind tests have their own group there.
                                    store.projects.filter { !store.blindTests.contains($0.path) }.prefix(14).map { ref in
                                        MenuEntry(title: ref.name) { app.open(ref) }
                                    }
                                }
                            }
                        }
                    }
                    .padding(14).panel()
                } else {
                    LazyVGrid(columns: two, spacing: 10) {
                        ForEach(steps) { flow in StepCard(flow: flow, next: app.nextStep?.id == flow.id) }
                    }
                }
            }
            section("With your other apps", "The agent can also use the apps connected in Codex on this Mac.") {
                MoreTools()
            }
        }
    }

    private func section<Content: View>(_ title: String, _ caption: String, @ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.system(size: 17 * Theme.scale, weight: .semibold))
                Text(caption).font(.system(size: 13 * Theme.scale)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
            }
            content()
        }
    }
}

/// Find something as the main card, and four equal ways to start under it. The same on the empty chat and the Toolbox.
struct StartChoices: View {
    @EnvironmentObject var app: AppState
    private let two = [GridItem(.flexible(), spacing: 10, alignment: .top), GridItem(.flexible(), spacing: 10, alignment: .top)]
    /// A colour for each way to start, so the four are told apart at a glance.
    static var tints: [String: Color] { ["research": Theme.clay, "choose": Theme.sky, "place": Theme.green, "surveys": Theme.amber] }

    var body: some View {
        let all = ToolGuide.workflows
        VStack(alignment: .leading, spacing: 10) {
            if let main = all.first(where: { $0.id == "timed-research" }) {
                StartTile(icon: main.icon, title: main.title, text: main.summary, strong: true) { app.preview(main) }
            }
            LazyVGrid(columns: two, spacing: 10) {
                ForEach(["research", "choose", "place", "surveys"].compactMap { id in all.first { $0.id == id } }) { flow in
                    StartTile(icon: flow.icon, title: flow.title, text: flow.summary, tint: Self.tints[flow.id] ?? Theme.tan) { app.preview(flow) }
                }
            }
        }
    }
}

/// One step of a search: what it does, where the open project stands on it, and Run.
private struct StepCard: View {
    @EnvironmentObject var app: AppState
    let flow: ToolGuide.Workflow
    /// The step the project is waiting on: it wears a tan edge and says so.
    var next = false
    @State private var hover = false

    var body: some View {
        let state = app.state(of: flow)
        let done = ["Done", "All decided", "Prepared"].contains(state.note)
        HStack(alignment: .top, spacing: 12) {
            IconTile(name: flow.icon, size: 34)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text(flow.title).font(.system(size: 14 * Theme.scale, weight: .semibold))
                    if next { Badge(text: "Next", color: Theme.tan) }
                }
                Text(flow.summary).font(.system(size: 12.5 * Theme.scale)).foregroundStyle(Theme.dim).lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 8) {
                    if !state.note.isEmpty {
                        HStack(spacing: 4) {
                            if done { Image(systemName: "checkmark").font(.system(size: 10 * Theme.scale, weight: .bold)).foregroundStyle(Theme.green) }
                            Text(state.note).font(.system(size: 12 * Theme.scale, weight: .medium)).foregroundStyle(done ? Theme.green : Theme.faint)
                        }
                    }
                    Spacer(minLength: 6)
                    Button("Run") { app.run(flow) }.buttonStyle(SecondaryButton()).disabled(!state.ready)
                        .help(state.ready ? "Run it now" : state.note)
                }
                .padding(.top, 4)
            }
        }
        .padding(14).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .surface()
        .overlay { if next { RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.tan.opacity(0.55)) } }
        .onHover { hover = $0 }
        .animation(.easeOut(duration: 0.12), value: hover)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - What it can read: a map that zooms

extension Reach {
    /// The name of the place with open data under a point, as the data sources name where they reach: a national
    /// ground model's country, the United States, or Irish waters. Nil elsewhere, where only worldwide sources reach.
    static func place(lon: Double, lat: Double) -> String? {
        if let hit = national.first(where: { contains($0.ring, lon, lat) }) { return hit.name }
        if let hit = registers.first(where: { contains($0.ring, lon, lat) }) { return hit.name }
        if contains(unitedStates, lon, lat) { return "United States" }
        if let irish = sonar.last, contains(irish, lon, lat) { return "Irish waters" }
        return nil
    }

    /// The country the open data names under a point, as its middle and its width and height in degrees, so a small map
    /// can show the whole of it. Nil elsewhere.
    static func frame(lon: Double, lat: Double) -> (lon: Double, lat: Double, width: Double, height: Double)? {
        guard let ring = national.first(where: { contains($0.ring, lon, lat) })?.ring ?? (contains(unitedStates, lon, lat) ? unitedStates : nil) else { return nil }
        let lons = stride(from: 0, to: ring.count - 1, by: 2).map { ring[$0] }, lats = stride(from: 1, to: ring.count, by: 2).map { ring[$0] }
        guard let west = lons.min(), let east = lons.max(), let south = lats.min(), let north = lats.max() else { return nil }
        return ((west + east) / 2, (south + north) / 2, east - west, north - south)
    }

    /// Whether a ring of longitude, latitude pairs holds a point (the even-odd rule).
    static func contains(_ ring: [Double], _ lon: Double, _ lat: Double) -> Bool {
        var inside = false
        var j = ring.count - 2
        var i = 0
        while i + 1 < ring.count {
            let (xi, yi, xj, yj) = (ring[i], ring[i + 1], ring[j], ring[j + 1])
            if (yi > lat) != (yj > lat), lon < (xj - xi) * (lat - yi) / (yj - yi) + xi { inside.toggle() }
            j = i
            i += 2
        }
        return inside
    }
}
