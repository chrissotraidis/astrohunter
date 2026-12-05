import AppKit
import SwiftUI

/// The Toolbox: what AstroHunter can do, what it can read, and how a search works (EASE_LOOP E4). Doing comes first; each
/// tab is a picture to press or drag first, and words second.
struct ToolboxView: View {
    enum Tab: String, CaseIterable {
        case start = "Start here", act = "Search", tools = "Tools", data = "What it can read", how = "How a search works"

        var icon: String {
            switch self {
            case .start: return "flag"
            case .act: return "bolt"
            case .tools: return "wrench.and.screwdriver"
            case .data: return "map"
            case .how: return "list.number"
            }
        }
    }

    @EnvironmentObject var app: AppState
    @EnvironmentObject var engine: Engine
    @AppStorage("toolboxPart") private var tab = Tab.start

    var body: some View {
        // The page is always a little taller than the window, so the scroll bar never comes and goes and nothing shifts sideways.
        GeometryReader { geo in
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 14) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Toolbox").font(.system(size: 26 * Theme.scale, weight: .bold))
                        Text("New here? Start here takes you from your first light curve to a search of your own. The rest is for when you know what you want.")
                            .font(.system(size: 14 * Theme.scale)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
                    }
                    // Pressing a tab, even the one already open, goes to its first page.
                    Segmented(choices: Tab.allCases.map { .init(value: $0, title: $0.rawValue, icon: $0.icon) },
                              pick: Binding(get: { tab }, set: { tab = $0; app.toolboxDetail = nil }))
                    Hairline()
                }
                Group {
                    switch tab {
                    case .start: StartHereTab()
                    case .act: ActTab()
                    case .tools: ToolsTab()
                    case .data: DataTab()
                    case .how: HowTab()
                    }
                }
                .id(tab).arrives()
            }
            .padding(.horizontal, 32).padding(.top, 24).padding(.bottom, 32)
            .frame(maxWidth: 940, alignment: .leading).frame(maxWidth: .infinity, minHeight: geo.size.height + 1, alignment: .top)
        }
        }
        .background(Theme.bg)
        .task(id: engine.ready) { await engine.loadConnections() }
    }
}

/// A row of small pills, one of them chosen. Used wherever a picture has more than one side to show.
struct Chips: View {
    let names: [String]
    @Binding var pick: Int

    var body: some View {
        HStack(spacing: 4) {
            ForEach(names.indices, id: \.self) { i in
                Button { pick = i } label: {
                    Text(names[i]).font(.system(size: 12.5 * Theme.scale, weight: .medium))
                        .foregroundStyle(pick == i ? .black : Theme.dim)
                        .padding(.horizontal, 12).frame(height: 27)
                        .background(Capsule().fill(pick == i ? Theme.tan : Theme.ink.opacity(0.06)))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
    }
}

/// A line that opens and closes what is under it.
private struct Disclosure<Content: View>: View {
    let title: String
    @State private var open = false
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button { withAnimation(.easeOut(duration: 0.15)) { open.toggle() } } label: {
                HStack(spacing: 6) {
                    Image(systemName: "chevron.right").font(.system(size: 8.5 * Theme.scale, weight: .bold)).rotationEffect(.degrees(open ? 90 : 0))
                    Text(title).font(.system(size: 12.5 * Theme.scale, weight: .medium))
                }
                .foregroundStyle(Theme.dim).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if open { content() }
        }
    }
}

private func caption(_ text: String) -> some View {
    Text(text).font(.system(size: 12 * Theme.scale)).foregroundStyle(Theme.faint).fixedSize(horizontal: false, vertical: true)
}

// MARK: - How a search works

/// Two real searches, stage by stage: TIC 1504460's two dips and WISE 0855−0714's motion.
private struct HowTab: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var setup: Setup
    @AppStorage("tourStage") private var stage = 0
    @State private var showTools = false

    var body: some View {
        let packs = ToolGuide.packs
        let at = min(max(stage, 0), packs.count - 1)
        let pack = packs[at]
        let flow = ToolGuide.workflows.first { $0.id == pack.flow }
        if !setup.toolsReady { SetupChecklist() }
        Text("Two real searches, TIC 1504460 and WISE 0855−0714. Step through them and try each picture.")
            .font(.system(size: 13.5 * Theme.scale)).foregroundStyle(Theme.dim)

        StageRail(stage: at) { stage = $0 }

        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(pack.title).font(.system(size: 20 * Theme.scale, weight: .bold))
                    Text(pack.summary).font(.system(size: 14 * Theme.scale)).foregroundStyle(Theme.text.opacity(0.86))
                        .fixedSize(horizontal: false, vertical: true)
                }
                SkyStageArt(stage: at).frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(16)
            .id(at).arrives()
            Hairline()
            // One row when it fits. In a narrow window or with large text, the two ends take a row each.
            let back = HStack(spacing: 10) {
                Button("Back") { stage = at - 1 }.buttonStyle(SecondaryButton()).disabled(at == 0)
                Text("Stage \(at + 1) of \(packs.count)").font(.system(size: 12.5 * Theme.scale)).foregroundStyle(Theme.faint).lineLimit(1)
            }
            let onward = HStack(spacing: 10) {
                Button { showTools = true } label: { Label("\(pack.tools.count) tool\(pack.tools.count == 1 ? "" : "s")", systemImage: "wrench.and.screwdriver") }
                    .buttonStyle(SecondaryButton()).help("The tools the agent uses at this stage")
                    // A stage can list a dozen tools, so the list scrolls rather than run off the window at larger text.
                    .popover(isPresented: $showTools, arrowEdge: .top) {
                        ScrollView { ToolList(pack: pack) }.frame(maxHeight: 520).fixedSize(horizontal: true, vertical: false).popoverSurface()
                    }
                if let flow, app.state(of: flow).ready {
                    Button(flow.id == "research" ? "Suggest a target" : "Run this stage") { app.run(flow) }.buttonStyle(SecondaryButton())
                        .help(flow.scope == .project ? "Runs on the open project." : "Starts a chat.")
                }
                if at < packs.count - 1 {
                    Button("Next: \(packs[at + 1].short)") { stage = at + 1 }.buttonStyle(PrimaryButton()).help(packs[at + 1].title)
                } else {
                    Button("Try it yourself") { Task { await app.startExample("tic-1504460") } }.buttonStyle(PrimaryButton())
                }
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) { back; Spacer(minLength: 10); onward }
                VStack(alignment: .leading, spacing: 8) { back; onward }
            }
            .padding(.horizontal, 16).padding(.vertical, 12)
        }
        .panel()

        Disclosure(title: "\(ToolGuide.rules.count) rules the tools enforce") {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(ToolGuide.rules, id: \.self) { rule in
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Image(systemName: "lock").font(.system(size: 11 * Theme.scale)).foregroundStyle(Theme.tan)
                        Text(rule).font(.system(size: 13 * Theme.scale)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading).panel(padding: 14)
        }
    }
}

/// The tools of one stage, in a small panel.
private struct ToolList: View {
    let pack: ToolGuide.Pack

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(pack.tools) { tool in
                VStack(alignment: .leading, spacing: 1) {
                    Text(tool.title).font(.system(size: 13 * Theme.scale, weight: .medium))
                    Text(tool.does).font(.system(size: 12 * Theme.scale)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
                }
                .help("The agent calls this tool \(tool.name)")
            }
        }
        .padding(16).frame(width: 340, alignment: .leading).foregroundStyle(Theme.text)
    }
}

/// The six stages as a row of numbered stops. Click one to go to it.
private struct StageRail: View {
    let stage: Int
    let pick: (Int) -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            ForEach(Array(ToolGuide.packs.enumerated()), id: \.offset) { index, pack in
                Button { pick(index) } label: {
                    VStack(spacing: 8) {
                        ZStack {
                            // The line to the neighbouring stops runs behind the number.
                            HStack(spacing: 0) {
                                Rectangle().fill(index == 0 ? Color.clear : index <= stage ? Theme.tan : Theme.line).frame(height: 2)
                                Rectangle().fill(index == ToolGuide.packs.count - 1 ? Color.clear : index < stage ? Theme.tan : Theme.line).frame(height: 2)
                            }
                            ZStack {
                                Circle().fill(index == stage ? Theme.tan : index < stage ? Theme.raised : Theme.bg)
                                Circle().strokeBorder(index <= stage ? Theme.tan : Theme.line, lineWidth: 1.5)
                                // Each stop carries its stage's drawing: dark on the current stop, tan on the ones behind it.
                                Glyph(name: pack.icon, size: 14 * Theme.scale, weight: .medium)
                                    .foregroundStyle(index == stage ? Color.black : index < stage ? Theme.tan : Theme.faint)
                            }
                            .frame(width: 34, height: 34)
                        }
                        Text("\(index + 1). \(pack.short)").font(.system(size: 12 * Theme.scale, weight: index == stage ? .semibold : .regular))
                            .foregroundStyle(index == stage ? Theme.text : Theme.dim).lineLimit(1)
                    }
                    .frame(maxWidth: .infinity).contentShape(Rectangle())
                }
                .buttonStyle(.plain).help(pack.title)
            }
        }
        .animation(Motion.ease(0.25), value: stage)
    }
}

// MARK: - Where the data reaches

/// Rough outlines of where each kind of open data reaches, as longitude and latitude pairs in a row.
enum Reach {
    /// The coastlines of the world, for the small locator maps.
    static let land: [[Double]] = {
        guard let url = Bundle.main.resourceURL?.appendingPathComponent("tour/world.json"), let data = try? Data(contentsOf: url) else { return [] }
        return (try? JSONSerialization.jsonObject(with: data)) as? [[Double]] ?? []
    }()

    /// Where the seafloor surveys reach, very roughly: US coasts and the Great Lakes (NOAA), and Irish waters (INFOMAR).
    static let sonar: [[Double]] = [
        [-92.2, 46.7, -84.5, 46.5, -83.5, 46.0, -79.8, 44.3, -76.2, 44.2, -76.4, 43.4, -79.2, 43.2, -79.0, 42.5, -83.3, 41.6, -82.8, 42.9,
         -84.7, 45.8, -87.5, 41.6, -88.0, 44.5, -87.0, 46.5],
        [-67.0, 44.8, -70.0, 42.0, -74.0, 40.0, -75.5, 35.0, -80.5, 31.0, -80.0, 25.0, -79.0, 25.0, -79.5, 31.0, -74.5, 35.0, -72.5, 39.5,
         -68.5, 41.5, -66.0, 44.5],
        [-81.8, 25.0, -82.8, 29.0, -85.5, 29.8, -89.5, 29.2, -94.0, 29.5, -97.3, 26.0, -96.5, 25.8, -93.5, 28.5, -89.5, 28.4, -85.5, 29.0,
         -83.5, 27.0, -82.0, 24.5],
        [-124.7, 48.4, -124.3, 42.0, -123.8, 39.5, -120.6, 34.5, -117.1, 32.5, -117.8, 32.3, -121.3, 34.3, -124.6, 39.5, -125.2, 42.0, -125.5, 48.3],
        [-11.0, 51.2, -6.0, 51.3, -5.5, 54.0, -6.0, 55.4, -8.0, 55.6, -10.8, 54.3, -11.2, 52.5],
    ]
    static let unitedStates: [Double] = [-124.6, 48.4, -95.1, 49.0, -88.0, 48.0, -82.5, 45.3, -82.4, 41.7, -79.0, 43.3, -76.5, 44.2, -71.5, 45.0, -69.2, 47.4,
                                         -67.0, 44.8, -70.7, 41.6, -74.0, 40.5, -75.5, 35.3, -81.0, 31.5, -80.0, 25.3, -81.8, 25.0, -82.8, 29.0, -85.5, 29.8,
                                         -89.5, 29.2, -94.0, 29.5, -97.3, 26.0, -101.5, 29.8, -103.2, 29.0, -106.5, 31.8, -111.0, 31.3, -114.8, 32.5,
                                         -117.1, 32.5, -120.6, 34.5, -123.8, 39.5, -124.3, 42.0]
    /// Countries whose national ground model the tools can fetch, in the order they were added.
    /// Where an official site register is open and read, so a find can be checked against the record: Norway's,
    /// Denmark's and Navarre's list every recorded site (Norway's leaves out sensitive ones), England's scheduled
    /// monuments only (discover.REGISTERS in the tools).
    static let registers: [(name: String, full: Bool, ring: [Double])] = [
        ("Norway", true, national.first { $0.name == "Norway" }?.ring ?? []),
        ("Denmark", true, [8.0, 55.0, 8.1, 56.6, 8.6, 57.1, 10.0, 57.6, 10.6, 57.75, 10.5, 57.2, 10.3, 56.5, 10.9, 56.4, 12.6, 56.1, 12.7, 55.6,
                           12.1, 54.9, 11.0, 54.6, 10.0, 54.8, 9.4, 54.8, 8.6, 54.9]),
        ("Navarre, Spain", true, national.first { $0.name == "Navarre, Spain" }?.ring ?? []),
        ("England", false, national.first { $0.name == "England" }?.ring ?? []),
    ]

    static let national: [(name: String, ring: [Double])] = [
        ("England", [-5.8, 50.0, -4.2, 50.3, -3.0, 50.6, -1.0, 50.7, 1.4, 51.1, 1.8, 52.6, 0.3, 53.5, -0.1, 54.5, -1.6, 55.65, -2.1, 55.85, -3.1, 55.05,
                     -3.6, 54.5, -3.1, 53.35, -2.95, 52.0, -2.65, 51.6, -3.6, 51.2, -4.6, 51.1]),
        ("the Netherlands", [3.3, 51.4, 3.4, 51.2, 5.8, 51.0, 6.0, 50.75, 6.2, 51.4, 6.9, 51.9, 7.25, 53.2, 6.9, 53.6, 4.8, 53.4, 4.5, 52.5, 3.9, 51.9]),
        ("France", [-4.9, 48.4, -1.6, 48.7, -1.4, 49.75, 1.6, 50.95, 2.55, 51.1, 4.2, 49.95, 6.4, 49.5, 8.25, 48.95, 7.6, 47.55, 6.9, 47.35, 6.0, 46.2,
                    7.05, 45.9, 6.6, 45.1, 7.6, 43.8, 6.2, 43.05, 3.1, 43.0, 3.2, 42.4, -1.8, 43.35, -1.2, 46.0, -2.6, 47.3]),
        ("Flanders", [2.55, 51.09, 3.37, 51.37, 4.24, 51.37, 5.04, 51.49, 5.85, 51.16, 5.9, 50.75, 5.1, 50.71, 4.3, 50.69, 3.2, 50.71, 2.6, 50.8]),
        ("Norway", [4.6, 58.0, 7.0, 57.9, 11.8, 58.9, 12.6, 60.0, 12.2, 63.5, 14.5, 65.5, 16.5, 68.5, 20.5, 69.0, 26.0, 69.9, 31.2, 70.4, 28.0, 71.2,
                    20.0, 70.3, 13.5, 68.3, 10.5, 64.5, 4.8, 62.0]),
        ("Estonia", [21.7, 57.9, 23.3, 57.5, 26.5, 57.5, 27.4, 57.5, 28.2, 59.4, 26.0, 59.7, 23.4, 59.5, 21.7, 58.9]),
        ("Switzerland", [5.95, 46.13, 6.8, 45.83, 7.9, 45.9, 9.0, 45.82, 10.5, 46.5, 10.45, 46.95, 9.5, 47.55, 8.6, 47.82, 7.5, 47.6, 6.0, 46.6]),
        ("Navarre, Spain", [-1.79, 43.31, -1.39, 43.27, -0.72, 42.92, -0.85, 42.79, -1.2, 42.55, -1.3, 42.3, -1.4, 41.91, -1.85, 42.0, -1.9, 42.3,
                            -2.25, 42.45, -2.5, 42.6, -2.4, 42.9, -2.0, 43.0]),
        ("Basque Country, Spain", [-3.45, 43.24, -3.15, 43.35, -2.75, 43.45, -2.2, 43.32, -1.79, 43.39, -1.73, 43.30, -2.05, 43.05, -2.25, 42.9,
                                   -2.4, 42.65, -2.6, 42.48, -2.9, 42.55, -3.1, 42.75, -3.3, 42.9]),
        ("Bavaria", [9.0, 50.1, 9.9, 50.6, 11.0, 50.5, 12.1, 50.3, 12.5, 49.9, 12.4, 49.7, 13.0, 49.3, 13.8, 48.8, 13.5, 48.6, 13.0, 48.3, 12.9, 47.7,
                     13.0, 47.5, 12.2, 47.6, 11.0, 47.4, 10.2, 47.3, 9.5, 47.55, 10.1, 48.0, 10.1, 48.5, 10.4, 48.7, 10.2, 49.3, 9.5, 49.6]),
        ("Saxony", [11.9, 50.4, 12.3, 50.2, 12.9, 50.4, 13.5, 50.6, 14.0, 50.8, 14.3, 50.9, 14.8, 50.8, 15.0, 51.0, 14.95, 51.4, 14.7, 51.6, 14.0, 51.5,
                    13.2, 51.6, 12.6, 51.5, 12.2, 51.3, 12.15, 51.0, 11.9, 50.6]),
        ("Czechia", [12.09, 50.25, 12.5, 50.4, 13.0, 50.6, 14.3, 51.05, 15.0, 51.0, 15.4, 50.8, 16.3, 50.65, 16.9, 50.45, 17.7, 50.3, 18.5, 49.95, 18.85, 49.5,
                     17.6, 48.8, 16.9, 48.6, 16.0, 48.75, 15.0, 49.0, 14.7, 48.6, 13.8, 48.75, 13.3, 49.1, 12.6, 49.5, 12.4, 49.9]),
        ("Canada", [-141.0, 60.0, -141.0, 69.6, -110.0, 68.5, -95.0, 68.5, -80.0, 63.0, -64.0, 60.0, -55.0, 53.0, -52.4, 47.8, -53.0, 46.5, -59.5, 45.6, -65.9, 43.3, -66.9, 44.4,
                    -67.8, 45.6, -71.5, 45.0, -74.7, 45.0, -76.4, 44.2, -79.1, 43.1, -82.6, 41.7, -82.4, 43.0, -84.6, 46.5, -89.6, 48.0, -95.2, 49.0,
                    -123.3, 49.0, -123.0, 48.2, -124.9, 48.2, -133.0, 54.5, -130.0, 56.0]),
        ("Shizuoka, Japan", [137.47, 34.58, 138.25, 34.58, 138.75, 34.58, 138.85, 34.60, 139.18, 34.85, 139.18, 35.25, 138.95, 35.33, 138.75, 35.45,
                             138.55, 35.65, 138.20, 35.50, 137.90, 35.20, 137.47, 34.95]),
        ("North Rhine-Westphalia", [5.87, 51.05, 6.1, 50.75, 6.4, 50.32, 6.8, 50.32, 7.2, 50.55, 7.9, 50.6, 8.2, 50.9, 8.6, 51.3, 9.15, 51.45, 9.45, 51.65,
                                    8.9, 52.05, 8.7, 52.5, 7.95, 52.35, 7.0, 52.25, 6.7, 51.9, 5.95, 51.75]),
        ("Scotland", [-5.1, 54.6, -3.1, 54.95, -2.05, 55.8, -1.6, 55.9, -2.5, 56.3, -1.75, 57.6, -3.0, 58.7, -5.0, 58.65, -6.3, 57.6, -7.7, 57.0,
                      -7.6, 56.8, -6.4, 56.2, -5.8, 55.3]),
        ("Wales", [-5.35, 51.75, -4.9, 51.6, -4.1, 51.55, -3.35, 51.38, -2.65, 51.6, -2.7, 52.0, -3.1, 52.35, -3.05, 52.9, -2.75, 52.95, -3.0, 53.3,
                   -3.4, 53.35, -4.3, 53.45, -4.7, 53.3, -4.75, 52.8, -4.1, 52.6, -4.15, 52.25, -4.65, 52.1]),
        ("Slovenia", [13.65, 45.6, 13.9, 45.45, 14.6, 45.5, 15.3, 45.45, 15.7, 45.8, 15.6, 46.2, 16.3, 46.4, 16.6, 46.5, 16.1, 46.85, 15.0, 46.65,
                      14.5, 46.42, 13.7, 46.53, 13.4, 46.35, 13.65, 46.15, 13.5, 45.95]),
        ("New Zealand", [172.6, -34.4, 174.9, -36.1, 178.6, -37.6, 178.0, -39.3, 176.9, -40.2, 175.2, -41.7, 174.2, -41.8, 174.0, -42.5, 173.0, -43.8,
                         171.2, -44.9, 170.6, -46.0, 169.0, -46.7, 166.4, -46.0, 167.0, -45.0, 168.4, -44.0, 170.8, -42.8, 172.1, -40.8, 173.1, -40.8,
                         174.6, -39.9, 173.7, -39.2, 174.6, -38.0, 173.1, -35.2]),
    ]
}

private struct DataTab: View {
    @EnvironmentObject var app: AppState
    @State private var online: [String: Bool] = [:]
    /// Services whose main address answers while a second part some tools need does not.
    @State private var partly: Set<String> = []
    @State private var checked: Date?
    @State private var checking = false
    @EnvironmentObject private var appState: AppState
    private var open: String? {
        get { appState.toolboxDetail }
        nonmutating set { appState.toolboxDetail = newValue }
    }
    @State private var asking: ToolGuide.DataSource?
    /// A position clicked on the sky map.
    @State private var picked: (ra: Double, dec: Double)?
    @EnvironmentObject private var store: ProjectStore

    /// The sources that reach the picked position: MAST only where TESS has looked, every other source everywhere.
    private var shown: [ToolGuide.DataSource] {
        guard let picked, TESSCoverage.sectors(ra: picked.ra, dec: picked.dec) == 0 else { return ToolGuide.allSources }
        return ToolGuide.allSources.filter { $0.name != "MAST" }
    }

    var body: some View {
        Group {
            if let source = ToolGuide.allSources.first(where: { $0.name == open }) {
                page(source)
            } else {
                overview
            }
        }
        .task { await probe() }
        .confirmationDialog(asking.map { "Ask the agent about \($0.name)?" } ?? "", isPresented: Binding(get: { asking != nil }, set: { if !$0 { asking = nil } }),
                            titleVisibility: .visible) {
            Button("Start a chat") { if let asking { app.askGeneral(asking.ask) }; asking = nil }
            Button("Cancel", role: .cancel) { asking = nil }
        } message: {
            Text(asking.map { "This starts a new chat that asks: \"\($0.ask)\" It uses your AI model." } ?? "")
        }
    }

    @ViewBuilder private var overview: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text("All of it is public and needs no account. Click the sky to see what reaches a position, or press a source to see what AstroHunter takes from it.")
                .font(.system(size: 13.5 * Theme.scale)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            if let checked {
                let up = online.filter { $0.value && !partly.contains($0.key) }.count
                Text("\(up) of \(ToolGuide.allSources.count) online at \(checked.formatted(date: .omitted, time: .shortened))")
                    .font(.system(size: 11.5 * Theme.scale)).foregroundStyle(up == ToolGuide.allSources.count ? Theme.faint : Theme.amber)
            }
            Button { Task { await probe() } } label: { Label(checking ? "Checking…" : "Check status", systemImage: "arrow.clockwise") }
                .buttonStyle(SecondaryButton()).disabled(checking)
                .help("Sends a small test request to each service from this Mac.")
        }
        VStack(alignment: .leading, spacing: 10) {
            SkyMap(dots: NewSkyProjectView.targets(of: store.projects),
                   chosen: picked.map { SkyMap.Dot(name: "", ra: $0.ra, dec: $0.dec) }) { ra, dec in
                withAnimation(Motion.ease(0.15)) { picked = (ra, dec) }
            }
            .frame(maxWidth: .infinity)
            caption("Shaded: where TESS has taken images, through sector \(TESSCoverage.lastSector), brighter where it looked more often. NEOWISE, the catalogues and the papers reach the whole sky. Dots: your projects' stars. Click the sky to see what reaches a position.")
        }
        if let picked {
            HStack(spacing: 10) {
                Image(systemName: "star.circle").foregroundStyle(Theme.tan)
                Text(String(format: "RA %.2f°, Dec %+.2f°: ", picked.ra, picked.dec).replacingOccurrences(of: "-", with: "−")
                     + (TESSCoverage.sectors(ra: picked.ra, dec: picked.dec) > 0 ? "\(shown.count) sources reach it." : "TESS has not looked here. \(shown.count) sources reach it."))
                    .font(.system(size: 13.5 * Theme.scale, weight: .medium)).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                Button("Start a project here") { app.startProject(at: String(format: "%.4f %+.4f", picked.ra, picked.dec)) }.buttonStyle(PrimaryButton())
                Button("Show all") { withAnimation(Motion.ease(0.15)) { self.picked = nil } }.buttonStyle(SecondaryButton())
            }
            .padding(12).panel(radius: 12)
        }
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 250), spacing: 10, alignment: .top)], alignment: .leading, spacing: 10) {
            ForEach(shown) { source in tile(source) }
        }
        Disclosure(title: "Not read yet, and why (\(ToolGuide.notYet.count))") {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(ToolGuide.notYet, id: \.0) { item in
                    (Text(item.0).fontWeight(.medium).foregroundColor(Theme.text) + Text("  " + item.1).foregroundColor(Theme.dim))
                        .font(.system(size: 12.5 * Theme.scale)).fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading).panel(padding: 14)
        }
    }

    private func tile(_ source: ToolGuide.DataSource) -> some View {
        Button { open = source.name } label: {
            HStack(spacing: 10) {
                thumb(source).frame(width: 52, height: 40).clipShape(RoundedRectangle(cornerRadius: 6))
                VStack(alignment: .leading, spacing: 2) {
                    Text(source.name).font(.system(size: 12.5 * Theme.scale, weight: .semibold)).lineLimit(2).multilineTextAlignment(.leading)
                    Text(source.reach).font(.system(size: 11 * Theme.scale)).foregroundStyle(Theme.faint).lineLimit(1)
                }
                Spacer(minLength: 0)
                dot(source)
            }
            .padding(10).frame(maxWidth: .infinity, minHeight: 58, alignment: .leading)
            .panel(radius: 12).contentShape(Rectangle())
        }
        .buttonStyle(CardButton())
        .accessibilityLabel("\(source.name), \(source.reach), \(word(source))")
    }

    private func word(_ source: ToolGuide.DataSource) -> String {
        let state = online[source.name]
        return state == true && partly.contains(source.name) ? "Partly online" : state == true ? "Online" : state == false ? "Not answering" : "Checking"
    }

    private func dot(_ source: ToolGuide.DataSource) -> some View {
        let state = online[source.name]
        let part = state == true && partly.contains(source.name)
        return Circle().fill(part || state == false ? Theme.amber : state == true ? Theme.green : Theme.faint).frame(width: 8, height: 8)
            .help(part ? source.alsoNote
                  : state == false ? "This service did not reply. Tools that use it will fail until it is back, or until this Mac is online."
                  : state == true ? "This service replied to a test request from this Mac."
                  : "Waiting for this service to reply to a test request.")
    }

    /// One service: a large picture made from its data, what AstroHunter takes, where it reaches, and one thing to try.
    @ViewBuilder private func page(_ source: ToolGuide.DataSource) -> some View {
        Button { open = nil } label: { Label("All public data", systemImage: "chevron.left") }.buttonStyle(SecondaryButton())
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: 24) {
                art(source).frame(width: 440)
                facts(source).frame(minWidth: 280, idealWidth: 340, maxWidth: .infinity, alignment: .leading)
            }
            VStack(alignment: .leading, spacing: 16) {
                art(source).frame(maxWidth: 440)
                facts(source)
            }
        }
    }

    private func facts(_ source: ToolGuide.DataSource) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text(source.name).font(.system(size: 22 * Theme.scale, weight: .bold)).fixedSize(horizontal: false, vertical: true)
                Text(source.what).font(.system(size: 14 * Theme.scale)).foregroundStyle(Theme.text.opacity(0.86)).fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 8) {
                dot(source)
                Text(word(source)).font(.system(size: 12.5 * Theme.scale)).foregroundStyle(Theme.dim)
                if online[source.name] == true, partly.contains(source.name) {
                    Text(source.alsoNote).font(.system(size: 12 * Theme.scale)).foregroundStyle(Theme.faint).fixedSize(horizontal: false, vertical: true)
                }
            }
            fact("AstroHunter takes", source.gives)
            fact("It reaches", source.reach)
            fact("Used for", source.usedFor.components(separatedBy: " · ").joined(separator: ", "))
            if !source.ask.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Try it").font(.system(size: 12 * Theme.scale, weight: .semibold)).foregroundStyle(Theme.faint)
                    Text("“\(source.ask)”").font(.system(size: 13.5 * Theme.scale)).italic().foregroundStyle(Theme.text.opacity(0.9))
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 12) {
                        Button { asking = source } label: { Label("Ask the agent…", systemImage: "bubble.left") }.buttonStyle(PrimaryButton())
                        if let url = URL(string: source.url) {
                            Link(destination: url) { Label(url.host ?? source.url, systemImage: "arrow.up.right") }
                                .font(.system(size: 12.5 * Theme.scale)).foregroundStyle(Theme.accent)
                        }
                    }
                }
                .padding(.top, 2)
            }
        }
    }

    private func fact(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.system(size: 12 * Theme.scale, weight: .semibold)).foregroundStyle(Theme.faint)
            Text(text).font(.system(size: 13.5 * Theme.scale)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder private func thumb(_ source: ToolGuide.DataSource) -> some View {
        if let image = source.image.hasPrefix("start:") ? StartingPoints.image(named: String(source.image.dropFirst(6)))
                                                        : (source.image.isEmpty ? nil : Tour.image(source.image)) {
            Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
        } else {
            Rectangle().fill(Theme.side).overlay(
                Image(systemName: Self.symbol(source)).font(.system(size: 16 * Theme.scale)).foregroundStyle(Theme.tan.opacity(0.85)))
        }
    }

    @ViewBuilder private func art(_ source: ToolGuide.DataSource) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if Tour.image(source.image) == nil, !source.image.hasPrefix("start:") {
                RoundedRectangle(cornerRadius: 12).fill(Theme.side).frame(height: 220)
                    .overlay(Image(systemName: Self.symbol(source)).font(.system(size: 54 * Theme.scale, weight: .light)).foregroundStyle(Theme.tan.opacity(0.8)))
            } else if let image = source.image.hasPrefix("start:")
                        ? StartingPoints.image(named: String(source.image.dropFirst(6))) : Tour.image(source.image) {
                Image(nsImage: image).resizable().aspectRatio(contentMode: .fit).clipShape(RoundedRectangle(cornerRadius: 12))
                    .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.line))
            }
            if !source.caption.isEmpty { caption(source.caption) }
        }
    }

    /// The drawing for a source that has no picture of its own data.
    private static func symbol(_ source: ToolGuide.DataSource) -> String {
        ["papers": "books.vertical", "records": "doc.text", "planets": "circle.circle", "asteroids": "smallcircle.filled.circle"][source.image] ?? "building.columns"
    }

    private func probe() async {
        guard !checking else { return }
        checking = true
        online = [:]
        partly = []
        /// Whether an address answers a small request within twelve seconds.
        @Sendable func answers(_ address: String) async -> Bool {
            guard let url = URL(string: address) else { return false }
            var request = URLRequest(url: url)
            request.timeoutInterval = 12
            request.setValue("astrohunter/0.2 (https://github.com/chrissotraidis/astrohunter)", forHTTPHeaderField: "User-Agent")
            let code = ((try? await URLSession.shared.data(for: request))?.1 as? HTTPURLResponse)?.statusCode ?? 0
            return (200..<400).contains(code)
        }
        await withTaskGroup(of: (String, Bool, Bool).self) { group in
            for source in ToolGuide.allSources {
                group.addTask {
                    // The service is up when its address, or any mirror the tools fall back to, answers.
                    var main = false
                    for address in [source.probe] + source.mirrors where !main { main = await answers(address) }
                    // The second part is up when any of its addresses answers.
                    var second = source.alsoProbe.isEmpty
                    for address in source.alsoProbe where !second { second = await answers(address) }
                    return (source.name, main, second)
                }
            }
            for await (name, ok, second) in group {
                online[name] = ok
                if ok, !second { partly.insert(name) }
            }
        }
        checked = Date()
        checking = false
    }
}

// MARK: - More tools

struct MoreTools: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var engine: Engine
    @State private var name = ""
    @State private var command = ""
    @State private var adding = false

    private var known: [(String, ToolGuide.Addon)] {
        engine.plugins.compactMap { id in ToolGuide.addons[id].map { (id, $0) } }
    }
    private var others: [String] { engine.plugins.filter { ToolGuide.addons[$0] == nil } }

    var body: some View {
      VStack(alignment: .leading, spacing: 12) {
        if !engine.connectionsRead {
            HStack(spacing: 8) {
                TransitIndicator()
                Text("Reading your Codex setup").font(.system(size: 13 * Theme.scale)).foregroundStyle(Theme.dim)
            }
        } else if known.isEmpty {
            Text("Nothing else is connected in Codex on this Mac.").font(.system(size: 13 * Theme.scale)).foregroundStyle(Theme.faint)
        } else {
            Text("Ask in any chat and the agent uses the app, with the access you gave it in Codex. Each card has a request to try.")
                .font(.system(size: 13 * Theme.scale)).foregroundStyle(Theme.dim).lineSpacing(2).fixedSize(horizontal: false, vertical: true)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 300), spacing: 10, alignment: .top)], alignment: .leading, spacing: 10) {
                ForEach(known, id: \.0) { id, addon in
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(alignment: .center, spacing: 12) {
                            // The app's own icon, from its plugin on this Mac; a drawn one where it ships none.
                            if let icon = PluginIcons.icon(id) {
                                Image(nsImage: icon).resizable().interpolation(.high).aspectRatio(contentMode: .fit)
                                    .frame(width: 32, height: 32).clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                                    .accessibilityHidden(true)
                            } else {
                                IconTile(name: addon.icon, size: 32)
                            }
                            VStack(alignment: .leading, spacing: 2) {
                                Text(addon.title).font(.system(size: 13.5 * Theme.scale, weight: .semibold))
                                Text(addon.use).font(.system(size: 12.5 * Theme.scale)).foregroundStyle(Theme.dim)
                                    .fixedSize(horizontal: false, vertical: true).multilineTextAlignment(.leading)
                            }
                            Spacer(minLength: 0)
                        }
                        Button { app.draft(addon.tryIt, about: "A request to try with \(addon.title)") } label: {
                            HStack(spacing: 8) {
                                Text("“\(addon.tryIt)”").font(.system(size: 12.5 * Theme.scale)).multilineTextAlignment(.leading)
                                    .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                                Label("Try in a chat", systemImage: "arrow.right").labelStyle(.titleAndIcon)
                                    .font(.system(size: 12 * Theme.scale, weight: .medium)).foregroundStyle(Theme.tan).fixedSize()
                            }
                            .padding(.horizontal, 10).padding(.vertical, 8).frame(maxWidth: .infinity, alignment: .leading)
                            .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Theme.ink.opacity(0.05)))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(CardButton())
                        .help("Opens a new chat with this request in the message box. Nothing is sent until you press Return.")
                    }
                    .padding(12).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .panel(radius: 12)
                }
            }
        }

        ForEach(app.toolServers) { server in
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(server.name).font(.system(size: 13 * Theme.scale, weight: .medium))
                    Text(server.command).font(.system(size: 12 * Theme.scale, design: .monospaced)).foregroundStyle(Theme.dim).lineLimit(1)
                }
                Spacer()
                if let found = engine.connections.first(where: { $0.name == server.key }) {
                    Badge(text: found.tools == 0 ? "No tools found" : "\(found.tools) tools", color: found.tools == 0 ? Theme.amber : Theme.green)
                }
                Button("Remove") {
                    app.toolServers.removeAll { $0 == server }
                    Task { await app.boot() }
                }
                .buttonStyle(SecondaryButton())
            }
            .panel(padding: 12, radius: 12)
        }

        HStack(spacing: 12) {
            Button { adding = true } label: { Label("Add a tool server…", systemImage: "plus") }.buttonStyle(SecondaryButton())
                .popover(isPresented: $adding, arrowEdge: .top) { addForm.popoverSurface() }
            if !engine.connections.isEmpty || !others.isEmpty {
                Disclosure(title: "\(others.count) other plugins, \(engine.connections.count) tool servers") {
                    VStack(alignment: .leading, spacing: 8) {
                        if !others.isEmpty {
                            Text(others.joined(separator: ", ")).font(.system(size: 12.5 * Theme.scale)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
                        }
                        VStack(spacing: 0) {
                            ForEach(Array(engine.connections.enumerated()), id: \.element.id) { index, server in
                                if index > 0 { Hairline() }
                                HStack(spacing: 12) {
                                    Text(server.name).font(.system(size: 12.5 * Theme.scale, design: .monospaced))
                                    Spacer()
                                    Text(server.tools == 0 ? "Starts when used" : "\(server.tools) tools").font(.system(size: 12.5 * Theme.scale)).foregroundStyle(Theme.dim)
                                }
                                .padding(.horizontal, 14).padding(.vertical, 10)
                            }
                        }
                        .panel(radius: 10)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
      }
    }

    /// A tool server's name and the command that starts it.
    private var addForm: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("A tool server is a small program that gives the agent a new ability. Adding one restarts the engine, which stops running work.")
                .font(.system(size: 12.5 * Theme.scale)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
            TextField("Name", text: $name).field()
            TextField("Command, such as: uvx my-gis-server", text: $command).field()
            HStack {
                Spacer()
                Button("Add") {
                    app.toolServers.append(ToolServer(name: name.trimmingCharacters(in: .whitespaces), command: command.trimmingCharacters(in: .whitespaces)))
                    name = ""
                    command = ""
                    adding = false
                    Task { await app.boot() }
                }
                .buttonStyle(PrimaryButton())
                .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty || command.trimmingCharacters(in: .whitespaces).isEmpty
                          || app.toolServers.contains { $0.name == name.trimmingCharacters(in: .whitespaces) })
            }
        }
        .font(.system(size: 13 * Theme.scale)).padding(16).frame(width: 380).foregroundStyle(Theme.text)
    }
}
