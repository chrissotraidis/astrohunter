import XCTest
import SwiftUI
@testable import AstroHunter

/// Draws the working indicator and the sidebar mark at a few moments, for a person to look at.
@MainActor final class RenderIndicatorTests: XCTestCase {
    func testDrawFrames() throws {
        guard let out = ProcessInfo.processInfo.environment["RENDER_OUT"] else { throw XCTSkip("Set RENDER_OUT to draw the frames.") }
        let frames = HStack(spacing: 16) {
            ForEach([0.15, 0.35, 0.5, 0.65, 0.85], id: \.self) { phase in
                Canvas { context, area in TransitIndicator.draw(context, area, phase: phase, still: false) }.frame(width: 29, height: 16)
            }
            TransitMark().frame(width: 30, height: 22)
        }
        .padding(10).background(Theme.bg)
        let renderer = ImageRenderer(content: frames)
        renderer.scale = 6
        let image = try XCTUnwrap(renderer.nsImage?.tiffRepresentation)
        try XCTUnwrap(NSBitmapImageRep(data: image)?.representation(using: .png, properties: [:])).write(to: URL(fileURLWithPath: out))
    }
}
