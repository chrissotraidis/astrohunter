import SwiftUI

/// Dated pictures of one field, one at a time: step with the arrows or play them in turn, as a blink comparator does.
/// The held-back season stays hidden until the reveal. Rings mark where earlier seasons predicted the moving point,
/// and after the reveal where the nearest point in that season was found.
struct BlinkView: View {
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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let tick = Timer.publish(every: 0.8, on: .main, in: .common).autoconnect()

    private var isHeldBack: Bool { index == seasons.count - 1 }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            picture
                .aspectRatio(CGFloat(shape.count == 2 ? shape[1] : 145) / CGFloat(shape.count == 2 ? shape[0] : 101), contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 10))
            HStack(spacing: 8) {
                Button { step(-1) } label: { Image(systemName: "chevron.left") }.buttonStyle(SecondaryButton()).help("Earlier season")
                    .keyboardShortcut(.leftArrow, modifiers: [])
                Button { playing.toggle() } label: { Image(systemName: playing ? "pause.fill" : "play.fill") }.buttonStyle(SecondaryButton())
                    .help(playing ? "Stop the blink" : "Blink through the seasons").disabled(reduceMotion)
                Button { step(1) } label: { Image(systemName: "chevron.right") }.buttonStyle(SecondaryButton()).help("Later season")
                    .keyboardShortcut(.rightArrow, modifiers: [])
                Text(label(index)).font(.system(size: 13 * Theme.scale, weight: .medium)).monospacedDigit()
                Spacer()
            }
            Text(caption).font(.system(size: 12.5 * Theme.scale)).foregroundStyle(Theme.faint).fixedSize(horizontal: false, vertical: true)
        }
        .padding(14).panel()
        .onReceive(tick) { _ in if playing { step(1) } }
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
        let w = shape.count == 2 ? shape[1] : 145, h = shape.count == 2 ? shape[0] : 101
        return String(format: "NEOWISE W2, each season the median of its exposures. %d × %d pixels of %.3f″ (%.1f′ × %.1f′), north up, east left. Amber ring: where the earlier seasons predicted the point; green: the point found there.",
                      w, h, scale, Double(w) * scale / 60, Double(h) * scale / 60)
    }

    @ViewBuilder private var picture: some View {
        GeometryReader { geo in
            ZStack {
                if isHeldBack && !revealed {
                    Rectangle().fill(Theme.side)
                    Label("Hidden until the reveal", systemImage: "lock").font(.system(size: 13 * Theme.scale)).foregroundStyle(Theme.dim)
                } else if let image = NSImage(contentsOfFile: root + "/case/blink/\(pid)/" + String(format: "season-%02d.png", seasons[safe: index] ?? 0)) {
                    Image(nsImage: image).resizable().interpolation(.none)
                } else {
                    Rectangle().fill(Theme.side)
                }
                if isHeldBack {
                    ForEach(Array(predicted.enumerated()), id: \.offset) { _, xy in ring(xy, geo.size, color: Theme.amber, dashed: true) }
                    if revealed { ForEach(Array(found.enumerated()), id: \.offset) { _, xy in ring(xy, geo.size, color: Theme.green, dashed: false) } }
                }
            }
        }
    }

    /// A ring at a grid position. The grid's row 0 is its south edge, at the bottom of the picture.
    private func ring(_ xy: [Double], _ size: CGSize, color: Color, dashed: Bool) -> some View {
        let w = Double(shape.count == 2 ? shape[1] : 145), h = Double(shape.count == 2 ? shape[0] : 101)
        let x = (xy[0] + 0.5) / w * size.width, y = (h - 0.5 - xy[1]) / h * size.height
        let r = max(10, 2.3 / w * size.width * 2)
        return Circle().strokeBorder(color, style: StrokeStyle(lineWidth: 2, dash: dashed ? [4, 3] : []))
            .frame(width: r * 2, height: r * 2).position(x: x, y: y).accessibilityHidden(true)
    }
}

private extension Array {
    subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil }
}
