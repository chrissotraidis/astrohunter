import SwiftUI

/// Parsed model for the Orbit Timeline view, testable without network.
struct OrbitTimelineData: Equatable {
    struct SectorBand: Identifiable, Equatable {
        let sector: Int
        let startBTJD: Double
        let stopBTJD: Double
        let role: String   // "existing" or "later"
        var id: Int { sector }
    }

    struct Dot: Identifiable, Equatable {
        let timeBTJD: Double
        let sector: Int?
        let state: String   // "known_dip", "ruled_out", "testable_now", "not_testable_yet"
        let openable: Bool
        var id: String { "\(sector ?? -1)-\(Int((timeBTJD * 100).rounded()))" }
    }

    struct Row: Identifiable, Equatable {
        let cycles: Int
        let periodDays: Double
        let state: String   // "testable_now", "not_testable_yet", "ruled_out"
        let reason: String
        let dots: [Dot]
        var id: Int { cycles }
    }

    let minBTJD: Double
    let maxBTJD: Double
    let sectors: [SectorBand]
    let rows: [Row]
    let testableNowCount: Int
    let notTestableYetCount: Int
    let ruledOutCount: Int

    static func parse(_ json: JSON) -> OrbitTimelineData? {
        guard let range = json["time_range_btjd"] as? [Double], range.count == 2, range[1] > range[0] else { return nil }
        let sectors: [SectorBand] = (json["sectors"] as? [JSON] ?? []).compactMap { s in
            guard let sec = s["sector"] as? Int,
                  let a = s["start_btjd"] as? Double,
                  let b = s["stop_btjd"] as? Double else { return nil }
            return SectorBand(sector: sec, startBTJD: a, stopBTJD: b, role: s["role"] as? String ?? "later")
        }
        let rows: [Row] = (json["rows"] as? [JSON] ?? []).compactMap { r in
            guard let cycles = r["cycles"] as? Int,
                  let period = r["period_days"] as? Double else { return nil }
            let dots: [Dot] = (r["dots"] as? [JSON] ?? []).compactMap { d in
                guard let t = d["time_btjd"] as? Double else { return nil }
                return Dot(
                    timeBTJD: t,
                    sector: d["sector"] as? Int,
                    state: d["state"] as? String ?? "not_testable_yet",
                    openable: d["openable"] as? Bool ?? false
                )
            }
            return Row(
                cycles: cycles,
                periodDays: period,
                state: r["state"] as? String ?? "not_testable_yet",
                reason: r["reason"] as? String ?? "",
                dots: dots
            )
        }
        let counts = json["counts"] as? JSON ?? [:]
        return OrbitTimelineData(
            minBTJD: range[0],
            maxBTJD: range[1],
            sectors: sectors,
            rows: rows,
            testableNowCount: counts["testable_now"] as? Int ?? rows.filter { $0.state == "testable_now" }.count,
            notTestableYetCount: counts["not_testable_yet"] as? Int ?? rows.filter { $0.state == "not_testable_yet" }.count,
            ruledOutCount: counts["ruled_out"] as? Int ?? rows.filter { $0.state == "ruled_out" }.count
        )
    }
}

/// Interactive Orbit Timeline: one row per orbit, dots for predicted dips, shaded bands for when
/// TESS was or will be watching, and colours for ruled out / testable now / not testable yet.
/// Clicking an openable dot focuses that window's light curve.
struct OrbitTimelineView: View {
    @EnvironmentObject var app: AppState
    let projectPath: String
    let tic: String
    var onSelectWindow: (Double) -> Void

    @State private var data: OrbitTimelineData?
    @State private var loading = false
    @State private var showRuledOut: Bool
    @State private var note = ""

    init(projectPath: String, tic: String, initialData: OrbitTimelineData? = nil, showRuledOut: Bool = false, onSelectWindow: @escaping (Double) -> Void) {
        self.projectPath = projectPath
        self.tic = tic
        self.onSelectWindow = onSelectWindow
        _data = State(initialValue: initialData)
        _showRuledOut = State(initialValue: showRuledOut)
    }

    private var visibleRows: [OrbitTimelineData.Row] {
        guard let data else { return [] }
        if showRuledOut { return data.rows }
        let surviving = data.rows.filter { $0.state != "ruled_out" }
        return surviving.isEmpty ? Array(data.rows.prefix(6)) : surviving
    }

    var body: some View {
        PageSection(
            title: "Orbit timeline",
            caption: "One row per candidate orbit. Shaded bands show TESS sectors; click an opened dot to view its light curve."
        ) {
            VStack(alignment: .leading, spacing: 12) {
                if loading {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text("Computing orbit coverage timeline…").font(.system(size: 12.5 * Theme.scale)).foregroundStyle(Theme.dim)
                    }
                } else if let data {
                    headerBar(data)
                    legendBar
                    VStack(spacing: 6) {
                        ForEach(visibleRows) { row in
                            orbitRow(row, data: data)
                        }
                    }
                    axisFooter(data)
                    if !note.isEmpty {
                        Text(note).font(.system(size: 12 * Theme.scale)).foregroundStyle(Theme.amber)
                    }
                } else {
                    HStack(spacing: 10) {
                        Text(note.isEmpty ? "Load which orbits survive TESS coverage and when dips fall." : note)
                            .font(.system(size: 12.5 * Theme.scale)).foregroundStyle(Theme.dim)
                        Spacer()
                        Button("Show orbit timeline") { Task { await load() } }.buttonStyle(SecondaryButton())
                    }
                }
            }
            .padding(14).panel()
        }
        .task(id: projectPath + tic) {
            if !tic.isEmpty && data == nil { await load() }
        }
    }

    private func headerBar(_ data: OrbitTimelineData) -> some View {
        HStack(spacing: 10) {
            Text("\(data.testableNowCount) testable now · \(data.notTestableYetCount) not testable yet · \(data.ruledOutCount) ruled out")
                .font(.system(size: 12 * Theme.scale)).foregroundStyle(Theme.dim)
            Spacer()
            Toggle("Show ruled out", isOn: $showRuledOut)
                .toggleStyle(.checkbox)
                .font(.system(size: 12 * Theme.scale))
        }
    }

    private var legendBar: some View {
        HStack(spacing: 12) {
            legendItem(color: Theme.green, label: "Testable now")
            legendItem(color: Theme.amber, label: "Not testable yet")
            legendItem(color: Theme.clay, label: "Ruled out")
            legendItem(color: Theme.sky, label: "Published dip")
            HStack(spacing: 4) {
                RoundedRectangle(cornerRadius: 2).fill(Theme.sky.opacity(0.18)).frame(width: 12, height: 10)
                Text("TESS watching").font(.system(size: 11 * Theme.scale)).foregroundStyle(Theme.faint)
            }
        }
    }

    private func legendItem(color: Color, label: String) -> some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(label).font(.system(size: 11 * Theme.scale)).foregroundStyle(Theme.faint)
        }
    }

    private func color(for state: String) -> Color {
        switch state {
        case "testable_now": return Theme.green
        case "not_testable_yet": return Theme.amber
        case "ruled_out": return Theme.clay
        case "known_dip": return Theme.sky
        default: return Theme.faint
        }
    }

    private func orbitRow(_ row: OrbitTimelineData.Row, data: OrbitTimelineData) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Circle().fill(color(for: row.state)).frame(width: 6, height: 6)
                    Text(String(format: "%.2f d", row.periodDays))
                        .font(.system(size: 12 * Theme.scale, weight: .semibold, design: .monospaced))
                }
                Text("n=\(row.cycles)").font(.system(size: 10.5 * Theme.scale)).foregroundStyle(Theme.faint)
            }
            .frame(width: 96, alignment: .leading)
            .help(row.reason)

            GeometryReader { geo in
                let w = max(1, geo.size.width)
                let span = max(1, data.maxBTJD - data.minBTJD)
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(Theme.ink.opacity(0.04))
                    // TESS watching shaded bands
                    ForEach(data.sectors) { band in
                        let x0 = CGFloat((band.startBTJD - data.minBTJD) / span) * w
                        let x1 = CGFloat((band.stopBTJD - data.minBTJD) / span) * w
                        Rectangle()
                            .fill(band.role == "later" ? Theme.sky.opacity(0.22) : Theme.ink.opacity(0.10))
                            .frame(width: max(2, x1 - x0))
                            .offset(x: max(0, x0))
                    }
                    // Orbit timeline spine
                    Rectangle().fill(Theme.line).frame(height: 1)
                    // Predicted dip dots
                    ForEach(row.dots) { dot in
                        let cx = CGFloat((dot.timeBTJD - data.minBTJD) / span) * w
                        Button {
                            if dot.openable {
                                note = ""
                                onSelectWindow(dot.timeBTJD)
                            } else if let sec = dot.sector {
                                note = String(format: "Sector %d (BTJD %.3f) is not opened yet; reveal a prediction to inspect held-back data.", sec, dot.timeBTJD)
                            } else {
                                note = String(format: "BTJD %.3f falls outside observed TESS sectors.", dot.timeBTJD)
                            }
                        } label: {
                            Circle()
                                .fill(color(for: dot.state))
                                .overlay(Circle().strokeBorder(Theme.bg, lineWidth: 1))
                                .frame(width: dot.state == "known_dip" ? 10 : 8, height: dot.state == "known_dip" ? 10 : 8)
                        }
                        .buttonStyle(.plain)
                        .position(x: min(max(6, cx), w - 6), y: geo.size.height / 2)
                        .help(dotHelp(dot, row: row))
                        .accessibilityLabel(dotHelp(dot, row: row))
                    }
                }
            }
            .frame(height: 24)
        }
    }

    private func dotHelp(_ dot: OrbitTimelineData.Dot, row: OrbitTimelineData.Row) -> String {
        let secText = dot.sector.map { "Sector \($0)" } ?? "gap between sectors"
        let action = dot.openable ? "Click to open light curve." : "Not opened yet."
        return String(format: "Orbit %.2f d · BTJD %.3f (%@) · %@. %@", row.periodDays, dot.timeBTJD, secText, dot.state.replacingOccurrences(of: "_", with: " "), action)
    }

    private func axisFooter(_ data: OrbitTimelineData) -> some View {
        HStack {
            Spacer().frame(width: 106)
            Text(String(format: "BTJD %.0f", data.minBTJD))
            Spacer()
            Text(String(format: "BTJD %.0f", (data.minBTJD + data.maxBTJD) / 2))
            Spacer()
            Text(String(format: "BTJD %.0f", data.maxBTJD))
        }
        .font(.system(size: 10.5 * Theme.scale, design: .monospaced))
        .foregroundStyle(Theme.faint)
    }

    private func load() async {
        guard !loading else { return }
        loading = true
        note = ""
        defer { loading = false }
        var args: JSON = ["min_period_days": 10.0, "max_orbits": 24]
        if !projectPath.isEmpty { args["project"] = projectPath }
        if !tic.isEmpty { args["tic"] = tic }
        do {
            let text = try await app.engine.callTool("orbit_timeline", args)
            guard let got = (try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? JSON,
                  let parsed = OrbitTimelineData.parse(got) else {
                note = "No two-dip orbit timeline available for this target."
                return
            }
            data = parsed
        } catch {
            note = error.localizedDescription
        }
    }
}
