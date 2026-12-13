import Charts
import Combine
import SwiftUI

/// What a project's case record holds, read straight from its case/ folder, so the page works offline.
struct SkyCase {
    struct VerificationGate: Identifiable, Equatable {
        let id: String
        let title: String
        let status: String   // "passed", "failed", or "untested"
        let summary: String
        let coverageLimit: String
    }

    static let gateOrder: [(id: String, title: String)] = [
        ("G1", "Calibration lock"),
        ("G2", "Blind positive controls"),
        ("G3", "Null / scramble controls"),
        ("G4", "Injection–recovery"),
        ("G5", "Known-catalogue clearance"),
        ("G6", "Pixel / independent exposures"),
        ("G7", "Prior-art sweep"),
        ("G8", "Reproducible package & replication"),
    ]

    var target: JSON = [:]
    var predictions: [JSON] = []
    var reveals: [String: JSON] = [:]
    var drawn: [String: [JSON]] = [:]
    var decisions: [JSON] = []
    var reasons: JSON = [:]
    var verification: JSON = [:]
    var corrections: [JSON] = []
    var excluded: [JSON] = []
    var egress: JSON = [:]

    var gates: [VerificationGate] {
        let stored = verification["gates"] as? [String: JSON] ?? [:]
        return Self.gateOrder.map { entry in
            var g = stored[entry.id] ?? [:]
            // Older snapshots counted opinions on supplied measurements as independent replication.
            if entry.id == "G8", (g["recorded"] as? String ?? "").isEmpty,
               (g["measured"] as? JSON)?["opinions"] != nil {
                g = ["summary": "Second opinion received. Independent replication is still untested."]
            }
            let raw = (g["status"] as? String ?? "untested").lowercased()
            let st = ["passed", "failed", "untested"].contains(raw) ? raw : "untested"
            return VerificationGate(
                id: entry.id,
                title: g["title"] as? String ?? entry.title,
                status: st,
                summary: g["summary"] as? String ?? "Not run yet.",
                coverageLimit: g["coverage_limit"] as? String ?? ""
            )
        }
    }

    var gateCounts: (passed: Int, failed: Int, untested: Int) {
        let list = gates
        return (
            passed: list.filter { $0.status == "passed" }.count,
            failed: list.filter { $0.status == "failed" }.count,
            untested: list.filter { $0.status == "untested" }.count
        )
    }

    static func exists(_ root: String) -> Bool { FileManager.default.fileExists(atPath: root + "/case/target.json") }

    static func read(_ root: String) -> SkyCase? {
        func json(_ path: String) -> Any? { FileManager.default.contents(atPath: path).flatMap { try? JSONSerialization.jsonObject(with: $0) } }
        func files(_ folder: String) -> [String] {
            ((try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? []).filter { $0.hasSuffix(".json") && !$0.hasPrefix(".") }.sorted()
        }
        guard let target = json(root + "/case/target.json") as? JSON else { return nil }
        var found = SkyCase(target: target)
        found.predictions = files(root + "/case/predictions").compactMap { json(root + "/case/predictions/" + $0) as? JSON }
        for name in files(root + "/case/reveals") {
            if let r = json(root + "/case/reveals/" + name) as? JSON, let pid = r["prediction"] as? String { found.reveals[pid] = r }
        }
        for p in found.predictions {
            guard let pid = p["id"] as? String else { continue }
            found.drawn[pid] = files(root + "/case/windows/" + pid).compactMap { json(root + "/case/windows/" + pid + "/" + $0) as? JSON }
        }
        found.decisions = (json(root + "/case/decisions.json") as? [JSON] ?? []).filter { $0["undone_at"] == nil }
        found.reasons = json(root + "/case/reasons.json") as? JSON ?? [:]
        found.verification = json(root + "/case/verification.json") as? JSON ?? [:]
        found.corrections = json(root + "/case/corrections.json") as? [JSON] ?? []
        found.excluded = json(root + "/case/excluded.json") as? [JSON] ?? []
        found.egress = json(root + "/case/egress.json") as? JSON ?? [:]
        return found
    }
}

/// A star's project: its target, each saved prediction with the windows it names, what the reveal showed, the light
/// curve around a window, and the person's decision.
struct StarView: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var store: ProjectStore
    @State private var sky: SkyCase?
    @State private var chosen: Double?
    /// The prediction open below the list, when the case holds more than one.
    @State private var picked: String?
    @State private var reviewing = false
    @State private var decision = ""
    @State private var reason = ""
    @State private var busy = false
    @State private var sharing = false
    @State private var problem = ""
    /// The windows with too little data to measure, folded away under the ones that were measured until asked for.
    @State private var showThin = false
    private let tick = Timer.publish(every: 3, on: .main, in: .common).autoconnect()

    private static let keys: [(id: String, words: String, key: String)] = [
        ("artefact", "Artefact", "1"), ("known_object", "Known object", "2"), ("other_star", "Other star", "3"), ("closer_look", "Worth a closer look", "4"),
    ]

    var body: some View {
        ScrollViewReader { reader in
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if let sky {
                    header(sky.target)
                    if let ra = sky.target["ra_deg"] as? Double, let dec = sky.target["dec_deg"] as? Double {
                        NearbyStarsSkyView(query: sky.target["name"] as? String ?? "", ra: ra, dec: dec)
                    }
                    if let root = store.current?.path,
                       let tic = (sky.target["ids"] as? [String: String])?["TIC"], !tic.isEmpty {
                        OrbitTimelineView(projectPath: root, tic: tic) { btjd in
                            chosen = btjd
                        }
                    }
                    if sky.predictions.count > 1 { predictionList(sky) }
                    if let prediction = sky.predictions.first(where: { $0["id"] as? String == picked }) ?? sky.predictions.last {
                        if prediction["kind"] as? String == "motion_track" {
                            blinkSection(prediction, sky)
                        } else {
                            predictionSection(prediction, sky)
                        }
                    } else {
                        nothingYet
                    }
                }
                if !problem.isEmpty {
                    Label(problem, systemImage: "exclamationmark.triangle").font(.system(size: 13 * Theme.scale)).foregroundStyle(Theme.amber)
                }
            }
            .padding(24).frame(maxWidth: 860, alignment: .leading).frame(maxWidth: .infinity)
        }
        // Decide, from Home or the overview, brings the decision into view.
        .onChange(of: app.scrollToDecision) { withAnimation(Motion.ease(0.3)) { reader.scrollTo("decide", anchor: .top) } }
        .onAppear { if app.scrollToDecision > 0 { DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { reader.scrollTo("decide", anchor: .top) } } }
        }
        .sheet(isPresented: $reviewing, onDismiss: changed) {
            DecisionReview(projects: store.projects)
        }
        .onAppear(perform: reload)
        .onChange(of: store.current?.path) { decision = ""; reason = ""; reload() }
        .onReceive(tick) { _ in reload() }
    }

    private func reload() {
        guard let root = store.current?.path else { sky = nil; return }
        sky = SkyCase.read(root)
    }

    /// After an action changes the case, the project's header and overview, which read the same record, redraw too.
    private func changed() {
        reload()
        store.objectWillChange.send()
    }

    // MARK: the target

    private func header(_ t: JSON) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(t["name"] as? String ?? "Target").font(.system(size: 22 * Theme.scale, weight: .bold))
                Spacer()
                Button("Review decisions") { reviewing = true }.buttonStyle(SecondaryButton()).disabled(busy)
            }
            Text(position(t)).font(.system(size: 13 * Theme.scale)).foregroundStyle(Theme.dim).textSelection(.enabled)
            let ids = (t["ids"] as? [String: String] ?? [:]).sorted { $0.key < $1.key }
            if !ids.isEmpty {
                Flow(spacing: 8) {
                    ForEach(ids, id: \.key) { id in
                        Badge(text: "\(id.key) \(id.value)", color: Theme.dim).textSelection(.enabled)
                    }
                }
            }
        }
    }

    private func position(_ t: JSON) -> String {
        let ra = (t["ra_deg"] as? Double).map { String(format: "%.5f°", $0) } ?? "?"
        let dec = (t["dec_deg"] as? Double).map { String(format: "%+.5f°", $0).replacingOccurrences(of: "-", with: "−") } ?? "?"
        let epoch = (t["epoch"] as? Double).map { "J" + String(format: "%.0f", $0) } ?? ""
        return "RA \(ra) · Dec \(dec) · \(t["frame"] as? String ?? "ICRS"), \(epoch)"
    }

    private var nothingYet: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("No prediction yet").font(.system(size: 16 * Theme.scale, weight: .semibold))
            Text("Ask the agent to fetch later observations, held back, and save a prediction about them. Then reveal them here.")
                .font(.system(size: 13.5 * Theme.scale)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading).panel()
    }

    // MARK: the prediction and its windows

    /// How far a prediction's reveal supports it: windows that dimmed or landed, less those that did not.
    /// Unrevealed predictions sort last.
    private static func strength(_ reveal: JSON?) -> Int {
        guard let windows = reveal?["windows"] as? [JSON] else { return Int.min }
        return windows.reduce(0) { total, w in
            switch w["state"] as? String {
            case "both_dim", "dims", "lands": return total + 1
            case "disagree", "no_dip", "misses": return total - 1
            default: return total
            }
        }
    }

    /// Every prediction on the target, the best supported first, so the strongest lead is at the top as a search goes on.
    private func predictionList(_ sky: SkyCase) -> some View {
        let ordered = sky.predictions.sorted { a, b in
            Self.strength(sky.reveals[a["id"] as? String ?? ""]) > Self.strength(sky.reveals[b["id"] as? String ?? ""])
        }
        let open = picked ?? (sky.predictions.last?["id"] as? String)
        return PageSection(title: "\(sky.predictions.count) predictions", caption: "The best supported first. Press one to open it below.") {
            VStack(spacing: 0) {
                ForEach(Array(ordered.enumerated()), id: \.offset) { i, p in
                    let pid = p["id"] as? String ?? ""
                    if i > 0 { Hairline() }
                    Button { picked = pid; chosen = nil } label: {
                        HStack(spacing: 10) {
                            Text(pid).font(.system(size: 13.5 * Theme.scale, weight: .semibold))
                            Text(summary(p)).font(.system(size: 12.5 * Theme.scale)).foregroundStyle(Theme.dim).lineLimit(1)
                            Spacer()
                            if let windows = sky.reveals[pid]?["windows"] as? [JSON] {
                                // One small cell per window, coloured by what it showed, as in the strip under the prediction.
                                HStack(spacing: 4) {
                                    ForEach(Array(windows.enumerated()), id: \.offset) { _, w in
                                        let state = w["state"] as? String ?? ""
                                        let style = Self.style(state)
                                        RoundedRectangle(cornerRadius: 3, style: .continuous)
                                            .fill(state == "too_little_data" ? Color.clear : style.color.opacity(0.7))
                                            .overlay(RoundedRectangle(cornerRadius: 3, style: .continuous)
                                                .strokeBorder(state == "too_little_data" ? Theme.faint.opacity(0.6) : .clear, style: StrokeStyle(lineWidth: 1, dash: [2, 2])))
                                            .frame(width: 12, height: 14)
                                    }
                                }
                                .help(revealWords(sky.reveals[pid]))
                                .accessibilityLabel(revealWords(sky.reveals[pid]))
                            } else {
                                Text("Not revealed").font(.system(size: 12.5 * Theme.scale)).foregroundStyle(Theme.faint)
                            }
                        }
                        .padding(.horizontal, 14).padding(.vertical, 10)
                        .background(open == pid ? Theme.ink.opacity(0.07) : .clear).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .panel()
        }
    }

    private func summary(_ p: JSON) -> String {
        if let period = (p["basis"] as? JSON)?["period_days"] as? Double { return String(format: "an orbit of %.3f days", period) }
        return "a track through earlier seasons"
    }

    /// What a reveal showed, counted by kind of window, such as "2 dim · 1 no dip".
    private func revealWords(_ reveal: JSON?) -> String {
        guard let windows = reveal?["windows"] as? [JSON] else { return "Not revealed" }
        var counts: [(String, Int)] = []
        for w in windows {
            let words = (w["words"] as? String ?? "").lowercased()
            if let i = counts.firstIndex(where: { $0.0 == words }) { counts[i].1 += 1 } else { counts.append((words, 1)) }
        }
        // "1 dims" reads badly: the count is one window that dims.
        return counts.map { words, count in
            words == "dims" ? (count == 1 ? "1 window dims" : "\(count) windows dim") : "\(count) \(words)"
        }.joined(separator: " · ")
    }

    private func predictionSection(_ p: JSON, _ sky: SkyCase) -> some View {
        let pid = p["id"] as? String ?? ""
        let reveal = sky.reveals[pid]
        return PageSection(title: "Prediction \(pid)", caption: basis(p)) {
            VStack(alignment: .leading, spacing: 14) {
                if let reveal {
                    windowsRevealed(reveal)
                    if let root = store.current?.path {
                        SkyLightCurve(root: root, prediction: p, focus: chosen).id(root + pid)
                        SkyPixels(root: root, prediction: p, focus: chosen).id(root + pid + "-pixels")
                    }
                    if let center = chosen ?? firstDrawn(sky.drawn[pid] ?? []) ?? (reveal["windows"] as? [JSON])?.first?["center"] as? Double {
                        WindowChart(drawn: sky.drawn[pid] ?? [], center: center, duration: (p["basis"] as? JSON)?["duration_hours"] as? Double ?? 0)
                    }
                    HStack(spacing: 10) {
                        Button { Task { await shareCard(p, sky) } } label: { Label(sharing ? "Drawing the card…" : "Share card", systemImage: "square.and.arrow.up") }
                            .buttonStyle(SecondaryButton()).disabled(sharing)
                        Text("The clearest window, its pixels and the reasons for and against, as one picture saved in the project's reports folder.")
                            .font(.system(size: 12.5 * Theme.scale)).foregroundStyle(Theme.faint).fixedSize(horizontal: false, vertical: true)
                    }
                    Text("Two reductions of one sector are one observation of the sky. Only the sign is read: no false-alarm probability is estimated.")
                        .font(.system(size: 12.5 * Theme.scale)).foregroundStyle(Theme.faint).fixedSize(horizontal: false, vertical: true)
                    decide(sky)
                } else {
                    windowsWaiting(p)
                    HStack(spacing: 12) {
                        Button { Task { await revealNow(pid) } } label: {
                            Label(busy ? "Opening and measuring…" : "Reveal later data", systemImage: "eye")
                        }
                        .buttonStyle(PrimaryButton()).disabled(busy)
                        Text("Opens the held-back observations and measures every window. The prediction cannot change after this.")
                            .font(.system(size: 12.5 * Theme.scale)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
    }

    /// The centre of the first window with observations to draw, so the chart does not open empty.
    private func firstDrawn(_ drawn: [JSON]) -> Double? {
        drawn.first { !(($0["points"] as? [[Double]]) ?? []).isEmpty }?["center"] as? Double
    }

    private func basis(_ p: JSON) -> String {
        let b = p["basis"] as? JSON ?? [:]
        var words: [String] = []
        if let dips = b["dips_btjd"] as? [Double], dips.count == 2, let cycles = b["cycles"] as? Int, let period = b["period_days"] as? Double {
            words.append(String(format: "Two dips %.2f days apart, %d cycles: an orbit of %.5f days.", dips[1] - dips[0], cycles, period))
        }
        let when = Self.day(p["saved"] as? String)
        words.append("Saved by \(p["saved_by"] as? String ?? "someone") on \(when), before its observations were opened.")
        return words.joined(separator: " ")
    }

    /// A saved time (UTC, ISO 8601) as a date on this Mac's calendar, such as "4 Dec 2026".
    private static func day(_ iso: String?) -> String {
        guard let iso, let date = ISO8601DateFormatter().date(from: iso) else { return "" }
        return date.formatted(.dateTime.day().month(.abbreviated).year())
    }

    private func windowsWaiting(_ p: JSON) -> some View {
        // Each reduction of a sector has its own window; the person sees one row per predicted dip.
        let windows = p["windows"] as? [JSON] ?? []
        var seen = Set<Double>()
        let dips = windows.filter { seen.insert(($0["center"] as? Double) ?? 0).inserted }
        return VStack(spacing: 0) {
            ForEach(Array(dips.enumerated()), id: \.offset) { i, w in
                if i > 0 { Hairline() }
                HStack(spacing: 10) {
                    Text(windowTitle(w)).font(.system(size: 13.5 * Theme.scale, weight: .medium))
                    Text(reductions(windows, center: w["center"] as? Double ?? 0)).font(.system(size: 12.5 * Theme.scale)).foregroundStyle(Theme.faint)
                    Spacer()
                    Label("Not opened yet", systemImage: "lock").font(.system(size: 12.5 * Theme.scale)).foregroundStyle(Theme.dim)
                }
                .padding(.horizontal, 14).padding(.vertical, 12)
            }
        }
        .panel()
    }

    private func windowTitle(_ w: JSON) -> String {
        let ids = (w["observation_ids"] as? [String]) ?? []
        let sector = ids.first.flatMap { $0.split(separator: "-").dropFirst().first }.map { "Sector \(Int($0.dropFirst()) ?? 0)" } ?? "Window"
        return sector + String(format: " · BTJD %.3f", w["center"] as? Double ?? 0)
    }

    private func reductions(_ windows: [JSON], center: Double) -> String {
        var names: [String] = []
        for w in windows where abs((w["center"] as? Double ?? 0) - center) < 1e-6 {
            for id in (w["observation_ids"] as? [String]) ?? [] {
                if let last = id.split(separator: "-").last { names.append(String(last)) }
            }
        }
        return names.sorted { $0 == "SPOC" ? true : $1 == "SPOC" ? false : $0 < $1 }.joined(separator: " and ")
    }

    private func windowsRevealed(_ reveal: JSON) -> some View {
        let all = reveal["windows"] as? [JSON] ?? []
        let measured = all.filter { $0["state"] as? String != "too_little_data" }
        let selected = chosen ?? (measured.first ?? all.first)?["center"] as? Double
        let thin = all.filter { $0["state"] as? String == "too_little_data" }
        let thinSectors = Array(Set(thin.compactMap { $0["sector"] as? String })).sorted { (Int($0) ?? 0) < (Int($1) ?? 0) }
        return VStack(alignment: .leading, spacing: 12) {
            WindowStrip(windows: all, selected: selected) { chosen = $0 }
            if !measured.isEmpty {
                VStack(spacing: 0) {
                    ForEach(Array(measured.enumerated()), id: \.offset) { i, w in
                        if i > 0 { Hairline() }
                        windowRow(w, reveal, selected: selected)
                    }
                }
                .panel()
            }
            if !thin.isEmpty {
                VStack(spacing: 0) {
                    Button { withAnimation(Motion.ease(0.2)) { showThin.toggle() } } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "circle.dashed").foregroundStyle(Theme.faint)
                            Text("\(thin.count) window\(thin.count == 1 ? "" : "s") with too little data")
                                .font(.system(size: 13 * Theme.scale, weight: .medium))
                            Text("sector\(thinSectors.count == 1 ? "" : "s") " + thinSectors.joined(separator: ", "))
                                .font(.system(size: 12.5 * Theme.scale)).foregroundStyle(Theme.faint)
                            Spacer()
                            Image(systemName: "chevron.right").font(.system(size: 10 * Theme.scale, weight: .semibold)).foregroundStyle(Theme.faint)
                                .rotationEffect(.degrees(showThin ? 90 : 0))
                        }
                        .padding(.horizontal, 14).padding(.vertical, 10).contentShape(Rectangle())
                    }
                    .buttonStyle(RowButton())
                    .help("TESS was not watching, or watched too little, during these windows. They are not counted for or against.")
                    if showThin {
                        ForEach(Array(thin.enumerated()), id: \.offset) { _, w in
                            Hairline()
                            windowRow(w, reveal, selected: selected)
                        }
                    }
                }
                .panel()
            }
        }
    }

    private func windowRow(_ w: JSON, _ reveal: JSON, selected: Double?) -> some View {
        let center = w["center"] as? Double ?? 0
        return Button { chosen = center } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 10) {
                    Text("Sector \(w["sector"] as? String ?? "?")").font(.system(size: 13.5 * Theme.scale, weight: .semibold))
                    Text(String(format: "BTJD %.3f", center)).font(.system(size: 12.5 * Theme.scale)).foregroundStyle(Theme.faint)
                    Spacer()
                    state(w["state"] as? String ?? "", w["words"] as? String ?? "")
                }
                ForEach(rows(reveal, center: center), id: \.self) { line in
                    Text(line).font(.system(size: 12.5 * Theme.scale).monospacedDigit()).foregroundStyle(Theme.dim)
                }
            }
            .padding(.horizontal, 14).padding(.vertical, 12).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
        }
        .buttonStyle(RowButton(selected: selected == center))
        .accessibilityLabel("Sector \(w["sector"] as? String ?? ""), \(w["words"] as? String ?? "")")
    }

    /// One line per reduction: the light lost at the centre and an hour either side, or that there was too little data.
    private func rows(_ reveal: JSON, center: Double) -> [String] {
        let results = (reveal["results"] as? [JSON] ?? []).filter { abs(($0["center"] as? Double ?? 0) - center) < 1e-6 }
        var byReduction: [String: [Int: Double?]] = [:]
        for r in results {
            let reduction = r["reduction"] as? String ?? "?"
            byReduction[reduction, default: [:]][r["offset_hours"] as? Int ?? 0] = r["depth_ppt"] as? Double
        }
        return byReduction.keys.sorted { $0 == "SPOC" ? true : $1 == "SPOC" ? false : $0 < $1 }.map { reduction in
            let at = byReduction[reduction] ?? [:]
            func ppt(_ h: Int) -> String { (at[h] ?? nil).map { String(format: "%+.2f", $0).replacingOccurrences(of: "-", with: "−") } ?? "—" }
            if (at[0] ?? nil) == nil { return "\(reduction.padding(toLength: 5, withPad: " ", startingAt: 0)) too little data in the window" }
            return "\(reduction.padding(toLength: 5, withPad: " ", startingAt: 0)) \(ppt(0)) ppt at the centre, \(ppt(-1)) and \(ppt(1)) an hour either side"
        }
    }

    private func state(_ id: String, _ words: String) -> some View {
        let style = Self.style(id)
        return Label(words, systemImage: style.icon).font(.system(size: 12.5 * Theme.scale, weight: .semibold)).foregroundStyle(style.color)
    }

    /// The drawing and colour of a window's result, the same on its row and in the strip of windows.
    static func style(_ id: String) -> (icon: String, color: Color) {
        let icon = ["both_dim": "arrow.down.circle.fill", "dims": "arrow.down.circle", "disagree": "arrow.up.arrow.down.circle",
                    "no_dip": "minus.circle", "too_little_data": "circle.dashed", "lands": "sky.transit", "misses": "xmark.circle",
                    "nothing_there": "circle.dashed", "within_noise": "waveform.path"][id] ?? "questionmark.circle"
        let color = ["both_dim": Theme.green, "dims": Theme.green, "disagree": Theme.amber, "no_dip": Theme.dim, "too_little_data": Theme.faint,
                     "lands": Theme.green, "misses": Theme.amber, "nothing_there": Theme.faint, "within_noise": Theme.dim][id] ?? Theme.dim
        return (icon, color)
    }

    // MARK: a blink between seasons

    private func blinkSection(_ p: JSON, _ sky: SkyCase) -> some View {
        let pid = p["id"] as? String ?? ""
        let basis = p["basis"] as? JSON ?? [:]
        let grid = basis["grid"] as? JSON ?? [:]
        let scale = grid["scale_arcsec"] as? Double ?? 1.375
        let reveal = sky.reveals[pid]
        let training = (basis["training_seasons"] as? [Int]) ?? []
        let held = basis["held_back_season"] as? Int ?? -1
        let mjd = ((basis["training_mjd"] as? [Double]) ?? []) + [((p["windows"] as? [JSON])?.first?["center"] as? Double) ?? 0]
        return PageSection(title: "Prediction \(pid)", caption: motionBasis(p)) {
            VStack(alignment: .leading, spacing: 14) {
                BlinkView(root: store.current?.path ?? "", pid: pid, seasons: training + [held], mjd: mjd, revealed: reveal != nil,
                          predicted: ((p["windows"] as? [JSON]) ?? []).compactMap { $0["predicted_xy"] as? [Double] },
                          found: ((reveal?["windows"] as? [JSON]) ?? []).compactMap { $0["found_xy"] as? [Double] },
                          shape: grid["shape"] as? [Int] ?? [101, 145], scale: scale)
                if let reveal {
                    VStack(spacing: 0) {
                        ForEach(Array(((reveal["windows"] as? [JSON]) ?? []).enumerated()), id: \.offset) { i, w in
                            if i > 0 { Hairline() }
                            HStack(spacing: 10) {
                                Text("Track \(i + 1)").font(.system(size: 13.5 * Theme.scale, weight: .semibold))
                                Text(trackWords(w, scale: scale)).font(.system(size: 12.5 * Theme.scale)).foregroundStyle(Theme.dim)
                                Spacer()
                                state(w["state"] as? String ?? "", w["words"] as? String ?? "")
                            }
                            .padding(.horizontal, 14).padding(.vertical, 12)
                        }
                    }
                    .panel()
                    decide(sky)
                } else {
                    HStack(spacing: 12) {
                        Button { Task { await revealNow(pid) } } label: {
                            Label(busy ? "Opening and measuring…" : "Reveal later data", systemImage: "eye")
                        }
                        .buttonStyle(PrimaryButton()).disabled(busy)
                        Text("Opens the held-back season and looks for the point near each ring. The prediction cannot change after this.")
                            .font(.system(size: 12.5 * Theme.scale)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
    }

    private func motionBasis(_ p: JSON) -> String {
        let n = (p["windows"] as? [JSON])?.count ?? 0
        let speed = ((p["windows"] as? [JSON])?.first?["track"] as? JSON)?["speed_arcsec_yr"] as? Double
        var words = n == 1 ? "One point moves in a straight line through three seasons" : "\(n) possible tracks through three seasons"
        if let speed, n == 1 { words += String(format: ", %.1f arcseconds a year", speed) }
        return words + ". Saved by \(p["saved_by"] as? String ?? "someone") on \(Self.day(p["saved"] as? String)), before the last season was opened."
    }

    private func trackWords(_ w: JSON, scale: Double) -> String {
        guard let offset = w["offset_pixels"] as? Double else { return "no point found in the last season" }
        return String(format: "%.2f pixel (%.2f″) from the prediction", offset, offset * scale)
    }


    // MARK: the light curve around a window

    // MARK: deciding

    private func decide(_ sky: SkyCase) -> some View {
        let before = sky.reasons["before_closer_look"] as? [String] ?? []
        let blocked = decision == "closer_look" && !before.isEmpty
        let pros = Self.grouped(sky.reasons["for"] as? [String] ?? [])
        let cons = Self.grouped(sky.reasons["against"] as? [String] ?? [])
        let open = Self.grouped(sky.reasons["open"] as? [String] ?? [])
        return VStack(alignment: .leading, spacing: 16) {
            Text("Decide").font(.system(size: 18 * Theme.scale, weight: .bold)).id("decide")
            Flow(spacing: 8) {
                Button { Task { await checkNow() } } label: { Label(busy ? "Checking…" : "Run the checks", systemImage: "checklist") }
                    .buttonStyle(SecondaryButton()).disabled(busy)
                    .help(sky.reasons.isEmpty ? "Searches the catalogues, the quality flags, the pixels and known asteroids." : "Run them again after new observations.")
                Button { Task { await opinionNow() } } label: { Label("Ask a second opinion", systemImage: "person.2") }
                    .buttonStyle(SecondaryButton()).disabled(busy || app.secondOpinionModels.isEmpty)
                    .help(app.secondOpinionModels.isEmpty ? "Add an Anthropic or OpenAI API key, or a local vision server, in Settings for second opinions" : "A different model judges the same pictures and measurements")
            }
            ReasonBalance(pros: pros.count, cons: cons.count, open: open.count)
            // Two columns when the pane is wide enough for both to read, one above the other when not.
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: 12) {
                    reasonList("For", pros, icon: "plus.circle.fill", color: Theme.green).frame(minWidth: 280, idealWidth: 300)
                    reasonList("Against", cons, icon: "minus.circle.fill", color: Theme.amber).frame(minWidth: 280, idealWidth: 300)
                }
                VStack(alignment: .leading, spacing: 12) {
                    reasonList("For", pros, icon: "plus.circle.fill", color: Theme.green)
                    reasonList("Against", cons, icon: "minus.circle.fill", color: Theme.amber)
                }
            }
            if !open.isEmpty { reasonList("Still open", open, icon: "circle.dashed", color: Theme.faint) }
            if let latest = sky.decisions.last {
                Label("\(latest["words"] as? String ?? ""), by \(latest["by"] as? String ?? "") on \(Self.day(latest["decided"] as? String)): \(latest["reason"] as? String ?? "")",
                      systemImage: "checkmark.seal.fill")
                    .font(.system(size: 13 * Theme.scale)).foregroundStyle(Theme.text).fixedSize(horizontal: false, vertical: true)
                    .padding(12).frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 10).fill(Theme.green.opacity(0.1)))
            }
            Hairline()
            Text("What do you think it is?").font(.system(size: 14 * Theme.scale, weight: .semibold))
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 260), spacing: 10, alignment: .top)], spacing: 10) {
                ForEach(Self.keys, id: \.id) { k in
                    let on = decision == k.id
                    Button { withAnimation(Motion.ease(0.15)) { decision = k.id } } label: {
                        HStack(alignment: .top, spacing: 12) {
                            Image(systemName: Self.meaning[k.id]?.icon ?? "circle").font(.system(size: 16 * Theme.scale))
                                .foregroundStyle(on ? Theme.accent : Theme.tan).frame(width: 24)
                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    Text(k.words).font(.system(size: 13.5 * Theme.scale, weight: .semibold))
                                    Spacer()
                                    Text(k.key).font(.system(size: 11 * Theme.scale, weight: .medium).monospacedDigit()).foregroundStyle(Theme.faint)
                                        .frame(width: 18, height: 18).background(RoundedRectangle(cornerRadius: 4).strokeBorder(Theme.line))
                                }
                                Text(Self.meaning[k.id]?.words ?? "").font(.system(size: 12 * Theme.scale)).foregroundStyle(Theme.dim)
                                    .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .padding(12).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(on ? Theme.accent.opacity(0.14) : Theme.ink.opacity(0.04)))
                        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(on ? Theme.accent : Theme.line, lineWidth: on ? 1.5 : 1))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .keyboardShortcut(KeyEquivalent(Character(k.key)), modifiers: [])
                    .help("\(k.words) (\(k.key))")
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            TextField("Your reason, in a sentence or two. It is saved with your name.", text: $reason, axis: .vertical)
                .textFieldStyle(.plain).font(.system(size: 13 * Theme.scale)).lineLimit(3...6)
                .padding(12).background(RoundedRectangle(cornerRadius: 10).fill(Theme.ink.opacity(0.05)))
                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Theme.line))
            HStack(spacing: 12) {
                Button { Task { await decideNow() } } label: { Text(busy ? "Saving…" : "Save decision") }
                    .buttonStyle(PrimaryButton())
                    .disabled(busy || decision.isEmpty || reason.trimmingCharacters(in: .whitespaces).isEmpty || blocked)
                    .help(decision.isEmpty ? "Choose a decision first" : blocked ? "Not yet: " + before.joined(separator: "; ")
                          : reason.isEmpty ? "Give a reason" : "Saved with your name, \(app.userName)")
                if blocked {
                    Label("Not yet: " + before.joined(separator: "; ") + ".", systemImage: "lock")
                        .font(.system(size: 12.5 * Theme.scale)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
                } else if !app.userName.isEmpty {
                    Text("Signed as \(app.userName)").font(.system(size: 12 * Theme.scale)).foregroundStyle(Theme.faint)
                }
            }
        }
        .padding(16).panel()
    }

    /// What each decision means, in a line, with its drawing.
    private static let meaning: [String: (icon: String, words: String)] = [
        "artefact": ("exclamationmark.triangle", "The dip comes from the spacecraft, the detector or how the data was processed."),
        "known_object": ("books.vertical", "It is already on record: a known planet, binary, variable star or asteroid."),
        "other_star": ("star.leadinghalf.filled", "A nearby star lost the light, not the target."),
        "closer_look": ("magnifyingglass", "Nothing on record explains it, and the evidence holds up. It deserves follow-up."),
    ]

    /// Reasons that differ only by the prediction they come from, such as "Dims in sector 62 (P-001)" and "(P-002)",
    /// as one reason with the predictions listed after it.
    static func grouped(_ items: [String]) -> [(text: String, from: [String])] {
        var order: [String] = []
        var from: [String: [String]] = [:]
        for item in items {
            var text = item
            var pid: String?
            if let range = item.range(of: #" \((P-\d+)\)$"#, options: .regularExpression) {
                pid = String(item[range].dropFirst(2).dropLast())
                text = String(item[..<range.lowerBound])
            }
            if from[text] == nil { order.append(text); from[text] = [] }
            if let pid { from[text]?.append(pid) }
        }
        return order.map { ($0, from[$0] ?? []) }
    }

    private func reasonList(_ title: String, _ items: [(text: String, from: [String])], icon: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Text(title).font(.system(size: 13 * Theme.scale, weight: .semibold))
                Text("\(items.count)").font(.system(size: 12 * Theme.scale, weight: .semibold).monospacedDigit()).foregroundStyle(color)
            }
            if items.isEmpty {
                Text("None yet").font(.system(size: 12.5 * Theme.scale)).foregroundStyle(Theme.faint)
            }
            ForEach(items, id: \.text) { item in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Image(systemName: icon).font(.system(size: 11 * Theme.scale)).foregroundStyle(color)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(item.text).font(.system(size: 12.5 * Theme.scale)).fixedSize(horizontal: false, vertical: true)
                        if !item.from.isEmpty {
                            HStack(spacing: 4) {
                                ForEach(item.from, id: \.self) { pid in
                                    Text(pid).font(.system(size: 10.5 * Theme.scale, weight: .medium).monospacedDigit()).foregroundStyle(Theme.dim)
                                        .padding(.horizontal, 6).frame(height: 18).background(Capsule().fill(Theme.ink.opacity(0.07)))
                                }
                            }
                        }
                    }
                }
            }
        }
        .padding(12).frame(maxWidth: .infinity, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(color.opacity(0.06)))
    }

    /// Draws the share card for a revealed prediction and opens it: the window that dimmed most clearly, the pixels
    /// behind it when the case has them, and the reasons. Saved as reports/share-card-<prediction>.png.
    private func shareCard(_ p: JSON, _ sky: SkyCase) async {
        guard let root = store.current?.path, let pid = p["id"] as? String else { return }
        sharing = true
        defer { sharing = false }
        let order = ["both_dim", "dims", "disagree", "within_noise", "no_dip", "too_little_data"]
        let windows = ((sky.reveals[pid]?["windows"] as? [JSON]) ?? []).sorted {
            (order.firstIndex(of: $0["state"] as? String ?? "") ?? 9) < (order.firstIndex(of: $1["state"] as? String ?? "") ?? 9)
        }
        guard let best = windows.first, let center = best["center"] as? Double else { return }
        let sector = best["sector"] as? String ?? ""
        var pixels: JSON = [:]
        let pixelFile = "TESS-S" + String(format: "%04d", Int(sector) ?? 0) + "-SPOC-PIXELS"
        if let text = try? await app.engine.callTool("pixel_grid", ["project": root, "observation_id": pixelFile, "center_btjd": center,
                                                                    "duration_hours": (p["basis"] as? JSON)?["duration_hours"] as? Double ?? 0]) {
            pixels = (try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? JSON ?? [:]
        }
        let card = ShareCard(target: sky.target, prediction: p, window: (center, sector, best["words"] as? String ?? ""),
                             drawn: sky.drawn[pid] ?? [], pixels: pixels, reasons: sky.reasons)
        let renderer = ImageRenderer(content: card)
        renderer.scale = 2
        guard let image = renderer.nsImage, let tiff = image.tiffRepresentation,
              let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) else { problem = "The share card could not be drawn."; return }
        let folder = URL(fileURLWithPath: root).appendingPathComponent("reports")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appendingPathComponent("share-card-" + pid + ".png")
        do {
            try png.write(to: file)
            NSWorkspace.shared.open(file)
        } catch {
            problem = error.localizedDescription
        }
    }

    private func checkNow() async {
        guard let root = store.current?.path else { return }
        busy = true; problem = ""
        defer { busy = false }
        do {
            _ = try await app.engine.callTool("check_target", ["project": root])
        } catch { problem = "The checks did not finish: \(error.localizedDescription)" }
        changed()
    }

    /// Ask the second-opinion models in Settings, in order, until one that did not make the prediction answers.
    private func opinionNow() async {
        guard let root = store.current?.path else { return }
        busy = true; problem = ""
        defer { busy = false }
        problem = await app.askSkyOpinion(root) ?? ""
        changed()
    }

    // MARK: actions, through the tools

    private func revealNow(_ pid: String) async {
        guard let root = store.current?.path else { return }
        busy = true; problem = ""
        defer { busy = false }
        do {
            _ = try await app.engine.callTool("reveal_prediction", ["project": root, "prediction_id": pid, "by": app.userName])
        } catch { problem = "The reveal did not finish: \(error.localizedDescription)" }
        changed()
    }

    private func decideNow() async {
        guard let root = store.current?.path else { return }
        busy = true; problem = ""
        defer { busy = false }
        do {
            _ = try await app.engine.callTool("decide_target", ["project": root, "decision": decision, "reason": reason, "by": app.userName])
            decision = ""; reason = ""
        } catch { problem = "The decision was not saved: \(error.localizedDescription)" }
        changed()
    }
}

/// The light curve around one predicted window: each reduction's points against hours from the predicted centre, with
/// the window shaded. Used on the Sky page and in the Toolbox's walkthrough.
struct WindowChart: View {
    let drawn: [JSON]
    let center: Double, duration: Double

    private struct Point: Identifiable {
        let id: Int
        let hours: Double, ppt: Double, reduction: String
    }

    var body: some View {
        let here = drawn.filter { abs(($0["center"] as? Double ?? 0) - center) < 1e-6 }
        var points: [Point] = []
        for series in here {
            let reduction = series["reduction"] as? String ?? "?"
            for p in (series["points"] as? [[Double]]) ?? [] where p.count == 2 {
                points.append(Point(id: points.count, hours: p[0], ppt: p[1], reduction: reduction))
            }
        }
        let sector = here.first?["sector"] as? String ?? "?"
        return VStack(alignment: .leading, spacing: 8) {
            if points.isEmpty {
                Text("No observations in this window to draw.").font(.system(size: 13 * Theme.scale)).foregroundStyle(Theme.dim)
                    .frame(maxWidth: .infinity, minHeight: 120)
            } else {
                Chart {
                    RectangleMark(xStart: .value("Start", -duration / 2), xEnd: .value("End", duration / 2))
                        .foregroundStyle(Theme.amber.opacity(0.14))
                    RuleMark(y: .value("No change", 0)).foregroundStyle(Theme.line)
                    ForEach(points) { p in
                        PointMark(x: .value("Hours from the predicted centre", p.hours), y: .value("Brightness change (ppt)", p.ppt))
                            .symbolSize(10)
                            .foregroundStyle(by: .value("Reduction", p.reduction))
                    }
                }
                .chartForegroundStyleScale(["SPOC": Theme.accent, "QLP": Theme.primary])
                .chartXScale(domain: -15...15)
                .chartXAxisLabel("Hours from the predicted centre")
                .chartYAxisLabel("Brightness change (ppt)")
                .frame(height: 260)
                .accessibilityLabel("Light curve of sector \(sector) around the predicted window, \(points.count) points")
            }
            Text(String(format: "TESS sector %@, each reduction against its own median. Times in BTJD (TDB). Shaded: the predicted %.2f-hour window.", sector, duration))
                .font(.system(size: 12.5 * Theme.scale)).foregroundStyle(Theme.faint).fixedSize(horizontal: false, vertical: true)
        }
        .padding(14).panel()
    }
}
