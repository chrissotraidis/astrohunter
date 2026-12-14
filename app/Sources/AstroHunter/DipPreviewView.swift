import Charts
import SwiftUI

/// Pre-project published dip previews: a small light-curve snippet around each published discovery dip
/// alongside its TESS 11×11 pixel cutout (TESScut) at the same time. Never opens held-back sectors.
struct DipPreviewStrip: View {
    @EnvironmentObject var app: AppState
    let tic: String

    @State private var loading = false
    @State private var loaded: Bool
    @State private var problem = ""
    @State private var dips: [JSON]

    init(tic: String, initialDips: [JSON] = []) {
        self.tic = tic
        _dips = State(initialValue: initialDips)
        _loaded = State(initialValue: !initialDips.isEmpty)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Label("Published dip previews", systemImage: "chart.xyaxis.line")
                    .font(.system(size: 12.5 * Theme.scale, weight: .semibold))
                Spacer()
                if loading {
                    ProgressView().controlSize(.small)
                } else {
                    Button(loaded ? "Refresh" : "Show dip previews") {
                        Task { await load() }
                    }
                    .buttonStyle(SecondaryButton())
                    .help("Fetches only the published discovery-sector light curve and TESS pixel cutout; never opens held-back sectors.")
                }
            }
            if !problem.isEmpty {
                Text(problem).font(.system(size: 12 * Theme.scale)).foregroundStyle(Theme.amber)
            }
            if !dips.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(Array(dips.enumerated()), id: \.offset) { idx, dip in
                        DipPreviewCard(index: idx + 1, dip: dip)
                    }
                }
            }
        }
        .onChange(of: tic) {
            dips = []
            loaded = false
            problem = ""
        }
    }

    private func load() async {
        guard !loading else { return }
        loading = true
        problem = ""
        defer { loading = false }
        do {
            let text = try await app.engine.callTool("dip_previews", ["tic": tic])
            guard let got = (try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? JSON else {
                problem = "Could not read dip previews."
                return
            }
            dips = got["dips"] as? [JSON] ?? []
            loaded = true
            if dips.isEmpty {
                problem = got["detail"] as? String ?? "No published dip previews available."
            }
        } catch {
            problem = error.localizedDescription
        }
    }
}

private struct DipPreviewCard: View {
    let index: Int
    let dip: JSON

    private var sector: Int { dip["sector"] as? Int ?? 0 }
    private var btjd: Double { dip["dip_btjd"] as? Double ?? 0 }
    private var durationHours: Double { dip["duration_hours"] as? Double ?? 4 }
    private var lc: JSON { dip["light_curve"] as? JSON ?? [:] }
    private var pixels: JSON { dip["pixels"] as? JSON ?? [:] }

    private var points: [(h: Double, ppt: Double)] {
        (lc["points"] as? [[Double]] ?? []).compactMap { pair in
            pair.count >= 2 ? (pair[0], pair[1]) : nil
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text("Dip \(index) · S\(sector)")
                    .font(.system(size: 12.5 * Theme.scale, weight: .semibold))
                Text(String(format: "BTJD %.3f", btjd))
                    .font(.system(size: 12 * Theme.scale, design: .monospaced))
                    .foregroundStyle(Theme.dim)
                Spacer()
                if let depth = lc["measured_depth_ppt"] as? Double {
                    Text(String(format: "%.2f ppt", depth))
                        .font(.system(size: 11.5 * Theme.scale, design: .monospaced))
                        .foregroundStyle(Theme.tan)
                }
            }
            HStack(alignment: .top, spacing: 12) {
                lightCurveView
                    .frame(maxWidth: .infinity, minHeight: 100, maxHeight: 110)
                pixelCutoutView
                    .frame(width: 104, height: 104)
            }
            let lcRed = lc["reduction"] as? String ?? "TESS"
            let offText = (pixels["offset_pixels"] as? Double).map { String(format: " · peak %.1f px from target", $0) } ?? ""
            Text("\(lcRed) light curve (±hours from dip) & 11×11 TESS cutout (21″/px)\(offText)")
                .font(.system(size: 11 * Theme.scale))
                .foregroundStyle(Theme.faint)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.ink.opacity(0.04)))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Theme.line))
    }

    @ViewBuilder private var lightCurveView: some View {
        if points.isEmpty {
            Text(lc["detail"] as? String ?? "No light curve snippet")
                .font(.system(size: 11.5 * Theme.scale))
                .foregroundStyle(Theme.faint)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            let halfH = durationHours / 2.0
            Chart {
                RectangleMark(xStart: .value("Start", -halfH), xEnd: .value("End", halfH))
                    .foregroundStyle(Theme.tan.opacity(0.16))
                ForEach(Array(points.enumerated()), id: \.offset) { _, p in
                    PointMark(x: .value("Hours", p.h), y: .value("ppt", p.ppt))
                        .symbolSize(12)
                        .foregroundStyle(Theme.sky.opacity(0.85))
                }
            }
            .chartXAxisLabel("Hours from dip")
            .chartYAxisLabel("ppt")
        }
    }

    @ViewBuilder private var pixelCutoutView: some View {
        let rawGrid = (pixels["diff_grid"] as? [[Double?]]) ?? (pixels["median_grid"] as? [[Double?]]) ?? []
        let targetXY = pixels["target_xy"] as? [Double]
        let dimmestXY = pixels["dimmest_xy"] as? [Int]
        let neighbours = pixels["neighbours"] as? [JSON] ?? []

        if rawGrid.isEmpty {
            ZStack {
                RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Theme.ink.opacity(0.06))
                Text("No cutout").font(.system(size: 10.5 * Theme.scale)).foregroundStyle(Theme.faint)
            }
        } else {
            Canvas { ctx, size in
                let rows = rawGrid.count
                let cols = rawGrid.first?.count ?? rows
                guard rows > 0, cols > 0 else { return }
                let flat = rawGrid.flatMap { $0 }.compactMap { $0 }
                let lo = flat.min() ?? 0
                let hi = max(lo + 1e-6, flat.max() ?? 1)
                let cw = size.width / CGFloat(cols)
                let ch = size.height / CGFloat(rows)

                for r in 0..<rows {
                    for c in 0..<cols {
                        let v = rawGrid[r][c] ?? lo
                        let norm = min(1, max(0, (v - lo) / (hi - lo)))
                        let rect = CGRect(x: CGFloat(c) * cw, y: CGFloat(rows - 1 - r) * ch, width: cw + 0.5, height: ch + 0.5)
                        ctx.fill(Path(rect), with: .color(Theme.sky.opacity(0.12 + 0.85 * norm)))
                    }
                }
                // Gaia neighbours
                for n in neighbours {
                    if let xy = n["xy"] as? [Double], xy.count == 2 {
                        let px = (CGFloat(xy[0]) + 0.5) * cw
                        let py = (CGFloat(rows) - 0.5 - CGFloat(xy[1])) * ch
                        ctx.fill(Path(ellipseIn: CGRect(x: px - 2.5, y: py - 2.5, width: 5, height: 5)), with: .color(Theme.amber))
                    }
                }
                // Target crosshair
                if let txy = targetXY, txy.count == 2 {
                    let px = (CGFloat(txy[0]) + 0.5) * cw
                    let py = (CGFloat(rows) - 0.5 - CGFloat(txy[1])) * ch
                    var cross = Path()
                    cross.move(to: CGPoint(x: px - 5, y: py)); cross.addLine(to: CGPoint(x: px + 5, y: py))
                    cross.move(to: CGPoint(x: px, y: py - 5)); cross.addLine(to: CGPoint(x: px, y: py + 5))
                    ctx.stroke(cross, with: .color(Theme.text), lineWidth: 1.5)
                }
                // Dimmest pixel ring
                if let dxy = dimmestXY, dxy.count == 2 {
                    let rx = CGFloat(dxy[0]) * cw
                    let ry = CGFloat(rows - 1 - dxy[1]) * ch
                    ctx.stroke(Path(CGRect(x: rx + 1, y: ry + 1, width: cw - 2, height: ch - 2)), with: .color(Theme.green), lineWidth: 1.5)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(Theme.line))
            .accessibilityLabel("TESS pixel cutout for sector \(sector)")
        }
    }
}
