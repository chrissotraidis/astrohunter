import SwiftUI
import Charts
import UniformTypeIdentifiers

/// The Sky page's whole light curve: every opened observation of the star, binned, zoomed and panned, or folded on a
/// period, with the predicted windows shaded and the person's own marks drawn. The engine reads the files and bins
/// them; this view only draws what it is given, and a mark is saved as the person's note beside the measurements.
struct SkyLightCurve: View {
    @EnvironmentObject var app: AppState
    let root: String
    let prediction: JSON
    /// The window centre chosen above the chart, in BTJD: the chart turns to its sector.
    var focus: Double?

    private struct Series {
        let id: String
        let sector: String, reduction: String
        let time: [Double], ppt: [Double]
    }

    private struct Point: Identifiable {
        let id: Int
        let x: Double, ppt: Double, sector: String
    }

    @State private var series: [Series] = []
    @State private var marks: [JSON] = []
    @State private var binMinutes = 30.0
    @State private var sector = ""
    @State private var folded = false
    @State private var period = 0.0
    /// How much of the full range is shown, from all of it (1) down to a sliver, and where its middle sits (0 to 1).
    /// A fold opens on the day around phase zero.
    @State private var span = 1.0
    @State private var middle = 0.5
    @State private var pinchStart: Double?
    @State private var picked: Double?
    @State private var note = ""
    @State private var enlarged = false
    @State private var loading = false
    @State private var problem = ""

    private static let bins: [(minutes: Double, words: String)] = [(0, "None"), (10, "10 min"), (30, "30 min"), (60, "1 h")]

    private var basis: JSON { prediction["basis"] as? JSON ?? [:] }
    private var savedPeriod: Double { basis["period_days"] as? Double ?? 0 }
    /// Phase zero sits on the latest dip the prediction was built from.
    private var epoch: Double { (basis["dips_btjd"] as? [Double])?.last ?? 0 }
    private var halfWidthDays: Double { (prediction["windows"] as? [JSON])?.first?["half_width_days"] as? Double ?? 0 }
    private var windowCentres: [Double] { Array(Set((prediction["windows"] as? [JSON] ?? []).compactMap { $0["center"] as? Double })).sorted() }
    private var sectors: [String] { Array(Set(series.map(\.sector))).sorted { (Int($0) ?? 0) < (Int($1) ?? 0) } }

    var body: some View {
        PageSection(title: "Light curve", caption: caption) {
            VStack(alignment: .leading, spacing: 12) {
                controls
                if series.isEmpty {
                    Text(loading ? "Reading the opened observations…" : "No opened light curve to draw yet.")
                        .font(.system(size: 13 * Theme.scale)).foregroundStyle(Theme.dim).frame(maxWidth: .infinity, minHeight: 160)
                } else {
                    Flow(spacing: 8) {
                        Button("Enlarge light curve") { enlarged = true }.buttonStyle(SecondaryButton())
                        Button("Export light curve CSV") { exportCurve() }.buttonStyle(SecondaryButton()).disabled(loading)
                    }
                    chart.frame(height: 300)
                    rangeBar
                }
                markForm
                ImportMarks(root: root, reload: readMarks)
                marksList
                if !problem.isEmpty {
                    Label(problem, systemImage: "exclamationmark.triangle").font(.system(size: 12.5 * Theme.scale)).foregroundStyle(Theme.amber)
                }
            }
            .padding(14).panel()
        }
        .task(id: binMinutes) { await load() }
        .sheet(isPresented: $enlarged) {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text("Light curve").font(.headline)
                    Spacer()
                    Button("Done") { enlarged = false }.keyboardShortcut(.cancelAction)
                }
                chart
                rangeBar
                markForm
            }
            .padding(24).frame(width: 960, height: 620).background(Theme.bg)
        }
        .onAppear(perform: readMarks)
        .onChange(of: focus) { follow() }
    }

    private var caption: String {
        folded
            ? String(format: "Folded on %.4f days with phase zero at BTJD %.4f. Every opened sector is drawn, each in its own colour.", period, epoch)
            : "One sector at a time, in BTJD (TDB), each reduction against its own median. Shaded: the predicted windows."
    }

    // MARK: controls

    private var controls: some View {
        VStack(alignment: .leading, spacing: 10) {
            // The controls wrap to a second line in a narrow pane.
            Flow(spacing: 12) {
                Picker("Binning", selection: $binMinutes) {
                    ForEach(Self.bins, id: \.minutes) { Text($0.words).tag($0.minutes) }
                }
                .pickerStyle(.segmented).fixedSize()
                Toggle("Fold on a period", isOn: $folded.animation(.easeInOut(duration: 0.25)))
                    .toggleStyle(.switch)
                    .onChange(of: folded) { span = folded ? min(1, 1 / max(period, 1)) : 1; middle = 0.5; picked = nil }
                if !folded && sectors.count > 1 {
                    Picker("Sector", selection: $sector) {
                        ForEach(sectors, id: \.self) { Text("Sector \(Int($0) ?? 0)").tag($0) }
                    }
                    .fixedSize()
                    .onChange(of: sector) { span = 1; middle = 0.5; picked = nil }
                }
            }
            .font(.system(size: 12.5 * Theme.scale))
            .controlSize(Theme.scale >= 1.2 ? .large : .regular)
            if folded {
                HStack(spacing: 10) {
                    Text("Period").font(.system(size: 12.5 * Theme.scale)).foregroundStyle(Theme.dim)
                    Slider(value: $period, in: max(0.2, savedPeriod * 0.9)...max(0.3, savedPeriod * 1.1))
                        .accessibilityLabel("Fold period in days")
                        .accessibilityValue(String(format: "%.4f days", period))
                    Text(String(format: "%.4f d", period)).font(.system(size: 12.5 * Theme.scale, design: .monospaced)).frame(width: 90, alignment: .trailing)
                    Button("Saved orbit") { period = savedPeriod }.buttonStyle(SecondaryButton()).disabled(period == savedPeriod)
                }
            }
        }
    }

    private var rangeBar: some View {
        HStack(spacing: 10) {
            Text("Zoom").font(.system(size: 12.5 * Theme.scale)).foregroundStyle(Theme.dim)
            Slider(value: Binding(get: { -log10(span) }, set: { span = pow(10, -$0) }), in: 0...2.5)
                .accessibilityLabel("Zoom").frame(maxWidth: 200)
            Text("Pan").font(.system(size: 12.5 * Theme.scale)).foregroundStyle(Theme.dim)
            Slider(value: $middle, in: 0...1).accessibilityLabel("Pan along the light curve").disabled(span >= 1)
            Button("Show all") { span = 1; middle = 0.5 }.buttonStyle(SecondaryButton()).disabled(span >= 1)
        }
    }

    // MARK: the chart

    /// The full x range: one sector's times unfolded, or a whole period in hours from phase zero when folded.
    private var fullRange: ClosedRange<Double> {
        if folded { return (-period * 12)...(period * 12) }
        let times = series.filter { $0.sector == sector }.flatMap(\.time)
        guard let low = times.min(), let high = times.max(), high > low else { return 0...1 }
        return low...high
    }

    private var visible: ClosedRange<Double> {
        let full = fullRange
        let width = (full.upperBound - full.lowerBound) * span
        let centre = full.lowerBound + width / 2 + (full.upperBound - full.lowerBound - width) * middle
        return (centre - width / 2)...(centre + width / 2)
    }

    /// Hours from the nearest phase zero.
    private func phaseHours(_ t: Double) -> Double {
        guard period > 0 else { return 0 }
        let cycles = (t - epoch) / period
        return (cycles - cycles.rounded()) * period * 24
    }

    private func drawn(_ range: ClosedRange<Double>) -> [Point] {
        var points: [Point] = []
        for s in series where folded || s.sector == sector {
            for (t, c) in zip(s.time, s.ppt) {
                let x = folded ? phaseHours(t) : t
                if range.contains(x) { points.append(Point(id: points.count, x: x, ppt: c, sector: "Sector \(Int(s.sector) ?? 0) \(s.reduction)")) }
            }
        }
        // Drawing only: thin to a few thousand dots on screen. The engine's measurements use every cadence.
        let step = max(1, points.count / 6000)
        return stride(from: 0, to: points.count, by: step).map { points[$0] }
    }

    private var shaded: [ClosedRange<Double>] {
        if folded { return [(-halfWidthDays * 24)...(halfWidthDays * 24)] }
        return windowCentres.map { ($0 - halfWidthDays)...($0 + halfWidthDays) }
    }

    private var chart: some View {
        let range = visible
        let points = drawn(range)
        let inView = shaded.filter { $0.overlaps(range) }
        let marksHere: [(x: Double, by: String)] = marks.compactMap { m in
            guard let t = m["time_btjd"] as? Double else { return nil }
            let x = folded ? phaseHours(t) : t
            return range.contains(x) ? (x, m["by"] as? String ?? "") : nil
        }
        return Chart {
            ForEach(Array(inView.enumerated()), id: \.offset) { _, w in
                RectangleMark(xStart: .value("Window start", max(w.lowerBound, range.lowerBound)),
                              xEnd: .value("Window end", min(w.upperBound, range.upperBound)))
                    .foregroundStyle(Theme.amber.opacity(0.18))
            }
            RuleMark(y: .value("No change", 0)).foregroundStyle(Theme.line)
            ForEach(points) { p in
                PointMark(x: .value(folded ? "Hours from phase zero" : "BTJD", p.x), y: .value("Brightness change (ppt)", p.ppt))
                    .symbolSize(binMinutes == 0 ? 4 : 9)
                    .foregroundStyle(by: .value("Observation", p.sector))
            }
            ForEach(Array(marksHere.enumerated()), id: \.offset) { _, m in
                RuleMark(x: .value("Mark", m.x)).foregroundStyle(Theme.primary).lineStyle(StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                    .annotation(position: .top, alignment: .leading) {
                        Text(m.by).font(.system(size: 10.5 * Theme.scale)).foregroundStyle(Theme.primary)
                    }
            }
            if let picked {
                RuleMark(x: .value("Picked", picked)).foregroundStyle(Theme.accent).lineStyle(StrokeStyle(lineWidth: 2))
            }
        }
        .chartXScale(domain: range)
        .chartXAxisLabel(folded ? "Hours from phase zero" : "BTJD (TDB)")
        .chartYAxisLabel("Brightness change (ppt)")
        .chartOverlay { proxy in
            GeometryReader { geo in
                Rectangle().fill(.clear).contentShape(Rectangle())
                    .onTapGesture { location in
                        guard let frame = proxy.plotFrame else { return }
                        picked = proxy.value(atX: location.x - geo[frame].origin.x, as: Double.self)
                    }
                    .gesture(MagnifyGesture()
                        .onChanged { g in
                            let start = pinchStart ?? span
                            pinchStart = start
                            span = min(1, max(0.003, start / g.magnification))
                        }
                        .onEnded { _ in pinchStart = nil })
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(folded ? "Light curve folded on \(String(format: "%.4f", period)) days" : "Light curve of sector \(Int(sector) ?? 0)")
        .accessibilityValue("\(counted(points.count, "point")) drawn, \(counted(inView.count, "predicted window")) in view, \(counted(marksHere.count, "mark"))")
    }

    // MARK: marks

    private var markForm: some View {
        HStack(spacing: 10) {
            if let picked {
                Text(folded ? String(format: "%+.2f h from phase zero", picked) : String(format: "BTJD %.4f", picked))
                    .font(.system(size: 12.5 * Theme.scale, design: .monospaced))
                TextField("What you see here", text: $note).textFieldStyle(.roundedBorder).frame(maxWidth: 320)
                Button("Save mark") { Task { await saveMark(picked) } }.buttonStyle(PrimaryButton()).disabled(app.userName.isEmpty)
                Button("Cancel") { self.picked = nil }.buttonStyle(SecondaryButton())
            } else {
                Text("Click the chart where you see a dip to mark it with your own note.")
                    .font(.system(size: 12.5 * Theme.scale)).foregroundStyle(Theme.faint)
            }
        }
    }

    @ViewBuilder private var marksList: some View {
        if !marks.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Text("Marks · \(marks.count)").font(.system(size: 13 * Theme.scale, weight: .semibold))
                ForEach(Array(marks.enumerated()), id: \.offset) { _, m in
                    Text(Self.markWords(m)).font(.system(size: 12.5 * Theme.scale)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
                    AskAboutMark(mark: m)
                }
            }
        }
    }

    static func markWords(_ m: JSON) -> String {
        let at = String(format: "BTJD %.4f", m["time_btjd"] as? Double ?? 0)
        let phase = (m["phase"] as? Double).map { String(format: ", phase %+.4f", $0) } ?? ""
        let note = (m["note"] as? String).flatMap { $0.isEmpty ? nil : " — \($0)" } ?? ""
        return "\(at)\(phase), by \(m["by"] as? String ?? "?")\(note)"
    }

    private func readMarks() {
        let all = FileManager.default.contents(atPath: root + "/case/marks.json").flatMap { try? JSONSerialization.jsonObject(with: $0) as? [JSON] } ?? []
        marks = all.filter { $0["kind"] == nil }
    }

    private func saveMark(_ x: Double) async {
        problem = ""
        // A folded mark is kept at its time in the cycle that holds phase zero, with its phase beside it.
        let time = folded ? epoch + x / 24 : x
        let phase = folded && period > 0 ? x / 24 / period : -1
        let observation = folded ? "" : series.first { $0.sector == sector }?.id ?? ""
        do {
            _ = try await app.engine.callTool("mark_light_curve", ["project": root, "time_btjd": time, "note": note, "by": app.userName,
                                                                   "observation_id": observation, "phase": phase])
            picked = nil
            note = ""
            readMarks()
        } catch {
            problem = error.localizedDescription
        }
    }

    /// Turns the unfolded chart to the sector holding the chosen window, if it was observed.
    private func follow() {
        guard let focus, !folded, let s = series.first(where: { ($0.time.first ?? 0) <= focus && focus <= ($0.time.last ?? 0) }) else { return }
        sector = s.sector
    }

    private func exportCurve() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.commaSeparatedText]
        panel.nameFieldStringValue = "light-curve.csv"
        panel.message = "All opened observations at the selected bin size, in time order."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let samples = series.flatMap { s in
            zip(s.time, s.ppt).map { time, value in
                (time, "\(time),\(value),\(Int(s.sector).map(String.init) ?? ""),\(s.reduction.filter { $0.isLetter || $0.isNumber }),\(binMinutes)")
            }
        }.sorted { $0.0 < $1.0 }
        let csv = "time_btjd,brightness_change_ppt,sector,reduction,bin_minutes\n" + samples.map { $0.1 }.joined(separator: "\n") + "\n"
        do { try csv.write(to: url, atomically: true, encoding: .utf8) }
        catch { problem = error.localizedDescription }
    }

    // MARK: loading

    /// Asks the engine for every opened light curve; a held-back file is refused by the engine and simply left out.
    private func load() async {
        if period == 0 { period = savedPeriod }
        let listed = (FileManager.default.contents(atPath: root + "/case/observations.json")
            .flatMap { try? JSONSerialization.jsonObject(with: $0) as? [JSON] }) ?? []
        loading = true
        var found: [Series] = []
        for o in listed where !(o["id"] as? String ?? "").hasSuffix("PIXELS") {
            let id = o["id"] as? String ?? ""
            guard let text = try? await app.engine.callTool("light_curve", ["project": root, "observation_id": id, "bin_minutes": binMinutes]),
                  let s = (try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? JSON else { continue }
            found.append(Series(id: id, sector: "\(s["sector"] ?? "")", reduction: s["reduction"] as? String ?? "",
                                time: s["time"] as? [Double] ?? [], ppt: s["ppt"] as? [Double] ?? []))
        }
        series = found
        if sector.isEmpty || !sectors.contains(sector) {
            // Open on the sector with the most data, until a window above is chosen.
            sector = Dictionary(grouping: found, by: \.sector).max { $0.value.count < $1.value.count }?.key ?? ""
            follow()
        }
        loading = false
    }
}
