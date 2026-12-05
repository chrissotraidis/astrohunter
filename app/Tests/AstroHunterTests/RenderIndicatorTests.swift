import XCTest
import SwiftUI
@testable import AstroHunter

/// Draws the working indicator and the sidebar mark at a few moments, for a person to look at.
@MainActor final class RenderIndicatorTests: XCTestCase {
    func testDrawFrames() throws {
        guard let out = ProcessInfo.processInfo.environment["RENDER_OUT"] else { throw XCTSkip("Set RENDER_OUT to draw the frames.") }
        let frames = HStack(spacing: 16) {
            ForEach([0.05, 0.22, 0.4, 0.58, 0.75], id: \.self) { phase in
                Canvas { context, area in TransitIndicator.draw(context, area, phase: phase, still: false) }.frame(width: 38, height: 16)
            }
            TransitMark().frame(width: 30, height: 22)
            IconTile(name: "sky.transit", size: 34)
            UsageDial(left: 2)
            UsageDial(left: 60)
            // A guide: the tile's centre lines, to see the drawing sits on them.
            IconTile(name: "sky.transit", size: 34).overlay(Rectangle().fill(.red).frame(width: 0.5)).overlay(Rectangle().fill(.red).frame(height: 0.5))
        }
        .padding(10).background(Theme.bg)
        let renderer = ImageRenderer(content: frames)
        renderer.scale = 6
        let image = try XCTUnwrap(renderer.nsImage?.tiffRepresentation)
        try XCTUnwrap(NSBitmapImageRep(data: image)?.representation(using: .png, properties: [:])).write(to: URL(fileURLWithPath: out))
    }
}
