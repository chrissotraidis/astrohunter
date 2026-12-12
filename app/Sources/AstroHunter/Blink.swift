import SwiftUI

/// Dated pictures of one field, one at a time, as WiseView and a blink comparator show them: step with the arrow keys
/// or play them on a timer, stretch the contrast, zoom on the track, and show each season against the others as a
/// difference. The held-back season stays hidden until the reveal. Rings mark where earlier seasons predicted the
/// moving point and, after the reveal, where the nearest point was found. A click marks where the person sees it.
struct BlinkView: View {
    @EnvironmentObject var app: AppState
    let root: String, pid: String
    let seasons: [Int]
    let mjd: [Double]
    let revealed: Bool
    let predicted: [[Double]]
    let found: [[Double]]
    let shape: [Int]
    let scale: Double

    @State private var index = 0
    @State private var playing = false
    @State private var seconds = 0.8
    /// The engine's stacked seasons, as numbers; empty until they arrive, and then the saved pictures are shown instead.
    @State private var stacks: [[Double?]] = []
    @State private var lowPercent = 1.0
    @State private var highPercent = 99.5
    @State private var zoom = 1.0
    @State private var difference = false
    @State private var picked: CGPoint?
    @State private var note = ""
    @State private var marks: [JSON] = []
    @State private var problem = ""
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var width: Int { shape.count == 2 ? shape[1] : 145 }
    private var height: Int { shape.count == 2 ? shape[0] : 101 }
    private var isHeldBack: Bool { index == seasons.count - 1 }
    private var hidden: Bool { isHeldBack && !revealed }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            picture
                .aspectRatio(CGFloat(width) / CGFloat(height), contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 10))
            HStack(spacing: 8) {
                Button { step(-1) } label: { Image(systemName: "chevron.left") }.buttonStyle(SecondaryButton()).help("Earlier season (←)")
                    .keyboardShortcut(.leftArrow, modifiers: []).accessibilityLabel("Earlier season")
                Button { playing.toggle() } label: { Image(systemName: playing ? "pause.fill" : "play.fill") }.buttonStyle(SecondaryButton())
                    .help(playing ? "Stop the blink" : "Blink through the seasons").disabled(reduceMotion)
                    .accessibilityLabel(playing ? "Stop the blink" : "Blink through the seasons")
                Button { step(1) } label: { Image(systemName: "chevron.right") }.buttonStyle(SecondaryButton()).help("Later season (→)")
                    .keyboardShortcut(.rightArrow, modifiers: []).accessibilityLabel("Later season")
                Text(label(index)).font(.system(size: 13 * Theme.scale, weight: .medium)).monospacedDigit()
                Spacer()
            }
            if !stacks.isEmpty { adjustments }
            markForm
            Text(caption).font(.system(size: 12.5 * Theme.scale)).foregroundStyle(Theme.faint).fixedSize(horizontal: false, vertical: true)
        }
        .padding(14).panel()
        .task(id: playing) {
            while playing && !Task.isCancelled {
                try? await Task.sleep(for: .seconds(seconds))
                if playing { step(1) }
            }
        }
        .task(id: revealed) { await load() }
        .onChange(of: index) { picked = nil }
    }

    // MARK: controls

    private var adjustments: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Text("Contrast").foregroundStyle(Theme.dim)
                Slider(value: $lowPercent, in: 0...50).frame(maxWidth: 140).accessibilityLabel("Black point percentile")
                    .accessibilityValue(String(format: "%.0f percent", lowPercent))
                Slider(value: $highPercent, in: 80...100).frame(maxWidth: 140).accessibilityLabel("White point percentile")
                    .accessibilityValue(String(format: "%.1f percent", highPercent))
                Toggle("Difference", isOn: $difference).toggleStyle(.switch)
                    .help("Each season minus the median of the other shown seasons: what moved shows light and dark")
            }
            HStack(spacing: 10) {
                Text("Zoom").foregroundStyle(Theme.dim)
                Picker("Zoom", selection: $zoom) {
                    Text("1×").tag(1.0); Text("2×").tag(2.0); Text("4×").tag(4.0)
                }
                .pickerStyle(.segmented).labelsHidden().frame(maxWidth: 150)
                Text("Speed").foregroundStyle(Theme.dim)
                Slider(value: $seconds, in: 0.2...1.6).frame(maxWidth: 140).accessibilityLabel("Seconds per season")
                    .accessibilityValue(String(format: "%.1f seconds", seconds))
                Text(String(format: "%.1f s", seconds)).monospacedDigit().foregroundStyle(Theme.dim)
            }
        }
        .font(.system(size: 12.5 * Theme.scale))
        .controlSize(Theme.scale >= 1.2 ? .large : .regular)
    }

    private var markForm: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                if let picked {
                    Text(String(format: "x %.1f, y %.1f", picked.x, picked.y)).font(.system(size: 12.5 * Theme.scale, design: .monospaced))
                    TextField("What you see here", text: $note).textFieldStyle(.roundedBorder).frame(maxWidth: 300)
                    Button("Save mark") { Task { await saveMark(picked) } }.buttonStyle(PrimaryButton()).disabled(app.userName.isEmpty)
                    Button("Cancel") { self.picked = nil }.buttonStyle(SecondaryButton())
                } else if !hidden {
                    Text("Click the picture where you see the moving point to mark it.")
                        .font(.system(size: 12.5 * Theme.scale)).foregroundStyle(Theme.faint)
                }
            }
            ImportMarks(root: root, prediction: pid, reload: readMarks)
            ForEach(Array(marksHere.enumerated()), id: \.offset) { _, m in
                Text(Self.markWords(m)).font(.system(size: 12.5 * Theme.scale)).foregroundStyle(Theme.dim)
                AskAboutMark(mark: m)
            }
            if !problem.isEmpty {
                Label(problem, systemImage: "exclamationmark.triangle").font(.system(size: 12.5 * Theme.scale)).foregroundStyle(Theme.amber)
            }
        }
    }

    private func step(_ by: Int) {
        let count = seasons.count
        guard count > 0 else { return }
        index = (index + by + count) % count
    }

    private func label(_ i: Int) -> String {
        guard i < mjd.count else { return "" }
        let date = Date(timeIntervalSince1970: (mjd[i] - 40587) * 86400)
        let held = i == seasons.count - 1 ? (revealed ? ", held back until the reveal" : ", held back") : ""
        return "Season \(i + 1) of \(seasons.count) · \(date.formatted(.dateTime.month(.abbreviated).year()))" + held
    }

    private var caption: String {
        String(format: "NEOWISE W2, each season the median of its exposures. %d × %d pixels of %.3f″ (%.1f′ × %.1f′), north up, east left. Amber ring: where the earlier seasons predicted the point; green: the point found there; blue cross: your mark.",
               width, height, scale, Double(width) * scale / 60, Double(height) * scale / 60)
    }

    // MARK: the picture

    @ViewBuilder private var picture: some View {
        GeometryReader { geo in
            ZStack {
                if hidden {
                    Rectangle().fill(Theme.side)
                    Label("Hidden until the reveal", systemImage: "lock").font(.system(size: 13 * Theme.scale)).foregroundStyle(Theme.dim)
                } else {
                    ZStack {
                        if let image = rendered() {
                            Image(decorative: image, scale: 1).resizable().interpolation(.none)
                        } else if let image = NSImage(contentsOfFile: root + "/case/blink/\(pid)/" + String(format: "season-%02d.png", seasons[safe: index] ?? 0)) {
                            Image(nsImage: image).resizable().interpolation(.none)
                        } else {
                            Rectangle().fill(Theme.side)
                        }
                        if isHeldBack {
                            ForEach(Array(predicted.enumerated()), id: \.offset) { _, xy in ring(xy, geo.size, color: Theme.amber, dashed: true) }
                            if revealed { ForEach(Array(found.enumerated()), id: \.offset) { _, xy in ring(xy, geo.size, color: Theme.green, dashed: false) } }
                        }
                        ForEach(Array(marksHere.enumerated()), id: \.offset) { _, m in
                            if let xy = m["xy"] as? [Double], xy.count == 2 { cross(CGPoint(x: xy[0], y: xy[1]), geo.size) }
                        }
                        if let picked { cross(picked, geo.size) }
                    }
                    .contentShape(Rectangle())
                    .onTapGesture { location in
                        picked = CGPoint(x: location.x / geo.size.width * Double(width) - 0.5,
                                         y: Double(height) - 0.5 - location.y / geo.size.height * Double(height))
                    }
                    .scaleEffect(zoom, anchor: anchor)
                }
            }
            .clipped()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(hidden ? "Held-back season, hidden until the reveal" : "\(label(index))\(difference ? ", as a difference" : "")")
        .accessibilityValue("\(counted(marksHere.count, "mark")) in this season")
    }

    /// Zoom holds the track's latest known position still: the point found, or the predicted one.
    private var anchor: UnitPoint {
        guard let xy = found.first ?? predicted.first, xy.count == 2 else { return .center }
        return UnitPoint(x: (xy[0] + 0.5) / Double(width), y: (Double(height) - 0.5 - xy[1]) / Double(height))
    }

    /// The season as a picture, stretched between two percentiles. As a difference, the other shown seasons' median
    /// is taken off each pixel and the stretch is even about zero. Drawing only: nothing here goes into the record.
    private func rendered() -> CGImage? {
        guard index < stacks.count, stacks[index].count == width * height else { return nil }
        var values = stacks[index]
        if difference {
            let others = stacks.indices.filter { $0 != index && !(revealed == false && $0 == seasons.count - 1) }
            values = values.indices.map { i in
                let around = others.compactMap { stacks[$0][i] }.sorted()
                guard let v = values[i], !around.isEmpty else { return nil }
                return v - around[around.count / 2]
            }
        }
        let finite = values.compactMap { $0 }.sorted()
        guard !finite.isEmpty else { return nil }
        func percentile(_ q: Double) -> Double { finite[min(finite.count - 1, max(0, Int(q / 100 * Double(finite.count - 1))))] }
        var low = percentile(lowPercent), high = percentile(highPercent)
        if difference {
            let reach = max(abs(percentile(100 - highPercent)), abs(high), 1e-9)
            low = -reach; high = reach
        }
        var bytes = [UInt8](repeating: 0, count: width * height)
        for row in 0..<height {
            // Row 0 of the grid is the south edge, drawn at the bottom.
            let source = (height - 1 - row) * width
            for column in 0..<width {
                let v = values[source + column] ?? low
                bytes[row * width + column] = UInt8(max(0, min(255, (v - low) / max(high - low, 1e-9) * 255)))
            }
        }
        guard let provider = CGDataProvider(data: Data(bytes) as CFData) else { return nil }
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: width,
                       space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGBitmapInfo(rawValue: 0), provider: provider,
                       decode: nil, shouldInterpolate: false, intent: .defaultIntent)
    }

    /// A ring at a grid position. The grid's row 0 is its south edge, at the bottom of the picture.
    private func ring(_ xy: [Double], _ size: CGSize, color: Color, dashed: Bool) -> some View {
        let w = Double(width), h = Double(height)
        let x = (xy[0] + 0.5) / w * size.width, y = (h - 0.5 - xy[1]) / h * size.height
        // The ring keeps its size on screen at any zoom, so it never hides the point.
        let r = max(10, 2.3 / w * size.width * 2) / zoom
        return Circle().strokeBorder(color, style: StrokeStyle(lineWidth: 2 / zoom, dash: dashed ? [4 / zoom, 3 / zoom] : []))
            .frame(width: r * 2, height: r * 2).position(x: x, y: y).accessibilityHidden(true)
    }

    private func cross(_ xy: CGPoint, _ size: CGSize) -> some View {
        let x = (xy.x + 0.5) / Double(width) * size.width, y = (Double(height) - 0.5 - xy.y) / Double(height) * size.height
        let arm = 9 / zoom
        return Path { path in
            path.move(to: CGPoint(x: x - arm, y: y)); path.addLine(to: CGPoint(x: x + arm, y: y))
            path.move(to: CGPoint(x: x, y: y - arm)); path.addLine(to: CGPoint(x: x, y: y + arm))
        }
        .stroke(Theme.accent, lineWidth: 2 / zoom).accessibilityHidden(true)
    }

    // MARK: marks

    private var marksHere: [JSON] {
        marks.filter { $0["kind"] as? String == "blink" && $0["prediction"] as? String == pid && $0["season_index"] as? Int == index }
    }

    static func markWords(_ m: JSON) -> String {
        let season = (m["season_index"] as? Int ?? 0) + 1
        let xy = m["xy"] as? [Double] ?? [0, 0]
        let offset = (m["offset_pixels"] as? Double).map { String(format: ", %.1f px from the track", $0) } ?? ", no track in that season"
        let note = (m["note"] as? String).flatMap { $0.isEmpty ? nil : " — \($0)" } ?? ""
        return String(format: "Season %d at x %.1f, y %.1f", season, xy.first ?? 0, xy.last ?? 0) + offset + ", by \(m["by"] as? String ?? "?")" + note
    }

    private func readMarks() {
        marks = FileManager.default.contents(atPath: root + "/case/marks.json").flatMap { try? JSONSerialization.jsonObject(with: $0) as? [JSON] } ?? []
    }

    private func saveMark(_ xy: CGPoint) async {
        problem = ""
        do {
            _ = try await app.engine.callTool("mark_blink", ["project": root, "prediction_id": pid, "season_index": index,
                                                             "x": xy.x, "y": xy.y, "note": note, "by": app.userName])
            picked = nil
            note = ""
            readMarks()
        } catch {
            problem = error.localizedDescription
        }
    }

    private func load() async {
        readMarks()
        guard let text = try? await app.engine.callTool("blink_stacks", ["project": root, "prediction_id": pid]),
              let got = (try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? JSON else { return }
        stacks = (got["stacks"] as? [[Any]] ?? []).map { $0.map { $0 as? Double } }
    }
}

private extension Array {
    subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil }
}
