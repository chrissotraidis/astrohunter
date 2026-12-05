import SwiftUI

// AstroHunter's own pictures: line drawings of the search, the sign that the agent is at work, and the small
// drawings shown where there is nothing yet. All of it is drawn here; none of it is an image file.

/// AstroHunter's own icons, drawn as lines. Each is centred on its grid, so it sits in the middle of a tile or dial.
enum SkyIcon: String, CaseIterable {
    /// The agent at work, and the search as a whole: a planet crossing its star, with the dip it makes below.
    case transit
    /// A light curve: flat, with one dip.
    case curve

    /// The name to use wherever an icon is given as text, beside system symbol names.
    var name: String { "sky." + rawValue }

    init?(name: String) {
        guard name.hasPrefix("sky.") else { return nil }
        self.init(rawValue: String(name.dropFirst(4)))
    }
}

/// One drawing as lines on a 24-point grid, scaled to the space it is given and meant to be stroked. Every drawing's
/// lines span the same box, 3.5 to 20.5 each way, so all of them sit at the optical centre.
struct SkyShape: Shape {
    let icon: SkyIcon
    /// The solid parts, filled even-odd so a shape inside another is cut out of it, rather than the lines.
    var solid = false

    func path(in rect: CGRect) -> Path {
        var p = Path()
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
        /// A line from 3.5 to 20.5 across, flat at y, with a smooth dip of depth centred on 12.
        func dip(at y: CGFloat, depth: CGFloat) {
            p.move(to: pt(3.5, y)); p.addLine(to: pt(7.6, y))
            p.addCurve(to: pt(12, y + depth), control1: pt(9.4, y), control2: pt(10.2, y + depth))
            p.addCurve(to: pt(16.4, y), control1: pt(13.8, y + depth), control2: pt(14.6, y))
            p.addLine(to: pt(20.5, y))
        }
        switch icon {
        case .transit:
            // The star, solid, with the planet crossing its lower half cut out of it, centred so the drawing balances; the dip the planet makes below.
            if solid {
                p.addEllipse(in: CGRect(x: 7.0, y: 3.5, width: 10, height: 10))
                p.addEllipse(in: CGRect(x: 10.2, y: 8.2, width: 3.6, height: 3.6))
            } else {
                dip(at: 17.3, depth: 3.2)
            }
        case .curve:
            if !solid { dip(at: 8.5, depth: 7) }
        }
        let scale = min(rect.width, rect.height) / 24
        return p.applying(CGAffineTransform(translationX: rect.midX - 12 * scale, y: rect.midY - 12 * scale).scaledBy(x: scale, y: scale))
    }
}

/// An icon by name: one of AstroHunter's drawings ("sky.transit") or a system symbol. Size is a type size, as for a font,
/// and the colour is whatever the text around it uses.
struct Glyph: View {
    let name: String
    var size: CGFloat = 13
    var weight: Font.Weight = .regular

    var body: some View {
        if let icon = SkyIcon(name: name) {
            ZStack {
                SkyShape(icon: icon, solid: true).fill(style: FillStyle(eoFill: true))
                SkyShape(icon: icon)
                    .stroke(style: StrokeStyle(lineWidth: max(1, size * (weight == .regular ? 0.085 : 0.1)), lineCap: .round, lineJoin: .round))
            }
            .frame(width: size * 1.3, height: size * 1.3)
                .accessibilityHidden(true)
        } else {
            Image(systemName: name).font(.system(size: size, weight: weight))
        }
    }
}

/// A label whose icon may be a system symbol or one of the drawings above.
extension Label where Title == Text, Icon == Glyph {
    /// A label whose icon may be one of AstroHunter's drawings as well as a system symbol.
    init(_ title: String, glyph: String, size: CGFloat = 12) {
        self.init { Text(title) } icon: { Glyph(name: glyph, size: size * Theme.scale) }
    }
}

/// The geometry of one transit, shared by the working indicator and the mark beside the app's name, so the dip drawn
/// is the light a real planet of that size would block.
enum Transit {
    /// The planet's radius as a share of the star's.
    static let planetShare = 0.38
    /// Where the planet is, in units where -1 is about to touch the star and 1 has just left it, for a phase from 0 to
    /// 1. It moves at a steady speed, as planets do, from well before the star to well after it, so the light curve has
    /// flat stretches either side of the dip. 0.5 is mid-transit.
    static func offset(_ phase: Double) -> Double { -2.2 + 4.4 * phase }
    /// The planet's opacity: it fades in and out just off the disc, so the loop never jumps.
    static func presence(_ offset: Double) -> Double { max(0, min(1, (1.3 - abs(offset)) / 0.25)) }

    /// The share of the most light the planet can block that it blocks at an offset: the overlap of two discs, exact.
    static func blocked(_ offset: Double) -> Double {
        let big = 1.0, small = planetShare
        let d = abs(offset) * (big + small)
        if d >= big + small { return 0 }
        if d <= big - small { return 1 }
        let a = small * small * acos((d * d + small * small - big * big) / (2 * d * small))
        let b = big * big * acos((d * d + big * big - small * small) / (2 * d * big))
        let c = 0.5 * sqrt((-d + small + big) * (d + small - big) * (d - small + big) * (d + small + big))
        return (a + b - c) / (Double.pi * small * small)
    }

    /// The star with its glow, and the planet in front of it cut out of the drawing, so it reads on any background.
    static func drawStar(_ context: GraphicsContext, at star: CGPoint, radius: CGFloat, offset: Double) {
        let planetRadius = radius * planetShare
        let planetX = star.x + CGFloat(offset) * (radius + planetRadius)
        let glow = CGRect(x: star.x - radius * 1.7, y: star.y - radius * 1.7, width: radius * 3.4, height: radius * 3.4)
        context.fill(Path(ellipseIn: glow), with: .radialGradient(Gradient(colors: [Theme.amber.opacity(0.3), .clear]),
                                                                     center: star, startRadius: radius * 0.6, endRadius: radius * 1.7))
        context.drawLayer { layer in
            let disc = CGRect(x: star.x - radius, y: star.y - radius, width: radius * 2, height: radius * 2)
            layer.fill(Path(ellipseIn: disc), with: .radialGradient(Gradient(colors: [Color(red: 1, green: 0.95, blue: 0.82), Color(red: 1, green: 0.78, blue: 0.45)]),
                                                                    center: star, startRadius: 0, endRadius: radius))
            layer.blendMode = .destinationOut
            layer.opacity = presence(offset)
            layer.fill(Path(ellipseIn: CGRect(x: planetX - planetRadius, y: star.y + radius * 0.22 - planetRadius,
                                              width: planetRadius * 2, height: planetRadius * 2)), with: .color(.black))
        }
    }
}

/// The sign that the agent is at work, in place of the system spinner everywhere: a planet crosses its star, and the
/// light curve beside it is drawn as it happens, dipping by exactly the light the planet blocks. With Reduce Motion on
/// it holds at mid-transit.
struct TransitIndicator: View {
    /// Its height in points. It is a little under two and a half times as wide.
    var size: CGFloat = 16
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let period = 2.2

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 60, paused: reduceMotion)) { timeline in
            let now = timeline.date.timeIntervalSinceReferenceDate
            let phase = reduceMotion ? 0.5 : now.truncatingRemainder(dividingBy: Self.period) / Self.period
            Canvas { context, area in Self.draw(context, area, phase: phase, still: reduceMotion) }
        }
        .frame(width: size * 2.4, height: size)
        .accessibilityElement()
        .accessibilityLabel("Working")
    }

    /// One frame: the star on the left; on the right the light curve so far, bright up to the present and faint ahead.
    static func draw(_ context: GraphicsContext, _ area: CGSize, phase: Double, still: Bool) {
        let w = area.width, h = area.height
        let radius = h * 0.34, star = CGPoint(x: radius * 1.2, y: h * 0.5)
        Transit.drawStar(context, at: star, radius: radius, offset: Transit.offset(phase))
        let left = star.x + radius * 1.9, right = w - h * 0.1, level = h * 0.38, depth = h * 0.3
        func point(_ t: Double) -> CGPoint {
            CGPoint(x: left + (right - left) * t, y: level + depth * Transit.blocked(Transit.offset(t)))
        }
        let steps = 40
        var whole = Path(), drawn = Path()
        for i in 0...steps {
            let t = Double(i) / Double(steps)
            i == 0 ? whole.move(to: point(t)) : whole.addLine(to: point(t))
        }
        let now = min(phase, 1)
        for i in 0...steps {
            let t = now * Double(i) / Double(steps)
            i == 0 ? drawn.move(to: point(t)) : drawn.addLine(to: point(t))
        }
        let line = StrokeStyle(lineWidth: max(1, h * 0.1), lineCap: .round, lineJoin: .round)
        context.stroke(whole, with: .color(Theme.amber.opacity(0.22)), style: line)
        context.stroke(drawn, with: .color(Theme.amber), style: line)
        let dot = point(now), r = h * 0.09
        context.fill(Path(ellipseIn: CGRect(x: dot.x - r, y: dot.y - r, width: r * 2, height: r * 2)), with: .color(Theme.text))
    }
}

/// The drawing at the head of a place with nothing in it yet, large, on a soft round.
struct EmptyDrawing: View {
    let name: String
    var size: CGFloat = 64

    var body: some View {
        Glyph(name: name, size: size * 0.5)
            .foregroundStyle(Theme.tan)
            .frame(width: size, height: size)
            .background(Circle().fill(Theme.ink.opacity(0.05)))
            .overlay(Circle().strokeBorder(Theme.ink.opacity(0.09)))
    }
}

/// A place in a list with nothing in it yet: a small drawing and one line of words.
struct EmptyLine: View {
    let icon: String
    let text: String

    var body: some View {
        HStack(spacing: 10) {
            EmptyDrawing(name: icon, size: 34)
            Text(text).font(.system(size: 13 * Theme.scale)).foregroundStyle(Theme.faint).fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 6)
    }
}

