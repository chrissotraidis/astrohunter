import SwiftUI

/// Test it blind for the sky: the scorecard runs AstroHunter's screen on twelve cases whose answers are known, puts the
/// cases it would send to a person to that person without their answers, then shows the score with its denominators.
struct SkyScorecardSheet: View {
    @EnvironmentObject var app: AppState
    @Environment(\.dismiss) private var dismiss
    @State private var run: JSON?
    @State private var baseline: JSON?
    @State private var running = false
    @State private var problem = ""
    /// The person chose to see the score before reviewing every case put to them.
    @State private var skipped = false
    @State private var shownAt = Date()
    @State private var saving = false
    @State private var showCases = false

    /// The twelve cases, as the run names them, in a few words each.
    private static let caseKinds = ["2 known planets", "2 eclipsing binaries", "dips added at 500, 1,500 and 5,000 ppm",
                                    "a window with nothing in it", "a window on a momentum dump", "a position TESS never observed",
                                    "a known mover", "a field with no mover"]

    private var cases: [JSON] { run?["cases"] as? [JSON] ?? [] }
    private var reviews: JSON { run?["reviews"] as? JSON ?? [:] }
    /// The cases put to the person and not yet answered, in an order mixed by the run's name, so the order of the list
    /// (the injected dips from shallowest to deepest) does not give them away.
    private var toReview: [JSON] {
        let run = self.run?["run"] as? String ?? ""
        func mix(_ c: JSON) -> Int { (run + (c["id"] as? String ?? "")).unicodeScalars.enumerated().reduce(0) { ($0 * 31 + Int($1.element.value) * ($1.offset + 1)) % 1_000_003 } }
        return cases.filter { $0["outcome"] as? String == "promoted" && reviews[$0["id"] as? String ?? ""] == nil }.sorted { mix($0) < mix($1) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Image(systemName: "eye.slash").foregroundStyle(Theme.tan)
                Text("Test it blind").font(.system(size: 17 * Theme.scale, weight: .semibold))
                Spacer()
                Button("Close") { dismiss() }.buttonStyle(SecondaryButton()).keyboardShortcut(.cancelAction)
            }
            VStack(alignment: .leading, spacing: 8) {
                Text("The screen runs on twelve cases whose answers are known. You judge the ones it would send to you, without their answers, then see how it did.")
                    .font(.system(size: 13 * Theme.scale)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
                Button { withAnimation(Motion.ease(0.2)) { showCases.toggle() } } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "chevron.right").font(.system(size: 9 * Theme.scale, weight: .bold)).rotationEffect(.degrees(showCases ? 90 : 0))
                        Text("The twelve cases").font(.system(size: 12.5 * Theme.scale, weight: .medium))
                    }
                    .foregroundStyle(Theme.accent)
                }
                .buttonStyle(.plain)
                if showCases {
                    Flow(spacing: 6) {
                        ForEach(Self.caseKinds, id: \.self) { kind in
                            Text(kind).font(.system(size: 12 * Theme.scale)).foregroundStyle(Theme.dim)
                                .padding(.horizontal, 10).frame(height: 26).background(Capsule().fill(Theme.ink.opacity(0.06)))
                        }
                    }
                }
            }
            Hairline()
            Group {
                if running {
                    HStack(spacing: 8) { TransitIndicator(); Text("Running the twelve cases. About three minutes, longer the first time while the files download.") }
                        .font(.system(size: 13 * Theme.scale))
                } else if run == nil {
                    Button("Run the scorecard") { Task { await start() } }.buttonStyle(PrimaryButton()).disabled(!app.engine.toolsReady)
                } else if let next = toReview.first, !skipped {
                    reviewCard(next)
                } else {
                    // The score lists every case, so it scrolls; a sheet does not grow with what scrolls inside it.
                    ScrollView { score.frame(maxWidth: .infinity, alignment: .leading) }
                        .frame(height: max(420, min(620, app.windowSize.height - 260)))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if !problem.isEmpty { Label(problem, systemImage: "exclamationmark.triangle").foregroundStyle(Theme.amber).font(.system(size: 13 * Theme.scale)) }
        }
        .padding(24)
        .frame(width: min(900, max(560, app.windowSize.width - 40)))
        .background(Theme.bg).foregroundStyle(Theme.text)
        .task { await load() }
    }

    // MARK: reviewing, without the answer

    private func reviewCard(_ c: JSON) -> some View {
        let window = c["window"] as? JSON ?? [:]
        let total = cases.filter { $0["outcome"] as? String == "promoted" }.count
        let done = total - toReview.count
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Text("Case \(done + 1) of \(total)").font(.system(size: 15 * Theme.scale, weight: .semibold))
                HStack(spacing: 6) {
                    ForEach(0..<total, id: \.self) { i in
                        Capsule().fill(i < done ? Theme.tan : i == done ? Theme.text : Theme.line)
                            .frame(width: i == done ? 18 : 8, height: 8)
                    }
                }
                .animation(Motion.ease(0.25), value: done)
                .accessibilityHidden(true)
            }
            Text("The screen saw something here and found nothing on record to explain it. Would you look closer? What it is stays hidden until you answer.")
                .font(.system(size: 13 * Theme.scale)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
            if let points = window["points"] as? [[Double]], !points.isEmpty {
                WindowChart(drawn: [window], center: window["center"] as? Double ?? 0, duration: window["duration_hours"] as? Double ?? 3)
            } else if let seasons = window["seasons"] as? [String], !seasons.isEmpty {
                SeasonStrip(paths: seasons, years: window["years"] as? [Double] ?? [], predicted: window["predicted_xy"] as? [Double] ?? [],
                            shape: window["shape"] as? [Int] ?? [101, 145])
                Text(String(format: "A point moving %.1f arcseconds a year through the first three seasons. The ring marks where it should be in the last, held back until the track was saved.",
                            window["speed_arcsec_yr"] as? Double ?? 0))
                    .font(.system(size: 12.5 * Theme.scale)).foregroundStyle(Theme.faint).fixedSize(horizontal: false, vertical: true)
            } else if let offset = window["offset_pixels"] as? Double {
                VStack(alignment: .leading, spacing: 10) {
                    TrackSketch(offset: offset)
                    Text(String(format: "A point moving %.1f arcseconds a year through three NEOWISE seasons lands %.2f pixel from where it was predicted in the fourth.",
                                window["speed_arcsec_yr"] as? Double ?? 0, offset))
                        .font(.system(size: 13 * Theme.scale)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
                }
                .padding(14).frame(maxWidth: .infinity, alignment: .leading).panel()
            }
            HStack(spacing: 8) {
                Button("Worth a closer look") { Task { await answer(c, "closer_look") } }.buttonStyle(PrimaryButton()).disabled(saving)
                Button("Not worth it") { Task { await answer(c, "not") } }.buttonStyle(SecondaryButton()).disabled(saving)
                Spacer()
                Button("Show the score now") { skipped = true }.buttonStyle(.plain).foregroundStyle(Theme.accent)
                    .help("Skips the rest of the review. Review minutes count only the cases you answered.")
            }
        }
        .onAppear { shownAt = Date() }
        .id(c["id"] as? String ?? "")
    }

    // MARK: the score

    private var score: some View {
        let tally = run?["tally"] as? JSON ?? [:]
        return VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                count(tally["found"], "found", Theme.green)
                count(tally["missed"], "missed", Theme.amber)
                count(tally["false_promotions"], "false promotions", Theme.amber)
                count(tally["abstentions"], "abstentions", Theme.dim)
                tile(String(format: "%.1f", tally["review_minutes"] as? Double ?? 0),
                     "review minutes, \((tally["reviewed"] as? [Int])?.first ?? 0) of \(tally["put_to_a_person"] as? Int ?? 0) put to you", Theme.dim)
            }
            if let comparison = run?["comparison"] as? JSON, let detail = comparison["detail"] as? String {
                let status = comparison["status"] as? String
                Text(detail)
                    .font(.system(size: 13 * Theme.scale, weight: .semibold))
                    .foregroundStyle(status == "passed" ? Theme.green : status == "missing" ? Theme.dim : Theme.amber)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text("Found and missed count signals. A signal can also be an abstention. False promotions count negative cases. Abstentions cover all cases.")
                .font(.system(size: 12 * Theme.scale)).foregroundStyle(Theme.faint).fixedSize(horizontal: false, vertical: true)
            VStack(spacing: 0) {
                ForEach(Array(cases.enumerated()), id: \.offset) { i, c in
                    if i > 0 { Hairline() }
                    row(c)
                }
            }
            .panel()
            HStack(spacing: 10) {
                if let base = baseline {
                    Text("Baseline: run \(base["run"] as? String ?? "")" + (base["run"] as? String == run?["run"] as? String ? ", this one." : "."))
                        .font(.system(size: 12.5 * Theme.scale)).foregroundStyle(Theme.dim)
                }
                Spacer()
                Button("Run again") { Task { await start() } }.buttonStyle(SecondaryButton())
                Button("Keep as the baseline") { Task { await keep() } }.buttonStyle(PrimaryButton())
                    .disabled(baseline?["run"] as? String == run?["run"] as? String ||
                              (run?["comparison"] as? JSON)?["status"] as? String == "incomplete")
            }
        }
    }

    private func row(_ c: JSON) -> some View {
        let window = c["window"] as? JSON ?? [:]
        let verdict = c["verdict"] as? String ?? ""
        let shown = (window["words"] as? String) ?? (c["why"] as? String) ?? ""
        let depth = (window["depth_ppt"] as? Double).map { String(format: ", %.2f ppt", $0) } ?? ""
        return HStack(alignment: .firstTextBaseline, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(c["kind"] as? String ?? "").font(.system(size: 13 * Theme.scale, weight: .medium))
                Text(c["about"] as? String ?? "").font(.system(size: 12 * Theme.scale)).foregroundStyle(Theme.faint)
            }
            .frame(width: 230, alignment: .leading)
            Text(shown + depth).font(.system(size: 12.5 * Theme.scale)).foregroundStyle(Theme.dim).frame(maxWidth: .infinity, alignment: .leading)
            VStack(alignment: .leading, spacing: 2) {
                Text(Self.outcomeWords[c["outcome"] as? String ?? ""] ?? "").font(.system(size: 12.5 * Theme.scale))
                // What the reviewer said about a case put to them, beside what it was.
                if let said = (reviews[c["id"] as? String ?? ""] as? JSON)?["decision"] as? String {
                    Text(said == "closer_look" ? "Reviewed: worth a closer look" : "Reviewed: not worth it")
                        .font(.system(size: 11.5 * Theme.scale)).foregroundStyle(Theme.faint)
                }
            }
            .frame(width: 150, alignment: .leading)
            Label(verdict.capitalized, systemImage: verdict == "found" || verdict == "right" ? "checkmark.circle" : verdict == "abstained" ? "circle.dashed" : "xmark.circle")
                .font(.system(size: 12.5 * Theme.scale, weight: .medium))
                .foregroundStyle(verdict == "found" || verdict == "right" ? Theme.green : verdict == "abstained" ? Theme.dim : Theme.amber)
                .frame(width: 140, alignment: .leading)
        }
        .padding(.horizontal, 14).padding(.vertical, 8)
    }

    private static let outcomeWords = ["promoted": "Put to you", "known": "Known object", "artefact": "Artefact",
                                       "rejected": "Nothing there", "abstained": "Held back"]

    private func count(_ pair: Any?, _ label: String, _ color: Color) -> some View {
        let values = pair as? [Int] ?? [0, 0]
        return tile("\(values.first ?? 0) of \(values.last ?? 0)", label, color)
    }

    private func tile(_ value: String, _ label: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(.system(size: 18 * Theme.scale, weight: .semibold)).foregroundStyle(color).monospacedDigit()
            Text(label).font(.system(size: 11.5 * Theme.scale)).foregroundStyle(Theme.faint).fixedSize(horizontal: false, vertical: true)
        }
        .padding(10).frame(maxWidth: .infinity, alignment: .leading).panel(radius: 10)
    }

    // MARK: through the tools

    private func load() async {
        guard let reply = try? await app.engine.callTool("scorecard_runs", [:]),
              let info = (try? JSONSerialization.jsonObject(with: Data(reply.utf8))) as? JSON else { return }
        let listed = info["runs"] as? [JSON] ?? []
        if let id = run?["run"] as? String {
            run = listed.first { $0["run"] as? String == id }
        } else {
            run = listed.first
        }
        baseline = info["baseline"] as? JSON
    }

    private func start() async {
        running = true; problem = ""; skipped = false
        defer { running = false }
        do {
            let reply = try await app.engine.callTool("run_scorecard", [:])
            run = (try? JSONSerialization.jsonObject(with: Data(reply.utf8))) as? JSON
        } catch { problem = "The scorecard did not finish: \(error.localizedDescription)" }
    }

    private func answer(_ c: JSON, _ decision: String) async {
        guard let id = run?["run"] as? String, let caseID = c["id"] as? String else { return }
        saving = true
        defer { saving = false }
        do {
            _ = try await app.engine.callTool("review_scorecard_case", ["run": id, "case_id": caseID, "decision": decision,
                                                                       "seconds": Date().timeIntervalSince(shownAt), "by": app.userName])
            await load()
        } catch { problem = "The review was not saved: \(error.localizedDescription)" }
    }

    private func keep() async {
        guard let id = run?["run"] as? String else { return }
        do {
            _ = try await app.engine.callTool("record_scorecard_baseline", ["run": id])
            await load()
        } catch { problem = "The baseline was not kept: \(error.localizedDescription)" }
    }
}

/// The seasons of a blink side by side, oldest first, with a ring where the track predicts the point in the last one.
private struct SeasonStrip: View {
    let paths: [String]
    let years: [Double]
    let predicted: [Double]
    let shape: [Int]

    var body: some View {
        HStack(spacing: 8) {
            ForEach(Array(paths.enumerated()), id: \.offset) { i, path in
                VStack(spacing: 4) {
                    if let image = NSImage(contentsOfFile: path) {
                        Image(nsImage: image).resizable().interpolation(.none).aspectRatio(contentMode: .fit)
                            .overlay {
                                if i == paths.count - 1, predicted.count == 2, shape.count == 2 {
                                    GeometryReader { geo in
                                        // Row 0 of the grid is the south edge; the picture starts at the top.
                                        let x = (predicted[0] + 0.5) / Double(shape[1]) * geo.size.width
                                        let y = (Double(shape[0]) - 0.5 - predicted[1]) / Double(shape[0]) * geo.size.height
                                        Circle().stroke(Theme.amber, lineWidth: 2).frame(width: 20, height: 20).position(x: x, y: y)
                                    }
                                }
                            }
                            .clipShape(RoundedRectangle(cornerRadius: 6))
                    }
                    Text(i < years.count ? String(format: "%.0f", years[i]) + (i == paths.count - 1 ? ", held back" : "") : "")
                        .font(.system(size: 11.5 * Theme.scale)).foregroundStyle(Theme.faint)
                }
            }
        }
        .frame(maxWidth: 640)
    }
}


/// A moving point's track drawn from its numbers, for a case saved before its season pictures were kept: three seasons
/// along a line, the ring where the fourth was predicted, and where the point was found, the offset drawn to scale.
struct TrackSketch: View {
    let offset: Double
    /// Points on screen for one NEOWISE pixel, so an offset of half a pixel reads at a glance.
    private let pixel: CGFloat = 22

    var body: some View {
        Canvas { context, size in
            context.fill(Path(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: 10), with: .color(.black.opacity(0.35)))
            // A fixed scatter of faint stars, the same each time.
            var seed: UInt64 = 7
            for _ in 0..<40 {
                seed = seed &* 6364136223846793005 &+ 1442695040888963407
                let x = CGFloat(seed >> 33 % 1000) / 1000 * size.width
                seed = seed &* 6364136223846793005 &+ 1442695040888963407
                let y = CGFloat(seed >> 33 % 1000) / 1000 * size.height
                context.fill(Path(ellipseIn: CGRect(x: x, y: y, width: 1.6, height: 1.6)), with: .color(.white.opacity(0.25)))
            }
            let start = CGPoint(x: size.width * 0.12, y: size.height * 0.72)
            let step = CGSize(width: size.width * 0.2, height: -size.height * 0.14)
            let seasons = (0..<4).map { CGPoint(x: start.x + step.width * CGFloat($0), y: start.y + step.height * CGFloat($0)) }
            var line = Path()
            line.move(to: seasons[0])
            line.addLine(to: seasons[3])
            context.stroke(line, with: .color(Theme.tan.opacity(0.5)), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
            for (i, p) in seasons.prefix(3).enumerated() {
                context.fill(Path(ellipseIn: CGRect(x: p.x - 4, y: p.y - 4, width: 8, height: 8)), with: .color(Theme.tan))
                context.draw(Text("season \(i + 1)").font(.system(size: 10.5 * Theme.scale)).foregroundStyle(Theme.dim), at: CGPoint(x: p.x, y: p.y + 16))
            }
            let predicted = seasons[3]
            context.stroke(Path(ellipseIn: CGRect(x: predicted.x - pixel, y: predicted.y - pixel, width: pixel * 2, height: pixel * 2)),
                           with: .color(Theme.accent), lineWidth: 1.5)
            context.draw(Text("predicted").font(.system(size: 10.5 * Theme.scale)).foregroundStyle(Theme.accent),
                         at: CGPoint(x: predicted.x, y: predicted.y - pixel - 10))
            let found = CGPoint(x: predicted.x + CGFloat(offset) * pixel * 0.8, y: predicted.y + CGFloat(offset) * pixel * 0.6)
            context.fill(Path(ellipseIn: CGRect(x: found.x - 4.5, y: found.y - 4.5, width: 9, height: 9)), with: .color(offset < 1 ? Theme.green : Theme.amber))
            context.draw(Text(String(format: "found, %.2f px off", offset)).font(.system(size: 10.5 * Theme.scale)).foregroundStyle(Theme.text),
                         at: CGPoint(x: found.x + 8, y: found.y + 14), anchor: .leading)
        }
        .frame(height: 150)
        .accessibilityLabel(String(format: "Three seasons along a line, and the point found %.2f pixel from the predicted fourth position", offset))
    }
}

