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
            Text("AstroHunter's screen runs on twelve cases whose answers are known: two known planets, two eclipsing binaries, dips injected at 500, 1,500 and 5,000 ppm, a window with nothing in it, a window on a momentum dump, a position TESS never observed, a known mover and a field with none. You review the cases it would send to you without their answers, then see the score.")
                .font(.system(size: 13 * Theme.scale)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if running {
                        HStack(spacing: 8) { TransitIndicator(); Text("Running the twelve cases. About three minutes, longer the first time while the files download.") }
                            .font(.system(size: 13 * Theme.scale))
                    } else if run == nil {
                        Button("Run the scorecard") { Task { await start() } }.buttonStyle(PrimaryButton()).disabled(!app.engine.ready)
                    } else if let next = toReview.first, !skipped {
                        reviewCard(next)
                    } else {
                        score
                    }
                    if !problem.isEmpty { Label(problem, systemImage: "exclamationmark.triangle").foregroundStyle(Theme.amber).font(.system(size: 13 * Theme.scale)) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            // Tall enough for a case and its light curve; a sheet does not grow with what scrolls inside it.
            .frame(height: run == nil && !running ? 60 : max(420, min(620, app.windowSize.height - 240)))
        }
        .padding(24)
        .frame(width: min(900, max(560, app.windowSize.width - 40)))
        .background(Theme.bg).foregroundStyle(Theme.text)
        .task { await load() }
    }

    // MARK: reviewing, without the answer

    private func reviewCard(_ c: JSON) -> some View {
        let window = c["window"] as? JSON ?? [:]
        let done = (cases.filter { $0["outcome"] as? String == "promoted" }.count) - toReview.count
        return VStack(alignment: .leading, spacing: 12) {
            Text("Case \(done + 1) of \(done + toReview.count) put to you").font(.system(size: 15 * Theme.scale, weight: .semibold))
            Text("The screen saw something in this window and found nothing on record to explain it. Is it worth a closer look? What it is stays hidden until you answer.")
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
                Text(String(format: "A point moving %.1f arcseconds a year through three NEOWISE seasons lands %.2f pixel from where it was predicted in the fourth.",
                            window["speed_arcsec_yr"] as? Double ?? 0, offset))
                    .font(.system(size: 13.5 * Theme.scale)).padding(14).frame(maxWidth: .infinity, alignment: .leading).panel()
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
            Text("Found and missed are out of the cases with something real in them; false promotions out of those with nothing real; abstentions out of every case.")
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
                    .disabled(baseline?["run"] as? String == run?["run"] as? String)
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
        run = (info["runs"] as? [JSON])?.first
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
