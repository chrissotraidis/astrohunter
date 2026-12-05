import SwiftUI
import Charts

/// Practice: real TESS windows, some with a dip added, answered before being told. After each answer the engine says
/// what was added and what the code measured; the person's score is kept over time.
struct PracticeSheet: View {
    @EnvironmentObject var app: AppState
    @Environment(\.dismiss) private var dismiss
    @State private var set = ""
    @State private var cases: [JSON] = []
    @State private var results: [String: JSON] = [:]
    /// Windows answered and waiting for the engine's score. Keys pressed quickly answer the next window, never one twice.
    @State private var sent: [(id: String, dip: Bool)] = []
    @State private var sending = false
    @State private var past: JSON = [:]
    @State private var loading = false
    @State private var problem = ""

    private var current: String? {
        cases.map { $0["id"] as? String ?? "" }.first { id in results[id] == nil && !sent.contains { $0.id == id } }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Practice").font(.system(size: 20 * Theme.scale, weight: .bold))
                    Text("Five windows of a real TESS light curve. Some have a dip added. Say what you see, then see what was there. D for dip, N for no dip.")
                        .font(.system(size: 12.5 * Theme.scale)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                Button("Done") { dismiss() }.buttonStyle(SecondaryButton()).keyboardShortcut(.cancelAction)
            }
            if cases.isEmpty {
                Button { Task { await start() } } label: { Label(loading ? "Making five windows…" : "Start a practice set", systemImage: "graduationcap") }
                    .buttonStyle(PrimaryButton()).disabled(loading || app.userName.isEmpty)
            } else {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 300), spacing: 12)], spacing: 12) {
                        ForEach(cases.map { ($0["id"] as? String ?? "", $0) }, id: \.0) { id, c in card(id, c) }
                    }
                }
                if current == nil {
                    HStack {
                        Text("\(results.values.filter { $0["right"] as? Bool == true }.count) of \(results.count) right this time.")
                            .font(.system(size: 14 * Theme.scale, weight: .semibold))
                        Spacer()
                        Button("Another set") { cases = []; results = [:]; Task { await start() } }.buttonStyle(PrimaryButton())
                    }
                }
            }
            if !problem.isEmpty {
                Label(problem, systemImage: "exclamationmark.triangle").font(.system(size: 12.5 * Theme.scale)).foregroundStyle(Theme.amber)
            }
            overTime
        }
        .padding(24)
        .frame(width: min(1000, max(620, app.windowSize.width - 40)), height: min(820, max(520, app.windowSize.height - 60)), alignment: .top)
        .task { await readHistory() }
    }

    private func card(_ id: String, _ c: JSON) -> some View {
        let result = results[id]
        let points = ((c["points"] as? [[Double]]) ?? []).filter { $0.count == 2 }.enumerated().map { (id: $0.offset, hours: $0.element[0], ppt: $0.element[1]) }
        let hours = c["duration_hours"] as? Double ?? 3
        return VStack(alignment: .leading, spacing: 8) {
            Text("Window \(id.dropFirst())").font(.system(size: 14 * Theme.scale, weight: .semibold))
            Chart {
                RectangleMark(xStart: .value("Start", -hours / 2), xEnd: .value("End", hours / 2)).foregroundStyle(Theme.amber.opacity(0.12))
                ForEach(points, id: \.id) { p in
                    PointMark(x: .value("Hours", p.hours), y: .value("Brightness change (ppt)", p.ppt)).symbolSize(8).foregroundStyle(Theme.accent)
                }
            }
            .chartXScale(domain: -12...12)
            .frame(height: 140)
            .clipped()
            .accessibilityLabel("Practice window \(id.dropFirst()): brightness for 12 hours either side, the shaded band is where a dip would be")
            if let result {
                let right = result["right"] as? Bool == true
                let ppm = result["injected_ppm"] as? Int ?? 0
                Label(right ? "Right" : "Not this time", systemImage: right ? "checkmark.circle.fill" : "xmark.circle")
                    .font(.system(size: 13 * Theme.scale, weight: .semibold)).foregroundStyle(right ? Theme.green : Theme.amber)
                Text((ppm > 0 ? "A \(ppm.formatted()) ppm dip was added. " : "Nothing was added. ")
                     + String(format: "The code measured %.2f ppt against noise of %.2f ppt: %@.", result["measured_ppt"] as? Double ?? 0,
                              result["noise_ppt"] as? Double ?? 0, (result["code_says"] as? String ?? "").lowercased()))
                    .font(.system(size: 12.5 * Theme.scale)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
            } else if sent.contains(where: { $0.id == id }) {
                Label("Scoring…", systemImage: "hourglass").font(.system(size: 13 * Theme.scale)).foregroundStyle(Theme.faint)
            } else if id == current {
                // D and N answer the outlined window, the first one not yet answered.
                HStack(spacing: 10) {
                    Button("Dip") { answer(id, true) }.buttonStyle(PrimaryButton()).keyboardShortcut("d", modifiers: [])
                    Button("No dip") { answer(id, false) }.buttonStyle(SecondaryButton()).keyboardShortcut("n", modifiers: [])
                }
            } else {
                HStack(spacing: 10) {
                    Button("Dip") { answer(id, true) }.buttonStyle(PrimaryButton())
                    Button("No dip") { answer(id, false) }.buttonStyle(SecondaryButton())
                }
            }
        }
        .padding(12).panel()
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(id == current ? Theme.primary.opacity(0.6) : .clear, lineWidth: 1.5))
    }

    /// Every practice set answered so far, as a bar each, and how often each depth was caught.
    @ViewBuilder private var overTime: some View {
        let sets = past["sets"] as? [JSON] ?? []
        if !sets.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text("Your practice so far · \(past["right"] as? Int ?? 0) of \(past["answered"] as? Int ?? 0) right")
                    .font(.system(size: 14 * Theme.scale, weight: .semibold))
                HStack(alignment: .top, spacing: 24) {
                    Chart(Array(sets.enumerated()), id: \.offset) { i, s in
                        BarMark(x: .value("Set", "\(i + 1)"), y: .value("Share right", Double(s["right"] as? Int ?? 0) / Double(max(s["answered"] as? Int ?? 1, 1))))
                            .foregroundStyle(Theme.primary)
                    }
                    .chartYScale(domain: 0...1)
                    .chartXAxisLabel("Set").chartYAxisLabel("Share right")
                    .frame(height: 110)
                    .accessibilityLabel("Share right in each practice set")
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(Array((past["by_depth"] as? [JSON] ?? []).enumerated()), id: \.offset) { _, d in
                            let ppm = d["ppm"] as? Int ?? 0
                            Text("\(ppm == 0 ? "No dip" : "\(ppm.formatted()) ppm"): \(d["right"] as? Int ?? 0) of \(d["answered"] as? Int ?? 0)")
                                .font(.system(size: 12.5 * Theme.scale, design: .monospaced)).foregroundStyle(Theme.dim)
                        }
                    }
                    .frame(width: 200, alignment: .leading)
                }
            }
            .padding(12).panel()
        }
    }

    private func start() async {
        loading = true
        defer { loading = false }
        problem = ""
        do {
            let text = try await app.engine.callTool("new_practice", ["count": 5])
            let got = (try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? JSON ?? [:]
            set = got["set"] as? String ?? ""
            cases = got["cases"] as? [JSON] ?? []
        } catch {
            problem = error.localizedDescription
        }
    }

    /// Takes the answer at once and sends answers to the engine one at a time, in the order given.
    private func answer(_ id: String, _ dip: Bool) {
        guard results[id] == nil, !sent.contains(where: { $0.id == id }) else { return }
        sent.append((id, dip))
        guard !sending else { return }
        sending = true
        Task {
            while let next = sent.first {
                do {
                    let text = try await app.engine.callTool("answer_practice", ["set_id": set, "case_id": next.id, "saw_dip": next.dip, "by": app.userName])
                    results[next.id] = (try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? JSON ?? [:]
                } catch {
                    problem = error.localizedDescription
                }
                sent.removeFirst()
            }
            sending = false
            await readHistory()
        }
    }

    private func readHistory() async {
        guard let text = try? await app.engine.callTool("practice_history", [:]) else { return }
        past = (try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? JSON ?? [:]
    }
}

/// A star's case as one picture to share: the window that dimmed most clearly, the pixels behind it, and the reasons
/// for and against. Drawn from the case record and saved as a PNG in the project's reports folder.
struct ShareCard: View {
    let target: JSON
    let prediction: JSON
    let window: (center: Double, sector: String, words: String)
    let drawn: [JSON]
    let pixels: JSON
    let reasons: JSON

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(target["name"] as? String ?? "").font(.system(size: 30, weight: .bold))
                    Text(prediction["basis"].flatMap { ($0 as? JSON)?["period_days"] as? Double }.map { String(format: "Prediction %@: an orbit of %.4f days, saved before the later data was opened.", prediction["id"] as? String ?? "", $0) } ?? "")
                        .font(.system(size: 15)).foregroundStyle(Theme.dim)
                }
                Spacer()
                Text("AstroHunter").font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.primary)
            }
            HStack(alignment: .top, spacing: 16) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Sector \(window.sector) · \(window.words)").font(.system(size: 16, weight: .semibold))
                    WindowChart(drawn: drawn, center: window.center, duration: (prediction["basis"] as? JSON)?["duration_hours"] as? Double ?? 0)
                }
                .frame(width: 640)
                if !pixels.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(String(format: "Most light lost %.1f pixel from the target", pixels["offset_pixels"] as? Double ?? 0)).font(.system(size: 16, weight: .semibold))
                        PixelPicture(grid: pixels).frame(width: 300, height: 300)
                    }
                }
            }
            HStack(alignment: .top, spacing: 24) {
                list("For", reasons["for"] as? [String] ?? [], Theme.green)
                list("Against", reasons["against"] as? [String] ?? [], Theme.amber)
            }
            Text("Measured by code from public TESS data, with every file's SHA-256 in the case record. A person decides what it is.")
                .font(.system(size: 13)).foregroundStyle(Theme.faint)
        }
        .padding(32)
        .frame(width: 1040)
        .background(Theme.bg)
        // Drawn off screen, the card would take the light appearance and black text; it keeps the app's own.
        .foregroundStyle(Theme.text)
        .environment(\.colorScheme, .dark)
    }

    private func list(_ title: String, _ items: [String], _ colour: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.system(size: 15, weight: .semibold)).foregroundStyle(colour)
            ForEach(Array(items.prefix(6).enumerated()), id: \.offset) { _, item in
                Text("· " + item).font(.system(size: 13)).foregroundStyle(Theme.text).fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
