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
