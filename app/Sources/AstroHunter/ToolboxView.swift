import AppKit
import SwiftUI

/// The Toolbox: what AstroHunter can do, what it can read, and how a search works (EASE_LOOP E4). Doing comes first; each
/// tab is a picture to press or drag first, and words second.
struct ToolboxView: View {
    enum Tab: String, CaseIterable {
        case act = "Do something", data = "What it can read", how = "How a search works"

        var icon: String { self == .act ? "bolt" : self == .data ? "map" : "list.number" }
    }

    @EnvironmentObject var app: AppState
    @EnvironmentObject var engine: Engine
    @AppStorage("toolboxPart") private var tab = Tab.act

    var body: some View {
        // The page is always a little taller than the window, so the scroll bar never comes and goes and nothing shifts sideways.
        GeometryReader { geo in
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 14) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Toolbox").font(.system(size: 26 * Theme.scale, weight: .bold))
                        Text("Start a search or any step of one, see the open data the \(ToolGuide.toolCount) tools read, and how a search works.")
                            .font(.system(size: 14 * Theme.scale)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
                    }
                    // Pressing a tab, even the one already open, goes to its first page.
                    Segmented(choices: Tab.allCases.map { .init(value: $0, title: $0.rawValue, icon: $0.icon) },
                              pick: Binding(get: { tab }, set: { tab = $0; app.toolboxDetail = nil }))
                    Hairline()
                }
                Group {
                    switch tab {
                    case .act: ActTab()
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
private struct Chips: View {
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

/// One real search, stage by stage: Monks Mound at Cahokia, run as a test on a site everyone knows.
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
        Text("One real search, at Cahokia in Illinois. Step through it and try each picture.")
            .font(.system(size: 13.5 * Theme.scale)).foregroundStyle(Theme.dim)

        StageRail(stage: at) { stage = $0 }

        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(pack.title).font(.system(size: 20 * Theme.scale, weight: .bold))
                    Text(pack.summary).font(.system(size: 14 * Theme.scale)).foregroundStyle(Theme.text.opacity(0.86))
                        .fixedSize(horizontal: false, vertical: true)
                }
                StageArt(stage: at).frame(maxWidth: .infinity, alignment: .leading)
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
                Button { showTools = true } label: { Label("\(pack.tools.count) tools", systemImage: "wrench.and.screwdriver") }
                    .buttonStyle(SecondaryButton()).help("The tools the agent uses at this stage")
                    .popover(isPresented: $showTools, arrowEdge: .top) { ToolList(pack: pack).popoverSurface() }
                if let flow, app.state(of: flow).ready {
                    Button(flow.id == "choose" ? "Pick a place on the map" : "Run this stage") { app.run(flow) }.buttonStyle(SecondaryButton())
                        .help(flow.id == "choose" ? "Opens New project with the map." : flow.scope == .project ? "Runs on the open project." : "Starts a chat.")
                }
                if at < packs.count - 1 {
                    Button("Next: \(packs[at + 1].short)") { stage = at + 1 }.buttonStyle(PrimaryButton()).help(packs[at + 1].title)
                } else {
                    Button("Try it yourself") { app.startProject(from: StartingPoints.all[0]) }.buttonStyle(PrimaryButton())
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

/// The picture for each stage, made from the Cahokia run and the open data behind it. Each has something to press or drag.
private struct StageArt: View {
    let stage: Int

    var body: some View {
        switch stage {
        case 0: ChooseArt()
        case 1:
            VStack(alignment: .leading, spacing: 8) {
                ForestReveal(animateIn: false).frame(maxWidth: 640)
                caption("Drag the handle. The same laser points at Serpent Mound, Ohio: first the treetops, then only the ground.")
            }
        case 2: TileBoard()
        case 3: ChecksArt()
        case 4: PapersArt().frame(maxWidth: 640)
        default: RecordArt().frame(maxWidth: 640)
        }
    }
}

/// Where a search can go: the places open lidar reaches, and what is already on record at one of them.
private struct ChooseArt: View {
    @EnvironmentObject var app: AppState
    @State private var side = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Chips(names: ["Where lidar is open", "What is on record"], pick: $side)
            if side == 0 {
                CoverageMap(surveys: app.surveys.map(\.box))
                caption("Shaded: lidar the tools can fetch with no account. Dots: surveys flown for archaeology. Click anywhere to start a project there.")
            } else {
                if let image = Tour.image("data-wikidata") {
                    Image(nsImage: image).resizable().aspectRatio(contentMode: .fit).clipShape(RoundedRectangle(cornerRadius: 12))
                        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.line)).frame(maxWidth: 640)
                }
                caption("Each dot is a site already on record within about 24 km of Cahokia.")
            }
        }
        .task { await app.loadSurveys() }
    }
}

/// The six tiles of the Cahokia run. Click one to read what the agent wrote about it.
private struct TileBoard: View {
    private struct Spot: Identifiable {
        let id: String, wide: CGFloat, verdict: String, note: String
    }

    private let rows: [[Spot]] = [
        [Spot(id: "r000c000", wide: 500, verdict: "built", note: "Corner of a large terraced platform mound. Also a modern path and track, and a natural channel across the top."),
         Spot(id: "r000c001", wide: 500, verdict: "built", note: "North face of the mound: flat rectangular summit and gullied slopes. A small round mound at lower right."),
         Spot(id: "r000c002", wide: 175, verdict: "nothing", note: "Plough striping only. The black strip is outside the survey, which is not the same as empty ground.")],
        [Spot(id: "r001c000", wide: 500, verdict: "built", note: "West side of the mound and its lower terrace. A modern road runs along the bottom."),
         Spot(id: "r001c001", wide: 500, verdict: "built", note: "South part of the mound: the broad first terrace, and a dotted line up the centre that looks like modern stairs."),
         Spot(id: "r001c002", wide: 175, verdict: "possible", note: "A broad low rise with no clear edges. A modern path and road cross it.")],
    ]
    @State private var picked = "r001c001"

    private func color(_ verdict: String) -> Color {
        verdict == "built" ? Theme.accent : verdict == "possible" ? Theme.amber : Theme.faint
    }

    var body: some View {
        let spot = rows.joined().first { $0.id == picked } ?? rows[0][0]
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: 20) {
                board.frame(width: 470)
                note(spot).frame(minWidth: 230, idealWidth: 300, maxWidth: .infinity, alignment: .leading)
            }
            VStack(alignment: .leading, spacing: 12) {
                board.frame(maxWidth: 470)
                note(spot)
            }
        }
    }

    private var board: some View {
        GeometryReader { geo in
            let unit = (geo.size.width - 6) / 1175
            VStack(spacing: 4) {
                ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                    HStack(spacing: 4) {
                        ForEach(row) { tile in
                            Button { picked = tile.id } label: {
                                Group {
                                    if let image = Tour.image("tile-" + tile.id) { Image(nsImage: image).resizable() } else { Theme.side }
                                }
                                .frame(width: tile.wide * unit, height: 500 * unit)
                                .overlay(Rectangle().strokeBorder(picked == tile.id ? Color.white : color(tile.verdict),
                                                                  lineWidth: picked == tile.id ? 3 : 1.5))
                            }
                            .buttonStyle(.plain).help("Tile \(tile.id): \(tile.verdict)").accessibilityLabel("Tile \(tile.id)")
                        }
                    }
                }
            }
        }
        .aspectRatio(1175.0 / 1003.0, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    private func note(_ spot: Spot) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            caption("Press a tile to read the agent's note.")
            Badge(text: spot.verdict == "built" ? "Looks built" : spot.verdict.capitalized, color: color(spot.verdict))
            Text("“\(spot.note)”").font(.system(size: 15 * Theme.scale)).foregroundStyle(Theme.text.opacity(0.92)).lineSpacing(4)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// The three tests on a find, one at a time.
private struct ChecksArt: View {
    @State private var check = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Chips(names: ["Slice", "Second opinion", "Open maps"], pick: $check)
            switch check {
            case 0: SliceBoard()
            case 1:
                HStack(alignment: .top, spacing: 16) {
                    if let tile = Tour.image("tile-r001c001") {
                        Image(nsImage: tile).resizable().aspectRatio(contentMode: .fit).frame(width: 240).clipShape(RoundedRectangle(cornerRadius: 10))
                    }
                    VStack(alignment: .leading, spacing: 12) {
                        Text("“…distinct rectilinear terraces, sharp artificial slope breaks, and flat platforms…”")
                            .font(.system(size: 15 * Theme.scale)).italic().foregroundStyle(Theme.text.opacity(0.92)).lineSpacing(4)
                            .fixedSize(horizontal: false, vertical: true)
                        result("A different model agrees", "Claude Sonnet 5.5 saw the tile, and not the first model's note.")
                    }
                }
            default:
                VStack(alignment: .leading, spacing: 10) {
                    if let image = Tour.image("data-osm") {
                        Image(nsImage: image).resizable().aspectRatio(contentMode: .fit).clipShape(RoundedRectangle(cornerRadius: 10))
                            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Theme.line)).frame(maxWidth: 560)
                    }
                    result("Already on the map", "Open maps show 14 modern features within 150 m, and Monks Mound itself.")
                }
            }
        }
    }

    private func result(_ title: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "checkmark.circle.fill").font(.system(size: 14 * Theme.scale)).foregroundStyle(Theme.green).padding(.top, 1)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 13 * Theme.scale, weight: .semibold))
                Text(text).font(.system(size: 12.5 * Theme.scale)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// The ground at Monks Mound and the highest laser returns above it, on a 2 m grid, so a slice can be cut anywhere.
private enum SliceData {
    static let grid: (cols: Int, rows: Int, cell: Double, base: Double, ground: [UInt16], top: [UInt16])? = {
        guard let url = Bundle.main.resourceURL?.appendingPathComponent("tour/slice.bin"), let data = try? Data(contentsOf: url), data.count > 8 else { return nil }
        let words = data.withUnsafeBytes { Array($0.bindMemory(to: UInt16.self)) }.map { UInt16(littleEndian: $0) }
        let cols = Int(words[0]), rows = Int(words[1]), n = cols * rows
        guard words.count >= 4 + 2 * n else { return nil }
        return (cols, rows, Double(words[2]) / 100, Double(words[3]) / 10, Array(words[4..<4 + n]), Array(words[4 + n..<4 + 2 * n]))
    }()

    /// Heights of the ground and of the highest return along a line, in metres above the lowest ground, and the line's length.
    static func cut(from a: CGPoint, to b: CGPoint, samples: Int = 140) -> (ground: [Double], top: [Double], length: Double)? {
        guard let g = grid else { return nil }
        func at(_ values: [UInt16], _ x: Double, _ y: Double) -> Double {
            let c = min(max(Int(x * Double(g.cols - 1)), 0), g.cols - 1), r = min(max(Int(y * Double(g.rows - 1)), 0), g.rows - 1)
            return Double(values[r * g.cols + c]) / 100
        }
        var ground: [Double] = [], top: [Double] = []
        for i in 0..<samples {
            let t = Double(i) / Double(samples - 1)
            let x = Double(a.x) + (Double(b.x) - Double(a.x)) * t, y = Double(a.y) + (Double(b.y) - Double(a.y)) * t
            ground.append(at(g.ground, x, y))
            top.append(at(g.top, x, y))
        }
        let dx = Double(b.x - a.x) * Double(g.cols) * g.cell, dy = Double(b.y - a.y) * Double(g.rows) * g.cell
        return (ground, top, (dx * dx + dy * dy).squareRoot())
    }
}

/// Cut your own slice: drag a line across the mound, and the ground under it is drawn beside the picture.
private struct SliceBoard: View {
    @State private var from = CGPoint(x: 0.12, y: 0.52)
    @State private var to = CGPoint(x: 0.9, y: 0.5)

    var body: some View {
        let cut = SliceData.cut(from: from, to: to)
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: 20) {
                picture.frame(width: 400)
                profile(cut).frame(minWidth: 300, idealWidth: 340, maxWidth: .infinity, alignment: .leading)
            }
            VStack(alignment: .leading, spacing: 12) {
                picture.frame(maxWidth: 400)
                profile(cut)
            }
        }
    }

    private var picture: some View {
        GeometryReader { geo in
            let size = geo.size
            ZStack {
                if let image = Tour.image("slice-ground") { Image(nsImage: image).resizable() } else { Theme.side }
                Path { p in
                    p.move(to: CGPoint(x: from.x * size.width, y: from.y * size.height))
                    p.addLine(to: CGPoint(x: to.x * size.width, y: to.y * size.height))
                }
                .stroke(Theme.tan, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                ForEach([from, to], id: \.x) { end in
                    Circle().fill(.white).frame(width: 11, height: 11).shadow(color: .black.opacity(0.6), radius: 2)
                        .position(x: end.x * size.width, y: end.y * size.height)
                }
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { drag in
                    func unit(_ p: CGPoint) -> CGPoint { CGPoint(x: min(max(p.x / size.width, 0), 1), y: min(max(p.y / size.height, 0), 1)) }
                    from = unit(drag.startLocation)
                    to = unit(drag.location)
                })
        }
        .aspectRatio(747.0 / 711.0, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.line))
        .accessibilityElement()
        .accessibilityLabel("Monks Mound from above. Drag across it to cut a slice.")
        .accessibilityAddTraits(.allowsDirectInteraction)
    }

    private func profile(_ cut: (ground: [Double], top: [Double], length: Double)?) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            caption("Drag across the mound to cut a slice.")
            if let cut, cut.length > 4 {
                let low = cut.ground.min() ?? 0, high = cut.ground.max() ?? 0
                let trees = zip(cut.top, cut.ground).filter { $0 - $1 > 2 }.count
                Canvas { context, size in
                    let ceiling = max(high - low, 4) * 1.5
                    func point(_ i: Int, _ height: Double) -> CGPoint {
                        CGPoint(x: size.width * CGFloat(i) / CGFloat(cut.ground.count - 1),
                                y: size.height - 6 - (size.height - 12) * CGFloat(min(max(height - low, 0), ceiling) / ceiling))
                    }
                    // Treetops and anything else above the ground: dots, as the laser saw them.
                    for i in cut.top.indices where cut.top[i] - cut.ground[i] > 2 {
                        let p = point(i, cut.top[i])
                        context.fill(Path(ellipseIn: CGRect(x: p.x - 1.5, y: p.y - 1.5, width: 3, height: 3)), with: .color(Theme.green.opacity(0.8)))
                    }
                    var line = Path()
                    for i in cut.ground.indices { i == 0 ? line.move(to: point(i, cut.ground[i])) : line.addLine(to: point(i, cut.ground[i])) }
                    var fill = line
                    fill.addLine(to: CGPoint(x: size.width, y: size.height))
                    fill.addLine(to: CGPoint(x: 0, y: size.height))
                    fill.closeSubpath()
                    context.fill(fill, with: .color(Theme.tan.opacity(0.16)))
                    context.stroke(line, with: .color(Theme.tan), lineWidth: 2)
                }
                .frame(height: 170)
                .background(RoundedRectangle(cornerRadius: 10).fill(Theme.side))
                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Theme.line))
                Text("\(Int(cut.length.rounded())) m long. The ground rises \(String(format: "%.1f", high - low)) m.")
                    .font(.system(size: 15 * Theme.scale, weight: .semibold))
                HStack(spacing: 14) {
                    key(Theme.tan, "Ground")
                    key(Theme.green, trees > 0 ? "Treetops" : "No trees on this line")
                }
                caption("A mound is in the ground line. A shape made of treetops is not.")
            } else {
                caption("That line is too short to measure.")
            }
        }
    }

    private func key(_ color: Color, _ text: String) -> some View {
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(text).font(.system(size: 12.5 * Theme.scale)).foregroundStyle(Theme.dim)
        }
    }
}

/// What a literature search returns, drawn as the list the agent sees. Press a source to see what the agent does with it.
struct PapersArt: View {
    var papers: [(String, String, Bool)] = [
        ("Building Monks Mound, Cahokia, Illinois, A.D. 800–1400", "T. M. Schilling · 2012", false),
        ("Cahokia or Monks Mound Not of Artificial Origin", "A. R. Crook · 1914", true),
        ("Cahokia or Monk's Mound", "Cyrus Thomas · 1907", false),
        ("Antiquities of Cahokia, or Monks' Mound, in Madison County, Illinois", "William McAdams · 1883", true),
    ]
    var yes = "Free to read", no = "No free copy"
    /// What happens to a source of each kind. Empty when the rows are not sources to open.
    var then = ("The agent opens it, reads it and logs what it says about this place.",
                "Logged as could not open. You can open it yourself and hand the page over.")
    @State private var picked: Int?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !then.0.isEmpty { caption("What the search returned for Monks Mound. Press a source.") }
            VStack(spacing: 0) {
                ForEach(Array(papers.enumerated()), id: \.offset) { index, paper in
                    if index > 0 { Hairline() }
                    Button { picked = picked == index ? nil : index } label: {
                        HStack(alignment: .top, spacing: 10) {
                            Image(systemName: "doc.text").font(.system(size: 13 * Theme.scale)).foregroundStyle(Theme.tan).padding(.top, 2)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(paper.0).font(.system(size: 13 * Theme.scale, weight: .medium)).fixedSize(horizontal: false, vertical: true)
                                    .multilineTextAlignment(.leading)
                                Text(paper.1).font(.system(size: 11.5 * Theme.scale)).foregroundStyle(Theme.faint)
                                if !(paper.2 ? yes : no).isEmpty {
                                    Label(paper.2 ? yes : no, systemImage: paper.2 ? "checkmark" : "minus")
                                        .font(.system(size: 11 * Theme.scale, weight: .medium))
                                        .foregroundStyle(paper.2 ? Theme.green.opacity(0.85) : Theme.faint)
                                }
                                if picked == index, !then.0.isEmpty {
                                    Text(paper.2 ? then.0 : then.1).font(.system(size: 12.5 * Theme.scale)).foregroundStyle(Theme.text.opacity(0.9))
                                        .fixedSize(horizontal: false, vertical: true).multilineTextAlignment(.leading).padding(.top, 4)
                                }
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 12).padding(.vertical, 10).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).disabled(then.0.isEmpty)
                }
            }
            .background(RoundedRectangle(cornerRadius: 12).fill(Theme.side))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.line))
        }
    }
}

/// The record the run ended with.
private struct RecordArt: View {
    private let lines: [(String, String)] = [
        ("In the ground", "27.6 m high"),
        ("Second opinion", "Claude Sonnet 5.5 agrees"),
        ("Open maps", "Paths and stairs on it; already mapped"),
        ("Decided by a person", "“This is Monks Mound at Cahokia Mounds State Historic Site.”"),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top, spacing: 12) {
                    if let relief = Tour.image("record-relief") {
                        Image(nsImage: relief).resizable().aspectRatio(contentMode: .fit).frame(width: 150).clipShape(RoundedRectangle(cornerRadius: 8))
                    }
                    VStack(alignment: .leading, spacing: 8) {
                        Text("C-001 Large terraced platform mound").font(.system(size: 15 * Theme.scale, weight: .bold)).fixedSize(horizontal: false, vertical: true)
                        Badge(text: "Already published", color: Theme.tan)
                        ForEach(lines, id: \.0) { line in
                            HStack(alignment: .top, spacing: 8) {
                                Image(systemName: "checkmark.circle.fill").font(.system(size: 13 * Theme.scale)).foregroundStyle(Theme.green).padding(.top, 1)
                                (Text(line.0).fontWeight(.medium) + Text("  " + line.1).foregroundColor(Theme.dim))
                                    .font(.system(size: 12.5 * Theme.scale)).fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                }
            }
            .padding(14).frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 12).fill(Theme.side))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.line))
            caption("Finding a known site again is the right answer for a test run.")
        }
    }
}

// MARK: - Where the data reaches

/// The world, with the places each kind of open data reaches, and Europe drawn larger beside it.
struct CoverageMap: View {
    @EnvironmentObject var app: AppState
    /// The layer to bring forward: "us", "national", "surveys" or "ancient". Nil shows all of them alike.
    var highlight: String? = nil
    /// The boxes of the open surveys flown for archaeology, as west, south, east, north.
    var surveys: [[Double]] = []
    /// The ground the person's own projects searched, as west, south, east, north: drawn as rings, kept on this Mac.
    var searched: [[Double]] = []
    /// Clicking a spot opens New project with its map on that region.
    var pickable = true
    /// Europe drawn larger at the right. A map that zooms leaves it out: zooming in shows Europe better.
    var europeInset = true
    /// What a click does instead of opening New project: the place clicked, as longitude and latitude.
    var onPick: ((Double, Double) -> Void)? = nil
    @State private var hover: CGPoint?

    static let land: [[Double]] = {
        guard let url = Bundle.main.resourceURL?.appendingPathComponent("tour/world.json"), let data = try? Data(contentsOf: url) else { return [] }
        return (try? JSONSerialization.jsonObject(with: data)) as? [[Double]] ?? []
    }()

    private struct Frame {
        let west: Double, east: Double, south: Double, north: Double
        let rect: CGRect
        func point(_ lon: Double, _ lat: Double) -> CGPoint {
            CGPoint(x: rect.minX + rect.width * CGFloat((lon - west) / (east - west)),
                    y: rect.minY + rect.height * CGFloat((north - lat) / (north - south)))
        }
        func place(_ p: CGPoint) -> (lon: Double, lat: Double) {
            (west + (east - west) * Double((p.x - rect.minX) / rect.width), north - (north - south) * Double((p.y - rect.minY) / rect.height))
        }
    }

    /// The world, and Europe drawn larger at the right.
    private static func frames(_ size: CGSize, inset: Bool = true) -> (world: Frame, europe: Frame?) {
        let world = Frame(west: -168, east: 180, south: -57, north: 76, rect: CGRect(x: 0, y: 0, width: size.width, height: size.height))
        guard inset else { return (world, nil) }
        let gap: CGFloat = 10, side = size.height * 1.05
        return (Frame(west: -168, east: 180, south: -57, north: 76, rect: CGRect(x: 0, y: 0, width: size.width - side - gap, height: size.height)),
                Frame(west: -12, east: 33, south: 41.5, north: 66, rect: CGRect(x: size.width - side, y: 0, width: side, height: size.height)))
    }

    private static func place(at p: CGPoint, in size: CGSize, inset: Bool = true) -> (lon: Double, lat: Double)? {
        let (world, europe) = frames(size, inset: inset)
        for frame in [europe, world].compactMap({ $0 }) where frame.rect.contains(p) { return frame.place(p) }
        return nil
    }

    var body: some View {
        Canvas { context, size in
            let (world, europe) = Self.frames(size, inset: europeInset)
            for frame in [world, europe].compactMap({ $0 }) {
                var layer = context
                layer.clip(to: Path(roundedRect: frame.rect, cornerRadius: 10))
                layer.fill(Path(frame.rect), with: .color(Theme.side))
                for ring in Self.land { layer.fill(path(ring, frame), with: .color(Theme.ink.opacity(0.16))) }
                func shade(_ id: String) -> Double { highlight == nil || highlight == id ? 1 : 0.18 }
                // Ancient places on record: a region, drawn as an outline so the lidar shows through it.
                layer.stroke(path(Reach.ancient, frame), with: .color(Theme.dim.opacity(0.9 * shade("ancient"))), style: StrokeStyle(lineWidth: 1.2, dash: [4, 3]))
                layer.fill(path(Reach.unitedStates, frame), with: .color(Theme.tan.opacity(0.75 * shade("us"))))
                for country in Reach.national {
                    let shape = path(country.ring, frame)
                    layer.fill(shape, with: .color(Theme.green.opacity(0.8 * shade("national"))))
                    layer.stroke(shape, with: .color(Theme.green.opacity(shade("national"))), lineWidth: 1)
                }
                for ring in Reach.sonar {
                    let shape = path(ring, frame)
                    layer.fill(shape, with: .color(Theme.water.opacity(0.7 * shade("sonar"))))
                    layer.stroke(shape, with: .color(Theme.water.opacity(shade("sonar"))), lineWidth: 1)
                }
                for box in surveys where box.count == 4 {
                    let p = frame.point((box[0] + box[2]) / 2, (box[1] + box[3]) / 2)
                    layer.fill(Path(ellipseIn: CGRect(x: p.x - 3.5, y: p.y - 3.5, width: 7, height: 7)), with: .color(Theme.amber.opacity(shade("surveys"))))
                    layer.stroke(Path(ellipseIn: CGRect(x: p.x - 3.5, y: p.y - 3.5, width: 7, height: 7)), with: .color(.black.opacity(0.5 * shade("surveys"))), lineWidth: 0.8)
                }
                // A searched square km is too small to see across a continent, so each area is a ring at its middle.
                for box in searched where box.count == 4 {
                    let p = frame.point((box[0] + box[2]) / 2, (box[1] + box[3]) / 2)
                    layer.stroke(Path(ellipseIn: CGRect(x: p.x - 4, y: p.y - 4, width: 8, height: 8)), with: .color(.white.opacity(0.9)), lineWidth: 1.6)
                }
                context.stroke(Path(roundedRect: frame.rect, cornerRadius: 10), with: .color(Theme.line), lineWidth: 1)
            }
            // Where the larger picture of Europe sits on the world.
            if let europe {
                let a = world.point(europe.west, europe.north), b = world.point(europe.east, europe.south)
                context.stroke(Path(CGRect(x: a.x, y: a.y, width: b.x - a.x, height: b.y - a.y)), with: .color(Theme.faint), lineWidth: 0.8)
            }
            // Where a click would start a project.
            if let hover {
                let ring = CGRect(x: hover.x - 9, y: hover.y - 9, width: 18, height: 18)
                context.stroke(Path(ellipseIn: ring), with: .color(Theme.text), lineWidth: 1.5)
                context.fill(Path(ellipseIn: ring.insetBy(dx: 7, dy: 7)), with: .color(Theme.text))
            }
        }
        .overlay {
            if pickable {
                GeometryReader { geo in
                    Color.clear.contentShape(Rectangle())
                        .onContinuousHover { phase in
                            switch phase {
                            case .active(let p):
                                if Self.place(at: p, in: geo.size, inset: europeInset) != nil {
                                    if hover == nil { NSCursor.pointingHand.push() }
                                    hover = p
                                } else if hover != nil { hover = nil; NSCursor.pop() }
                            case .ended:
                                if hover != nil { hover = nil; NSCursor.pop() }
                            }
                        }
                        .onTapGesture(coordinateSpace: .local) { p in
                            guard let spot = Self.place(at: p, in: geo.size, inset: europeInset) else { return }
                            if let onPick { onPick(spot.lon, spot.lat); return }
                            if hover != nil { hover = nil; NSCursor.pop() }
                            app.startProject(near: spot.lat, lon: spot.lon)
                        }
                        .help(onPick == nil ? "Click to start a project here" : "Click a place to see what is open there")
                }
            }
        }
        .onDisappear { if hover != nil { hover = nil; NSCursor.pop() } }
        .aspectRatio(europeInset ? 3.7 : 348.0 / 133.0, contentMode: .fit)
        .accessibilityElement()
        .accessibilityLabel("A map of the world showing where open lidar reaches: the United States, \(Reach.national.map(\.name).joined(separator: ", ")), and \(surveys.count) surveys flown for archaeology." + (pickable ? " Click a spot to start a project there." : ""))
    }

    private func path(_ ring: [Double], _ frame: Frame) -> Path {
        var p = Path()
        var i = 0
        while i + 1 < ring.count {
            let point = frame.point(ring[i], ring[i + 1])
            i == 0 ? p.move(to: point) : p.addLine(to: point)
            i += 2
        }
        p.closeSubpath()
        return p
    }
}

/// Rough outlines of where each kind of open data reaches, as longitude and latitude pairs in a row.
enum Reach {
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
    static let ancient: [Double] = [-10, 35, -9, 44, 2, 51.5, 12, 54, 30, 48, 42, 44, 52, 40, 62, 36, 60, 25, 45, 14, 34, 20, 25, 30, 10, 30, -8, 28]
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
    @State private var layer: String?
    @State private var asking: ToolGuide.DataSource?
    /// A place clicked on the map: its name as the sources name where they reach, or "" for somewhere only the
    /// worldwide sources reach; with where it was, to start a project there.
    @State private var picked: (name: String, lon: Double, lat: Double)?

    /// The sources that reach the picked place: those named for it, and those that reach the whole world.
    private var shown: [ToolGuide.DataSource] {
        guard let picked else { return ToolGuide.allSources }
        func norm(_ s: String) -> String { s.lowercased().replacingOccurrences(of: "the ", with: "") }
        return ToolGuide.allSources.filter { source in
            let reach = norm(source.reach)
            return reach.hasPrefix("worldwide") || (!picked.name.isEmpty && reach.hasPrefix(norm(picked.name)))
        }
    }

    private let layers: [(id: String, name: String)] = [("us", "United States"), ("national", "National ground models"),
                                                         ("surveys", "Surveys flown for archaeology"), ("sonar", "Sonar, the seafloor"), ("ancient", "Ancient places on record")]

    var body: some View {
        Group {
            if let source = ToolGuide.allSources.first(where: { $0.name == open }) {
                page(source)
            } else {
                overview
            }
        }
        .task { await app.loadSurveys(); await probe() }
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
            Text("All of it is public and needs no account. Click a place on the map to see what reaches it, or press a source to see what AstroHunter takes from it.")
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
            ZoomableCoverage(highlight: layer, surveys: app.surveys.map(\.box)) { lon, lat in
                withAnimation(Motion.ease(0.15)) { picked = (Reach.place(lon: lon, lat: lat) ?? "", lon, lat) }
            }
            Flow(spacing: 6) {
                ForEach(layers, id: \.id) { item in
                    Button { layer = layer == item.id ? nil : item.id } label: {
                        HStack(spacing: 6) {
                            mark(item.id)
                            Text(item.name).font(.system(size: 12 * Theme.scale, weight: .medium)).foregroundStyle(layer == item.id ? Theme.text : Theme.dim)
                        }
                        .padding(.horizontal, 10).frame(height: 26)
                        .background(Capsule().fill(Theme.ink.opacity(layer == item.id ? 0.12 : 0.05))).contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            caption("Lidar is open in few places. Maps, site lists and papers are read worldwide.")
        }
        if let picked {
            HStack(spacing: 10) {
                Image(systemName: "mappin.circle.fill").foregroundStyle(Theme.tan)
                Text(picked.name.isEmpty ? "No open lidar here. These sources reach everywhere: maps, site lists and papers."
                     : "\(picked.name): \(shown.count) sources reach it.")
                    .font(.system(size: 13.5 * Theme.scale, weight: .medium)).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                if !picked.name.isEmpty {
                    Button("Start a project here") { app.startProject(near: picked.lat, lon: picked.lon) }.buttonStyle(PrimaryButton())
                }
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

    @ViewBuilder private func mark(_ id: String) -> some View {
        switch id {
        case "us": RoundedRectangle(cornerRadius: 2).fill(Theme.tan).frame(width: 10, height: 10)
        case "national": RoundedRectangle(cornerRadius: 2).fill(Theme.green).frame(width: 10, height: 10)
        case "surveys": Circle().fill(Theme.amber).frame(width: 9, height: 9)
        case "sonar": RoundedRectangle(cornerRadius: 2).fill(Theme.water).frame(width: 10, height: 10)
        default: RoundedRectangle(cornerRadius: 2).strokeBorder(Theme.dim, style: StrokeStyle(lineWidth: 1.2, dash: [3, 2])).frame(width: 10, height: 10)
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
        Button { open = nil } label: { Label("All open data", systemImage: "chevron.left") }.buttonStyle(SecondaryButton())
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
                        Button { asking = source } label: { Label("Ask the agent…", glyph: "dig.trowel") }.buttonStyle(PrimaryButton())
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
                Image(systemName: source.image == "papers" ? "books.vertical" : source.image == "records" ? "doc.text" : "building.columns")
                    .font(.system(size: 16 * Theme.scale)).foregroundStyle(Theme.tan.opacity(0.85)))
        }
    }

    @ViewBuilder private func art(_ source: ToolGuide.DataSource) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if source.image == "papers" {
                PapersArt(then: ("", ""))
            } else if source.image == "records" {
                PapersArt(papers: [("11Ms136", "Site · Illinois Site Files · Madison County", true), ("11Ms99", "Site · Illinois Site Files · Madison County", true),
                                   ("11S1232", "Site · Illinois Site Files · Saint Clair County", true), ("11Ms1672", "Site · Illinois Site Files · Madison County", true)],
                          yes: "Public record", no: "", then: ("", ""))
            } else if source.image.isEmpty {
                RoundedRectangle(cornerRadius: 12).fill(Theme.side).frame(height: 220)
                    .overlay(Image(systemName: "building.columns").font(.system(size: 54 * Theme.scale, weight: .light)).foregroundStyle(Theme.tan.opacity(0.8)))
            } else if let image = source.image.hasPrefix("start:")
                        ? StartingPoints.image(named: String(source.image.dropFirst(6))) : Tour.image(source.image) {
                Image(nsImage: image).resizable().aspectRatio(contentMode: .fit).clipShape(RoundedRectangle(cornerRadius: 12))
                    .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.line))
            }
            if !source.caption.isEmpty { caption(source.caption) }
        }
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
                    async let main = answers(source.probe)
                    // The second part is up when any of its addresses answers.
                    var second = source.alsoProbe.isEmpty
                    for address in source.alsoProbe where !second { second = await answers(address) }
                    return (source.name, await main, second)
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
                DigIndicator()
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
