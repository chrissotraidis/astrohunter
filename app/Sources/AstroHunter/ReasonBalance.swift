import SwiftUI

/// The reasons for and against a find on a beam that tips toward the side with more of them, with the open questions
/// under it. It counts the reasons; it does not weigh them, and says so.
struct ReasonBalance: View {
    let pros: Int, cons: Int, open: Int
    @State private var shown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var tilt: Double {
        let total = max(1, pros + cons)
        return Double(cons - pros) / Double(total) * 9
    }

    var body: some View {
        let layout = ViewThatFits(in: .horizontal) {
            HStack(spacing: 20) { beam; words.frame(minWidth: 240, idealWidth: 300, alignment: .leading) }
            VStack(alignment: .leading, spacing: 10) { beam; words }
        }
        layout
        .padding(14).frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.ink.opacity(0.04)))
        .onAppear { shown = true }
        .accessibilityElement(children: .combine)
    }

    private var beam: some View {
            Canvas { context, size in
                let mid = CGPoint(x: size.width / 2, y: 22)
                let angle = (shown || reduceMotion ? tilt : 0) * .pi / 180
                let half = size.width * 0.42
                let left = CGPoint(x: mid.x - half * cos(angle), y: mid.y - half * sin(angle))
                let right = CGPoint(x: mid.x + half * cos(angle), y: mid.y + half * sin(angle))
                // The post and its foot.
                var post = Path()
                post.move(to: CGPoint(x: mid.x, y: mid.y))
                post.addLine(to: CGPoint(x: mid.x, y: size.height - 6))
                context.stroke(post, with: .color(Theme.faint), lineWidth: 2)
                context.fill(Path(roundedRect: CGRect(x: mid.x - 22, y: size.height - 7, width: 44, height: 4), cornerRadius: 2), with: .color(Theme.faint))
                // The beam.
                var beam = Path()
                beam.move(to: left)
                beam.addLine(to: right)
                context.stroke(beam, with: .color(Theme.text.opacity(0.8)), style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                context.fill(Path(ellipseIn: CGRect(x: mid.x - 5, y: mid.y - 5, width: 10, height: 10)), with: .color(Theme.tan))
                // A pan under each end, its size growing with its count.
                for (end, count, color) in [(left, pros, Theme.green), (right, cons, Theme.amber)] {
                    var strings = Path()
                    strings.move(to: end)
                    strings.addLine(to: CGPoint(x: end.x - 16, y: end.y + 22))
                    strings.move(to: end)
                    strings.addLine(to: CGPoint(x: end.x + 16, y: end.y + 22))
                    context.stroke(strings, with: .color(Theme.faint), lineWidth: 1)
                    let pan = CGRect(x: end.x - 22, y: end.y + 20, width: 44, height: 10)
                    context.fill(Path(roundedRect: pan, cornerRadius: 5), with: .color(color.opacity(0.85)))
                    context.draw(Text("\(count)").font(.system(size: 14 * Theme.scale, weight: .bold).monospacedDigit()).foregroundStyle(color),
                                 at: CGPoint(x: end.x, y: end.y + 44))
                }
            }
            .frame(width: 220, height: 96)
            .animation(reduceMotion ? nil : .spring(response: 0.9, dampingFraction: 0.55), value: shown)
    }

    private var words: some View {
            VStack(alignment: .leading, spacing: 6) {
                Text(pros > cons ? "More reasons for than against" : cons > pros ? "More reasons against than for" : "As many reasons for as against")
                    .font(.system(size: 14 * Theme.scale, weight: .semibold))
                Text("\(counted(pros, "reason")) for, \(cons) against\(open > 0 ? ", \(open) still open" : ""). Counted, not weighed: one strong reason can outweigh many weak ones, so read them before you decide.")
                    .font(.system(size: 12.5 * Theme.scale)).foregroundStyle(Theme.dim).fixedSize(horizontal: false, vertical: true)
            }
    }
}
