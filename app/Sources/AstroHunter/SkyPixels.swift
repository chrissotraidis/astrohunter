import SwiftUI

/// The pixels behind a revealed window: an 11 × 11 grid of a SPOC target pixel file around the star, each pixel
/// coloured by the light it lost during the window, the target marked, the pixel that lost most ringed and the Gaia
/// stars on the grid drawn as dots. The engine measures everything; this view only draws it.
struct SkyPixels: View {
    @EnvironmentObject var app: AppState
    let root: String
    let prediction: JSON
    /// The window centre chosen above, in BTJD.
    var focus: Double?

    @State private var enlarged = false
    @State private var contrast = 1.0
    @State private var observation = ""
    @State private var grid: JSON = [:]
    @State private var hovered: (x: Int, y: Int)?
    @State private var problem = ""

    private var duration: Double { (prediction["basis"] as? JSON)?["duration_hours"] as? Double ?? 0 }

    /// Each opened target pixel file with the window centre of this prediction that falls in its sector.
    private var choices: [(id: String, sector: Int, center: Double)] {
        let listed = (FileManager.default.contents(atPath: root + "/case/observations.json")
            .flatMap { try? JSONSerialization.jsonObject(with: $0) as? [JSON] }) ?? []
        let windows = prediction["windows"] as? [JSON] ?? []
        return listed.compactMap { o in
            guard let id = o["id"] as? String, id.hasSuffix("-PIXELS") else { return nil }
            let lightCurve = String(id.dropLast("-PIXELS".count))
            guard let w = windows.first(where: { ($0["observation_ids"] as? [String] ?? []).contains(lightCurve) }),
                  let center = w["center"] as? Double else { return nil }
            return (id, Int("\(o["sector"] ?? "")") ?? 0, center)
        }
    }

    var body: some View {
        let options = choices
        if !options.isEmpty {
            PageSection(title: "Pixels", caption: "Which pixel lost light during the window. Each square is one TESS pixel, 21″ across.") {
                VStack(alignment: .leading, spacing: 12) {
                    if options.count > 1 {
                        // Segments where they fit, a menu in a narrow pane.
                        ViewThatFits(in: .horizontal) {
                            Picker("Window", selection: $observation) {
                                ForEach(options, id: \.id) { Text("Sector \($0.sector), BTJD \(String(format: "%.3f", $0.center))").tag($0.id) }
                            }
                            .pickerStyle(.segmented).labelsHidden().fixedSize()
                            Picker("Window", selection: $observation) {
                                ForEach(options, id: \.id) { Text("Sector \($0.sector), BTJD \(String(format: "%.3f", $0.center))").tag($0.id) }
                            }
                            .pickerStyle(.menu).labelsHidden().fixedSize()
                        }
                        .controlSize(Theme.scale >= 1.2 ? .large : .regular)
                    }
                    if grid.isEmpty {
                        Text(problem.isEmpty ? "Reading the target pixel file…" : problem)
                            .font(.system(size: 13 * Theme.scale)).foregroundStyle(Theme.dim).frame(maxWidth: .infinity, minHeight: 160)
                    } else {
                        // Side by side where there is room; the facts go under the picture in a narrow pane.
                        Button("Enlarge pixels") { enlarged = true }.buttonStyle(SecondaryButton())
                        ViewThatFits(in: .horizontal) {
                            HStack(alignment: .top, spacing: 20) {
                                picture(side: 330).frame(width: 330, height: 330)
                                facts.frame(minWidth: 220, idealWidth: 240, alignment: .leading)
                            }
                            VStack(alignment: .leading, spacing: 14) {
                                picture(side: 300).frame(width: 300, height: 300)
                                facts
                            }
                        }
                    }
                }
                .padding(14).panel()
            }
            .sheet(isPresented: $enlarged) {
                VStack(spacing: 12) {
                    HStack {
                        Text("Pixel contrast")
                        Slider(value: $contrast, in: 1...8).frame(width: 210)
                        Button("Reset") { contrast = 1 }
                        Button("Done") { enlarged = false }.keyboardShortcut(.cancelAction)
                    }
                    picture(side: 540).frame(width: 540, height: 540)
                }
                .padding(20).background(Theme.bg)
            }
            .onAppear { pick(options) }
            .onChange(of: focus) { pick(options) }
            .task(id: observation) { await load(options) }
        }
    }

    private func pick(_ options: [(id: String, sector: Int, center: Double)]) {
        if let focus, let near = options.first(where: { abs($0.center - focus) < 1e-6 }) {
            observation = near.id
        } else if observation.isEmpty {
            observation = options.last?.id ?? ""
        }
    }

    private func load(_ options: [(id: String, sector: Int, center: Double)]) async {
        guard let chosen = options.first(where: { $0.id == observation }) else { return }
        grid = [:]
        problem = ""
        do {
            let text = try await app.engine.callTool("pixel_grid", ["project": root, "observation_id": chosen.id,
                                                                    "center_btjd": chosen.center, "duration_hours": duration])
            grid = (try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? JSON ?? [:]
        } catch {
            problem = error.localizedDescription
        }
    }

    // MARK: the picture

    private var values: [[Double?]] { PixelPicture.values(grid) }
    private var neighbours: [JSON] { PixelPicture.neighbours(grid) }

    private func picture(side: CGFloat) -> some View {
        let size = max(values.count, values.first?.count ?? 0)
        return PixelPicture(grid: grid, hovered: hovered, contrast: contrast)
            .onContinuousHover { phase in
                guard case .active(let location) = phase, size > 0 else { hovered = nil; return }
                let cell = side / CGFloat(size)
                hovered = (Int(location.x / cell), size - 1 - Int(location.y / cell))
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Pixels of sector \(String(describing: grid["sector"] ?? "")) around the window")
            .accessibilityValue(summary)
    }

    private var gaiaAvailable: Bool { grid["gaia_available"] as? Bool ?? true }

    private var summary: String {
        let offset = grid["offset_pixels"] as? Double ?? 0
        let close = neighbours.filter { ($0["arcsec"] as? Double ?? 99) <= 21 }.count
        return String(format: "Most light lost %.1f pixel (%.0f″) from the target. ", offset, offset * 21)
            + (gaiaAvailable ? "\(counted(neighbours.count, "Gaia star")) on the grid, \(close) within one pixel of the target." : "Gaia unavailable.")
    }

    // MARK: beside it

    private var facts: some View {
        let close = neighbours.filter { ($0["arcsec"] as? Double ?? 99) <= 21 }
        return VStack(alignment: .leading, spacing: 10) {
            Text(String(format: "Most light lost %.1f pixel (%.0f″) from the target", grid["offset_pixels"] as? Double ?? 0, (grid["offset_pixels"] as? Double ?? 0) * 21))
                .font(.system(size: 14 * Theme.scale, weight: .semibold)).fixedSize(horizontal: false, vertical: true)
            legend("plus", "The target", Theme.text)
            legend("circle", "The pixel that lost most light", Theme.primary)
            if gaiaAvailable { legend("circle.fill", "A Gaia DR3 star brighter than G 18. Larger is brighter.", Theme.text) }
            legend("square.fill", "Light lost during the window; darker lost less", Theme.amber)
            if let hovered, hovered.y >= 0, hovered.y < values.count, hovered.x >= 0, hovered.x < (values.first?.count ?? 0) {
                Text(values[hovered.y][hovered.x].map { String(format: "This pixel lost %.1f e⁻/s", $0) } ?? "No data in this pixel")
                    .font(.system(size: 12.5 * Theme.scale, design: .monospaced)).foregroundStyle(Theme.dim)
            }
            Hairline()
            if !gaiaAvailable {
                Label("Gaia did not answer. Nearby stars are unknown.", systemImage: "exclamationmark.triangle")
                    .font(.system(size: 13 * Theme.scale)).foregroundStyle(Theme.amber)
            } else {
                Text("Within one pixel of the target · \(close.count)").font(.system(size: 13 * Theme.scale, weight: .semibold))
                ForEach(Array(close.enumerated()), id: \.offset) { _, n in
                    Text(String(format: "Gaia DR3 %@ · G %.1f · %.0f″", n["source"] as? String ?? "?", n["g"] as? Double ?? 0, n["arcsec"] as? Double ?? 0))
                        .font(.system(size: 12.5 * Theme.scale)).foregroundStyle(Theme.dim).textSelection(.enabled)
                }
                Text("A neighbour this close shares the target's pixels, so its dimming could look like the target's.")
                    .font(.system(size: 12 * Theme.scale)).foregroundStyle(Theme.faint).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func legend(_ symbol: String, _ words: String, _ colour: Color) -> some View {
        Label { Text(words).foregroundStyle(Theme.dim) } icon: { Image(systemName: symbol).foregroundStyle(colour) }
            .font(.system(size: 12.5 * Theme.scale))
    }
}

/// The light each pixel lost, drawn from pixel_grid's answer: the grid coloured by light lost, the Gaia stars as dots,
/// the pixel that lost most ringed and the target crossed. Used on the Sky page and on the share card.
struct PixelPicture: View {
    let grid: JSON
    var hovered: (x: Int, y: Int)?
    var contrast = 1.0

    static func values(_ grid: JSON) -> [[Double?]] { (grid["grid"] as? [[Any]] ?? []).map { $0.map { $0 as? Double } } }
    static func neighbours(_ grid: JSON) -> [JSON] { (grid["neighbours"] as? [JSON] ?? []).filter { ($0["arcsec"] as? Double ?? 0) > 2 } }
    private func point(_ key: String) -> CGPoint? {
        guard let xy = grid[key] as? [Double], xy.count == 2 else { return nil }
        return CGPoint(x: xy[0], y: xy[1])
    }

    var body: some View {
        let rows = Self.values(grid)
        let neighbours = Self.neighbours(grid)
        let size = max(rows.count, rows.first?.count ?? 0)
        let largest = rows.flatMap { $0 }.compactMap { $0 }.map(abs).max() ?? 1
        let target = point("target_xy"), dimmest = point("dimmest_xy")
        return Canvas { context, canvas in
                let cell = canvas.width / CGFloat(max(size, 1))
                // TESS rows count up from the bottom of the image, so row 0 is drawn at the bottom, as the sky is.
                func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: (x + 0.5) * cell, y: canvas.height - (y + 0.5) * cell) }
                for (y, row) in rows.enumerated() {
                    for (x, value) in row.enumerated() {
                        let rect = CGRect(x: CGFloat(x) * cell, y: canvas.height - CGFloat(y + 1) * cell, width: cell - 1, height: cell - 1)
                        let share = largest > 0 ? min(1, max(-1, (value ?? 0) / largest * contrast)) : 0
                        let colour = share >= 0 ? Theme.amber.opacity(0.08 + 0.92 * share) : Theme.accent.opacity(0.08 + 0.6 * -share)
                        context.fill(Path(rect), with: .color(value == nil ? Theme.line : colour))
                    }
                }
                for n in neighbours {
                    guard let xy = n["xy"] as? [Double], xy.count == 2 else { continue }
                    let g = n["g"] as? Double ?? 18
                    let r = max(2, 7 - (g - 10) * 0.6)
                    let c = at(xy[0], xy[1])
                    context.fill(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r)), with: .color(Theme.text.opacity(0.85)))
                }
                if let dimmest {
                    let c = at(dimmest.x, dimmest.y)
                    context.stroke(Path(ellipseIn: CGRect(x: c.x - cell * 0.62, y: c.y - cell * 0.62, width: cell * 1.24, height: cell * 1.24)),
                                   with: .color(Theme.primary), lineWidth: 2.5)
                }
                if let target {
                    let c = at(target.x, target.y)
                    var cross = Path()
                    cross.move(to: CGPoint(x: c.x - cell * 0.45, y: c.y)); cross.addLine(to: CGPoint(x: c.x + cell * 0.45, y: c.y))
                    cross.move(to: CGPoint(x: c.x, y: c.y - cell * 0.45)); cross.addLine(to: CGPoint(x: c.x, y: c.y + cell * 0.45))
                    context.stroke(cross, with: .color(.black.opacity(0.7)), lineWidth: 5)
                    context.stroke(cross, with: .color(Theme.text), lineWidth: 2)
                }
                if let hovered {
                    context.stroke(Path(CGRect(x: CGFloat(hovered.x) * cell, y: canvas.height - CGFloat(hovered.y + 1) * cell, width: cell - 1, height: cell - 1)),
                                   with: .color(Theme.text), lineWidth: 1.5)
                }
            }
    }
}
