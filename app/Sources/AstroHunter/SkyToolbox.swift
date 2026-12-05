import SwiftUI

/// The walkthrough's case: TIC 1504460's first prediction, the windows its reveal drew, what each showed and the reasons
/// for and against, copied from a real case by scripts/make_tour_images.py.
enum TourCase {
    static let tic1504460: JSON = {
        guard let url = Bundle.main.resourceURL?.appendingPathComponent("tour/tic1504460-case.json"),
              let data = try? Data(contentsOf: url),
              let json = (try? JSONSerialization.jsonObject(with: data)) as? JSON else { return [:] }
        return json
    }()

    /// The TESS sectors that observed TIC 1504460, with their first and last times in BTJD, from MAST's QLP light curves.
    static let sectors: [(number: Int, start: Double, end: Double)] = [
        (8, 1517.37, 1541.99), (34, 2228.76, 2254.06), (35, 2254.99, 2279.98), (61, 2962.80, 2988.23),
        (62, 2988.44, 3014.16), (88, 3690.15, 3717.93), (89, 3718.14, 3746.95), (99, 4046.11, 4073.78),
    ]
    /// The two dips Hawthorn et al. 2024 list for it, in BTJD.
    static let dips = (first: 1528.39739, second: 2261.1199)
}

private func tourCaption(_ text: String) -> some View {
    Text(text).font(.system(size: 12 * Theme.scale)).foregroundStyle(Theme.faint).fixedSize(horizontal: false, vertical: true)
}

/// The picture for each stage of How a search works, made from the TIC 1504460 and WISE 0855−0714 cases. Each has
/// something to press or drag.
struct SkyStageArt: View {
    let stage: Int

    var body: some View {
        switch stage {
        case 0: SkyChooseArt()
        case 1:
            VStack(alignment: .leading, spacing: 8) {
                HeroBlink().frame(maxWidth: 560)
                tourCaption("Drag the handle. WISE 0855−0714 in four NEOWISE seasons from 2014 to 2024: the cold brown dwarf crosses the field while the stars stay put.")
            }
        case 2: OrbitArt()
        case 3: RevealArt()
        case 4: SkyChecksArt()
        default: DecideArt()
        }
    }
}

/// Where a search can go: the sky TESS has looked at, with the projects' stars. A click starts a project there.
private struct SkyChooseArt: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var store: ProjectStore

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            SkyMap(dots: NewSkyProjectView.targets(of: store.projects), chosen: nil) { ra, dec in
                app.startProject(at: String(format: "%.4f %+.4f", ra, dec))
            }
            .frame(maxWidth: 640)
            tourCaption("Shaded: where TESS has taken images, through sector \(TESSCoverage.lastSector), brighter where it looked more often. Dots: your projects' stars. Click anywhere to start a project there.")
        }
    }
}

/// Two dips allow many orbits. Pick how many orbits fit between them and see where each predicts a dip, and which
/// of those times a later TESS sector watched.
private struct OrbitArt: View {
    @State private var cycles = 24.0
    private let span = (start: 1450.0, end: 4150.0)

    /// The sectors in runs of back-to-back ones.
    private static let runs: [[(number: Int, start: Double, end: Double)]] = TourCase.sectors.reduce(into: []) { runs, sector in
        if let last = runs.last?.last, last.number + 1 == sector.number { runs[runs.count - 1].append(sector) } else { runs.append([sector]) }
    }

    private var period: Double { (TourCase.dips.second - TourCase.dips.first) / cycles }

    /// The times this orbit predicts a dip, and the sector watching at each, if any.
    private var predicted: [(time: Double, sector: Int?)] {
        let first = Int(((span.start - TourCase.dips.first) / period).rounded(.up))
        let last = Int(((span.end - TourCase.dips.first) / period).rounded(.down))
        return (first...last).map { k in
            let t = TourCase.dips.first + Double(k) * period
            return (t, TourCase.sectors.first { $0.start <= t && t <= $0.end }?.number)
        }
    }

    var body: some View {
        let watched = predicted.compactMap { $0.time > TourCase.dips.second + 1 ? $0.sector : nil }
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                Text("Orbits between the dips").font(.system(size: 12.5 * Theme.scale, weight: .medium))
                // A whole number of orbits, without the tick marks a stepped slider draws.
                Slider(value: Binding(get: { cycles }, set: { cycles = $0.rounded() }), in: 1...60).frame(maxWidth: 260)
                    .accessibilityLabel("Orbits between the dips")
                Text(String(format: "%.0f, an orbit of %.2f days", cycles, period)).font(.system(size: 12.5 * Theme.scale)).foregroundStyle(Theme.dim)
                    .monospacedDigit()
            }
            Canvas { context, size in
                let x = { (t: Double) in (t - span.start) / (span.end - span.start) * size.width }
                for s in TourCase.sectors {
                    let rect = CGRect(x: x(s.start), y: 18, width: max(x(s.end) - x(s.start), 2), height: size.height - 36)
                    context.fill(Path(rect), with: .color(Theme.primary.opacity(0.14)))
                }
                // Back-to-back sectors share one label, such as "34–35".
                for run in Self.runs {
                    let label = run.count == 1 ? "\(run[0].number)" : "\(run[0].number)–\(run[run.count - 1].number)"
                    context.draw(Text(label).font(.system(size: 10 * Theme.scale)).foregroundColor(Theme.faint),
                                 at: CGPoint(x: (x(run[0].start) + x(run[run.count - 1].end)) / 2, y: size.height - 8))
                }
                for p in predicted {
                    let path = Path { $0.move(to: CGPoint(x: x(p.time), y: 22)); $0.addLine(to: CGPoint(x: x(p.time), y: size.height - 22)) }
                    context.stroke(path, with: .color(p.sector == nil ? Theme.ink.opacity(0.18) : Theme.green), lineWidth: p.sector == nil ? 1 : 2)
                }
                for t in [TourCase.dips.first, TourCase.dips.second] {
                    let tip = CGPoint(x: x(t), y: 16)
                    let triangle = Path { $0.move(to: tip); $0.addLine(to: CGPoint(x: tip.x - 6, y: 4)); $0.addLine(to: CGPoint(x: tip.x + 6, y: 4)); $0.closeSubpath() }
                    context.fill(triangle, with: .color(Theme.amber))
                }
            }
            .frame(height: 120).padding(10).panel(radius: 12).frame(maxWidth: 640)
            .accessibilityElement().accessibilityLabel("TESS sectors and predicted dips")
            .accessibilityValue(watched.isEmpty ? "No later sector watched a predicted dip" : "Later sectors watching a predicted dip: " + watched.map(String.init).joined(separator: ", "))
            Text(watched.isEmpty ? "No later TESS sector was watching when this orbit predicts a dip, so it cannot be tested yet."
                 : "This orbit predicts a dip while TESS watched in sector\(watched.count == 1 ? "" : "s") \(watched.map(String.init).joined(separator: ", ")). Saving that prediction before opening those sectors is the test.")
                .font(.system(size: 13 * Theme.scale)).fixedSize(horizontal: false, vertical: true)
            tourCaption("Amber: the two dips TESS saw in sectors 8 and 35. Shaded: the sectors TESS watched TIC 1504460, numbered. Green: a predicted dip inside one; grey: one TESS missed.")
        }
    }
}

/// The reveal of TIC 1504460's 24-orbit prediction: each window, with both reductions, and the word for what it showed.
private struct RevealArt: View {
    @State private var pick = 1

    var body: some View {
        let tour = TourCase.tic1504460
        let windows = tour["windows"] as? [JSON] ?? []
        let duration = (tour["basis"] as? JSON)?["duration_hours"] as? Double ?? 3.78
        VStack(alignment: .leading, spacing: 10) {
            Chips(names: windows.map { "Sector \($0["sector"] as? String ?? "?")" }, pick: $pick)
            if windows.indices.contains(pick) {
                let w = windows[pick]
                Label(w["words"] as? String ?? "", systemImage: Self.icon(w["state"] as? String))
                    .font(.system(size: 14 * Theme.scale, weight: .semibold)).foregroundStyle(Self.color(w["state"] as? String))
                WindowChart(drawn: tour["drawn"] as? [JSON] ?? [], center: w["center"] as? Double ?? 0, duration: duration).frame(maxWidth: 640)
            }
            tourCaption("The held-back sectors, opened only after the prediction was saved. Two reductions of one sector are one look at the sky: they agree, disagree, or there is too little data.")
        }
    }

    static func icon(_ state: String?) -> String {
        ["both_dim": "checkmark.circle.fill", "dims": "arrow.down.circle", "disagree": "exclamationmark.circle", "no_dip": "minus.circle"][state ?? ""] ?? "circle.dashed"
    }

    static func color(_ state: String?) -> Color {
        ["both_dim": Theme.green, "dims": Theme.green, "disagree": Theme.amber, "no_dip": Theme.dim][state ?? ""] ?? Theme.faint
    }
}

/// What the checks on TIC 1504460 found, for and against, and what is still open.
private struct SkyChecksArt: View {
    @State private var pick = 0

    var body: some View {
        let reasons = TourCase.tic1504460["reasons"] as? JSON ?? [:]
        let keys = [("For", "for"), ("Against", "against"), ("Still open", "open")]
        VStack(alignment: .leading, spacing: 10) {
            Chips(names: keys.map { "\($0.0) (\((reasons[$0.1] as? [String])?.count ?? 0))" }, pick: $pick)
            VStack(alignment: .leading, spacing: 8) {
                ForEach((reasons[keys[pick].1] as? [String]) ?? [], id: \.self) { line in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Image(systemName: pick == 0 ? "plus.circle" : pick == 1 ? "minus.circle" : "circle.dashed")
                            .foregroundStyle(pick == 0 ? Theme.green : pick == 1 ? Theme.amber : Theme.faint)
                        Text(line).font(.system(size: 13 * Theme.scale)).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .padding(14).frame(maxWidth: 640, alignment: .leading).panel(radius: 12)
            tourCaption("Each check is matched, no match or could not check. One that could not be done stays open, and never counts as nothing found.")
        }
    }
}

/// The four decisions, what each means, and what Worth a closer look needs first.
private struct DecideArt: View {
    @State private var pick = 3
    private static let keys: [(title: String, means: String)] = [
        ("Artefact", "The dip or the point comes from the spacecraft, the detector or the reduction, not from the sky."),
        ("Known object", "It is real and already on record: a catalogued variable star, eclipsing binary, planet or asteroid."),
        ("Other star", "Something dimmed, but the pixels show it was a neighbouring star."),
        ("Worth a closer look", "Nothing on record explains it and the checks are done. It is never called new: the record says what was searched."),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Chips(names: Self.keys.map(\.title), pick: $pick)
            VStack(alignment: .leading, spacing: 8) {
                Text(Self.keys[pick].means).font(.system(size: 14 * Theme.scale)).fixedSize(horizontal: false, vertical: true)
                if pick == 3 {
                    Text("It needs the pixels (or known asteroids, for a moving point), a catalogue search and a second opinion on the record. TIC 1504460 has all three.")
                        .font(.system(size: 13 * Theme.scale)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(14).frame(maxWidth: 640, alignment: .leading).panel(radius: 12)
            tourCaption("You decide, with a reason. The decision goes into the project's case record under your name, as its own step in the project's history.")
        }
    }
}
