import SwiftUI
import Charts

/// Many stars at once: a screen of up to 24 two-dip stars from Hawthorn et al. 2024, with no model taking part. Each
/// star gets its project, one prediction saved before its later sectors are opened, and every window measured by code.
/// The stars come back as a grid of small light curves, best leads first, and each card opens its project.
struct BatchSheet: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var store: ProjectStore
    @Environment(\.dismiss) private var dismiss
    @State private var count = 8.0
    @State private var typed = ""
    @State private var stars: [JSON] = []
    @State private var queue: [String] = []
    @State private var running = false
    @State private var problem = ""

    private static let states: [String: (words: String, colour: Color)] = [
        "both_dim": ("Both reductions dim", Theme.green), "dims": ("Dims", Theme.green), "disagree": ("Reductions disagree", Theme.amber),
        "no_dip": ("No dip", Theme.dim), "too_little_data": ("Too little data", Theme.faint), "within_noise": ("Within the noise", Theme.tan),
    ]

    private var ranked: [JSON] {
        stars.sorted { ($0["rank"] as? Int ?? 999, $0["tic"] as? String ?? "") < ($1["rank"] as? Int ?? 999, $1["tic"] as? String ?? "") }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Screen many stars").font(.system(size: 20 * Theme.scale, weight: .bold))
                    Text("Two-dip stars from Hawthorn et al. 2024. For each, the orbit with the most windows in its later TESS sectors is saved before they are opened, then every window is measured by code. No model takes part.")
                        .font(.system(size: 12.5 * Theme.scale)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                Button("Done") { dismiss() }.buttonStyle(SecondaryButton()).keyboardShortcut(.cancelAction)
            }
            controls
            if !problem.isEmpty {
                Label(problem, systemImage: "exclamationmark.triangle").font(.system(size: 12.5 * Theme.scale)).foregroundStyle(Theme.amber)
            }
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 250), spacing: 12)], spacing: 12) {
                    ForEach(ranked.map { ($0["tic"] as? String ?? "", $0) }, id: \.0) { _, star in card(star) }
                    // Waiting cards have ids of their own, so a star's finished card never takes over its waiting card's place.
                    ForEach(queue.filter { tic in !stars.contains { $0["tic"] as? String == tic } }.map { ("waiting-" + $0, $0) }, id: \.0) { _, tic in
                        waiting(tic)
                    }
                }
            }
            Text("Rank: the mean over a star's windows of both reductions dim 2, dims 1, disagree ½, no dip −1, too little data 0. It orders the leads and is not a probability.")
                .font(.system(size: 11.5 * Theme.scale)).foregroundStyle(Theme.faint).fixedSize(horizontal: false, vertical: true)
        }
        .padding(24)
        .frame(width: min(1100, max(640, app.windowSize.width - 40)), height: min(820, max(520, app.windowSize.height - 60)))
        .task { await readLatest() }
    }

    private var controls: some View {
        HStack(spacing: 12) {
            Text("Stars").font(.system(size: 12.5 * Theme.scale)).foregroundStyle(Theme.dim)
            Stepper(value: $count, in: 1...24, step: 1) { Text("\(Int(count))").monospacedDigit().frame(width: 28) }
                .accessibilityLabel("Number of stars").accessibilityValue("\(Int(count))")
            TextField("or TIC numbers, separated by commas", text: $typed).textFieldStyle(.roundedBorder).frame(maxWidth: 320)
            Button { Task { await run() } } label: {
                Label(running ? "Screening \(stars.count) of \(queue.count)…" : "Screen", systemImage: "square.grid.3x3")
            }
            .buttonStyle(PrimaryButton()).disabled(running || app.userName.isEmpty)
            if running { ProgressView().controlSize(.small) }
        }
        .font(.system(size: 12.5 * Theme.scale))
        .controlSize(Theme.scale >= 1.2 ? .large : .regular)
    }

    // MARK: cards

    private func card(_ star: JSON) -> some View {
        let windows = star["windows"] as? [JSON] ?? []
        let name = star["name"] as? String ?? ""
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                if let rank = star["rank"] as? Int {
                    Text("\(rank)").font(.system(size: 13 * Theme.scale, weight: .bold)).monospacedDigit()
                        .frame(width: 24, height: 24).background(Circle().fill(rank <= 3 ? Theme.primary.opacity(0.25) : Theme.line))
                }
                Text(name).font(.system(size: 14 * Theme.scale, weight: .semibold))
                Spacer()
                if let score = star["score"] as? Double {
                    Text(String(format: "%+.2f", score)).font(.system(size: 12.5 * Theme.scale, design: .monospaced)).foregroundStyle(Theme.dim)
                }
            }
            if star["status"] as? String == "screened" {
                miniCurve(star)
                Text(String(format: "Orbit %.2f days, %d windows", star["period_days"] as? Double ?? 0, windows.count))
                    .font(.system(size: 12 * Theme.scale)).foregroundStyle(Theme.dim)
                HStack(spacing: 4) {
                    ForEach(Array(windows.enumerated()), id: \.offset) { _, w in
                        Circle().fill(Self.states[w["state"] as? String ?? ""]?.colour ?? Theme.faint).frame(width: 9, height: 9)
                            .help("Sector \(w["sector"] as? String ?? "?"): \(w["words"] as? String ?? "")")
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(summary(windows))
                Button("Open project") { open(star) }.buttonStyle(SecondaryButton())
            } else {
                Text(star["words"] as? String ?? "Could not screen this star.")
                    .font(.system(size: 12 * Theme.scale)).foregroundStyle(Theme.amber).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(12).panel()
        .accessibilityElement(children: .contain)
    }

    private func waiting(_ tic: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("TIC \(tic)").font(.system(size: 14 * Theme.scale, weight: .semibold))
            Text(running ? "Waiting its turn…" : "Not screened").font(.system(size: 12 * Theme.scale)).foregroundStyle(Theme.faint)
        }
        .frame(maxWidth: .infinity, minHeight: 120, alignment: .topLeading)
        .padding(12).panel()
    }

    /// The window that dimmed most clearly, drawn from the points the reveal kept beside it.
    private func miniCurve(_ star: JSON) -> some View {
        let root = star["project"] as? String ?? ""
        let pid = star["prediction"] as? String ?? ""
        let order = ["both_dim", "dims", "disagree", "within_noise", "no_dip", "too_little_data"]
        let windows = (star["windows"] as? [JSON] ?? []).sorted {
            (order.firstIndex(of: $0["state"] as? String ?? "") ?? 9) < (order.firstIndex(of: $1["state"] as? String ?? "") ?? 9)
        }
        let center = windows.first?["center"] as? Double ?? 0
        let drawn = (SkyCase.read(root)?.drawn[pid] ?? []).filter { abs(($0["center"] as? Double ?? 0) - center) < 1e-6 }
        let points: [(id: Int, hours: Double, ppt: Double, reduction: String)] = drawn.flatMap { series in
            ((series["points"] as? [[Double]]) ?? []).filter { $0.count == 2 }.map { (0, $0[0], $0[1], series["reduction"] as? String ?? "?") }
        }.enumerated().map { ($0.offset, $0.element.1, $0.element.2, $0.element.3) }
        let duration = star["duration_hours"] as? Double ?? 0
        return Chart {
            RectangleMark(xStart: .value("Start", -max(duration, 2) / 2), xEnd: .value("End", max(duration, 2) / 2))
                .foregroundStyle(Theme.amber.opacity(0.14))
            ForEach(points, id: \.id) { p in
                PointMark(x: .value("Hours", p.hours), y: .value("ppt", p.ppt)).symbolSize(6)
                    .foregroundStyle(by: .value("Reduction", p.reduction))
            }
        }
        .chartForegroundStyleScale(["SPOC": Theme.accent, "QLP": Theme.primary])
        .chartXScale(domain: -12...12)
        .chartLegend(.hidden)
        .chartXAxis(.hidden)
        .chartYAxis { AxisMarks(values: .automatic(desiredCount: 3)) { _ in AxisGridLine() } }
        .frame(height: 90)
        .clipped()
        .accessibilityLabel("Light curve around the clearest window, sector \(windows.first?["sector"] as? String ?? "?")")
    }

    private func summary(_ windows: [JSON]) -> String {
        let counts = Dictionary(grouping: windows, by: { $0["state"] as? String ?? "" }).mapValues(\.count)
        return Self.states.keys.sorted().compactMap { key in counts[key].map { counted($0, "window") + ": " + Self.states[key]!.words.lowercased() } }.joined(separator: ", ")
    }

    // MARK: running

    private func readLatest() async {
        guard let text = try? await app.engine.callTool("latest_batch", [:]),
              let got = (try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? JSON else { return }
        stars = got["stars"] as? [JSON] ?? []
        queue = got["tics"] as? [String] ?? []
    }

    private func run() async {
        problem = ""
        running = true
        defer { running = false }
        var tics = typed.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        if tics.isEmpty {
            guard let text = try? await app.engine.callTool("suggest_two_dip_targets", ["count": Int(count)]),
                  let got = (try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? JSON else { problem = "The list of two-dip stars could not be read."; return }
            tics = (got["targets"] as? [JSON] ?? []).compactMap { $0["tic"] as? String }
        }
        do {
            _ = try await app.engine.callTool("start_batch", ["tics": tics.joined(separator: ",")])
        } catch {
            problem = error.localizedDescription
            return
        }
        stars = []
        queue = tics
        for tic in tics {
            do {
                _ = try await app.engine.callTool("screen_batch_star", ["tic": tic, "by": app.userName])
            } catch {
                problem = error.localizedDescription
            }
            await readLatest()
        }
        store.objectWillChange.send()
    }

    private func open(_ star: JSON) {
        guard let root = star["project"] as? String else { return }
        store.register(path: root)
        if let project = store.projects.first(where: { $0.path == root }) {
            dismiss()
            app.open(project)
        }
    }
}
