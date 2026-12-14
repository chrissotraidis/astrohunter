import AppKit
import SwiftUI

/// Parsed payload for `nearby_stars_sky_image`, unit-testable without network.
struct NearbySkyData: Equatable {
    struct Star: Identifiable, Equatable {
        let source: String
        let arcsec: Double
        let gMag: Double?
        let deltaG: Double?
        let u: Double
        let v: Double
        let isTarget: Bool
        let within1Px: Bool
        let within2Px: Bool
        var id: String { source }
    }

    let fovArcsec: Double
    let tessPixelArcsec: Double
    let imagePath: String
    let skyStatus: String
    let gaiaStatus: String
    let gaiaDetail: String
    let stars: [Star]

    var neighbours: [Star] { stars.filter { !$0.isTarget } }

    static func parse(_ json: JSON) -> NearbySkyData? {
        guard let fov = json["fov_arcsec"] as? Double, fov > 0 else { return nil }
        let sky = json["sky_image"] as? JSON ?? [:]
        let gaia = json["gaia"] as? JSON ?? [:]
        let stars: [Star] = (gaia["stars"] as? [JSON] ?? []).compactMap { s in
            guard let src = (s["source"] as? String) ?? (s["id"] as? String),
                  let u = s["u"] as? Double,
                  let v = s["v"] as? Double else { return nil }
            return Star(
                source: src,
                arcsec: s["arcsec"] as? Double ?? 0,
                gMag: s["g"] as? Double,
                deltaG: s["delta_g"] as? Double,
                u: u,
                v: v,
                isTarget: s["is_target"] as? Bool ?? false,
                within1Px: s["within_1_tess_px"] as? Bool ?? false,
                within2Px: s["within_2_tess_px"] as? Bool ?? false
            )
        }
        return NearbySkyData(
            fovArcsec: fov,
            tessPixelArcsec: json["tess_pixel_arcsec"] as? Double ?? 21.0,
            imagePath: sky["image_path"] as? String ?? "",
            skyStatus: sky["status"] as? String ?? "could_not_check",
            gaiaStatus: gaia["status"] as? String ?? "could_not_check",
            gaiaDetail: gaia["detail"] as? String ?? "",
            stars: stars
        )
    }
}

/// Sky cutout (DSS2 colour, North up, East left) with Gaia DR3 neighbours and the 21″ TESS pixel grid overlaid.
struct NearbyStarsSkyView: View {
    @EnvironmentObject var app: AppState
    let query: String
    let ra: Double
    let dec: Double
    var compact: Bool = false

    @State private var data: NearbySkyData?
    @State private var loading = false
    @State private var problem = ""

    init(query: String, ra: Double, dec: Double, compact: Bool = false, initialData: NearbySkyData? = nil) {
        self.query = query
        self.ra = ra
        self.dec = dec
        self.compact = compact
        _data = State(initialValue: initialData)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Label("Nearby stars & TESS 21″ grid", systemImage: "grid")
                    .font(.system(size: (compact ? 12.5 : 14) * Theme.scale, weight: .semibold))
                Spacer()
                if loading {
                    ProgressView().controlSize(.small)
                } else if data == nil {
                    Button("Show sky & grid") { Task { await load() } }.buttonStyle(SecondaryButton())
                } else {
                    Button { Task { await load() } } label: { Image(systemName: "arrow.clockwise") }
                        .buttonStyle(IconButton(size: 26))
                        .help("Reload sky image and Gaia neighbours")
                }
            }
            if !problem.isEmpty {
                Text(problem).font(.system(size: 12 * Theme.scale)).foregroundStyle(Theme.amber)
            }
            if let data {
                let side: CGFloat = compact ? 220 : 280
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .top, spacing: 16) {
                        skyCanvas(data, side: side).frame(width: side, height: side)
                        neighbourList(data).frame(minWidth: 180, maxWidth: .infinity, alignment: .leading)
                    }
                    VStack(alignment: .leading, spacing: 12) {
                        skyCanvas(data, side: side).frame(width: side, height: side)
                        neighbourList(data)
                    }
                }
                Text(String(format: "%.0f″ × %.0f″ DSS2 colour · 21″ TESS pixel grid · North up, East left · %@",
                            data.fovArcsec, data.fovArcsec, data.gaiaDetail))
                    .font(.system(size: 11 * Theme.scale))
                    .foregroundStyle(Theme.faint)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(compact ? 10 : 14)
        .panel(padding: 0, radius: compact ? 10 : 14)
        .onChange(of: query + "\(ra)\(dec)") {
            data = nil
            problem = ""
        }
        .task(id: query + "\(ra)\(dec)") {
            if !compact && data == nil { await load() }
        }
    }

    private func skyCanvas(_ data: NearbySkyData, side: CGFloat) -> some View {
        ZStack(alignment: .topLeading) {
            if !data.imagePath.isEmpty, let img = Images.load(data.imagePath) {
                Image(nsImage: img)
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fill)
                    .frame(width: side, height: side)
            } else {
                Rectangle().fill(Theme.bg)
            }
            Canvas { ctx, size in
                let pixelsAcross = data.fovArcsec / data.tessPixelArcsec
                let cell = size.width / CGFloat(pixelsAcross)
                let center = CGPoint(x: size.width / 2, y: size.height / 2)

                // 21″ TESS pixel grid centered on the target pixel
                var gridPath = Path()
                let halfCells = Int(ceil(pixelsAcross / 2)) + 1
                for i in -halfCells...halfCells {
                    let offset = (CGFloat(i) - 0.5) * cell
                    let x = center.x + offset
                    let y = center.y + offset
                    if x >= 0 && x <= size.width {
                        gridPath.move(to: CGPoint(x: x, y: 0))
                        gridPath.addLine(to: CGPoint(x: x, y: size.height))
                    }
                    if y >= 0 && y <= size.height {
                        gridPath.move(to: CGPoint(x: 0, y: y))
                        gridPath.addLine(to: CGPoint(x: size.width, y: y))
                    }
                }
                ctx.stroke(gridPath, with: .color(Theme.sky.opacity(0.45)), style: StrokeStyle(lineWidth: 0.75, dash: [3, 3]))

                // Highlight the central 1-pixel (21″) TESS square and 2-pixel (42″) radius
                let centerBox = CGRect(x: center.x - cell / 2, y: center.y - cell / 2, width: cell, height: cell)
                ctx.stroke(Path(centerBox), with: .color(Theme.sky.opacity(0.85)), lineWidth: 1.25)
                let ring42 = CGRect(x: center.x - 2 * cell, y: center.y - 2 * cell, width: 4 * cell, height: 4 * cell)
                ctx.stroke(Path(ellipseIn: ring42), with: .color(Theme.tan.opacity(0.5)), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))

                // Gaia DR3 neighbours
                for s in data.neighbours {
                    guard s.u >= 0 && s.u <= 1 && s.v >= 0 && s.v <= 1 else { continue }
                    let px = CGFloat(s.u) * size.width
                    let py = CGFloat(s.v) * size.height
                    let r: CGFloat = s.within1Px ? 5 : (s.within2Px ? 4 : 3)
                    let tint = s.within1Px ? Theme.amber : (s.within2Px ? Theme.tan : Theme.sky)
                    let rect = CGRect(x: px - r, y: py - r, width: r * 2, height: r * 2)
                    ctx.stroke(Path(ellipseIn: rect), with: .color(tint), lineWidth: 1.5)
                }

                // Target crosshair at center
                var cross = Path()
                cross.move(to: CGPoint(x: center.x - 7, y: center.y)); cross.addLine(to: CGPoint(x: center.x + 7, y: center.y))
                cross.move(to: CGPoint(x: center.x, y: center.y - 7)); cross.addLine(to: CGPoint(x: center.x, y: center.y + 7))
                ctx.stroke(cross, with: .color(Theme.green), lineWidth: 1.5)
            }
            // North / East compass label
            Text("N ↑  E ←")
                .font(.system(size: 10 * Theme.scale, weight: .semibold, design: .monospaced))
                .foregroundStyle(Theme.text)
                .padding(.horizontal, 6).padding(.vertical, 2)
                .background(RoundedRectangle(cornerRadius: 4).fill(Color.black.opacity(0.6)))
                .padding(6)
        }
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Theme.line))
        .accessibilityLabel("Sky cutout with Gaia DR3 neighbours and 21 arcsecond TESS pixel grid")
    }

    private func neighbourList(_ data: NearbySkyData) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Gaia DR3 neighbours").font(.system(size: 12 * Theme.scale, weight: .semibold))
            if data.gaiaStatus == "could_not_check" {
                Text("Could not check Gaia DR3.").font(.system(size: 12 * Theme.scale)).foregroundStyle(Theme.amber)
            } else if data.neighbours.isEmpty {
                Text("No Gaia DR3 star brighter than G 18 within \(Int(data.fovArcsec / 2))″.")
                    .font(.system(size: 12 * Theme.scale)).foregroundStyle(Theme.dim)
            } else {
                ForEach(data.neighbours.prefix(6)) { n in
                    HStack(spacing: 8) {
                        Circle()
                            .fill(n.within1Px ? Theme.amber : (n.within2Px ? Theme.tan : Theme.sky))
                            .frame(width: 7, height: 7)
                        Text(String(format: "%.1f″", n.arcsec))
                            .font(.system(size: 12 * Theme.scale, design: .monospaced))
                            .frame(width: 44, alignment: .trailing)
                        if let g = n.gMag {
                            Text(String(format: "G %.1f", g))
                                .font(.system(size: 12 * Theme.scale, design: .monospaced))
                                .foregroundStyle(Theme.dim)
                        }
                        if let dg = n.deltaG {
                            Text(String(format: "(ΔG %+.1f)", dg))
                                .font(.system(size: 11.5 * Theme.scale, design: .monospaced))
                                .foregroundStyle(dg <= 3 ? Theme.amber : Theme.faint)
                        }
                        Spacer()
                    }
                }
                if data.neighbours.count > 6 {
                    Text("+ \(data.neighbours.count - 6) more in frame")
                        .font(.system(size: 11 * Theme.scale)).foregroundStyle(Theme.faint)
                }
            }
        }
    }

    private func load() async {
        guard !loading else { return }
        loading = true
        problem = ""
        defer { loading = false }
        var args: JSON = ["fov_arcsec": 126.0]
        if !query.isEmpty { args["query"] = query }
        if ra != 0 || dec != 0 { args["ra"] = ra; args["dec"] = dec }
        do {
            let text = try await app.engine.callTool("nearby_stars_sky_image", args)
            guard let got = (try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? JSON,
                  let parsed = NearbySkyData.parse(got) else {
                problem = "Could not load nearby sky image."
                return
            }
            data = parsed
        } catch {
            problem = error.localizedDescription
        }
    }
}
