import SwiftUI

/// How much of the account's usage is left, as a small dial that empties: green, then amber when little is left.
struct UsageDial: View {
    let left: Int
    var size: CGFloat = 22
    /// The number in the middle, for the larger dial in Settings; the small one carries the transit drawing.
    var number = false

    private var color: Color { left < AppState.opinionFloor ? Theme.amber : Theme.green }

    var body: some View {
        ZStack {
            Circle().stroke(Theme.ink.opacity(0.14), lineWidth: size * 0.13)
            Circle().trim(from: 0, to: max(0.04, CGFloat(min(max(left, 0), 100)) / 100))
                .stroke(color, style: StrokeStyle(lineWidth: size * 0.13, lineCap: .round)).rotationEffect(.degrees(-90))
            if number {
                Text("\(left)%").font(.system(size: size * 0.27, weight: .semibold)).monospacedDigit().foregroundStyle(Theme.text)
            } else {
                Glyph(name: "sky.transit", size: size * 0.4, weight: .medium).foregroundStyle(color)
            }
        }
        .frame(width: size, height: size)
        .animation(Motion.ease(0.3), value: left)
        .accessibilityElement().accessibilityLabel("\(left) percent of your plan's usage is left")
    }
}
