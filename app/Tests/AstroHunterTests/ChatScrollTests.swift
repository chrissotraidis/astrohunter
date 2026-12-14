import AppKit
import SwiftUI
import XCTest
@testable import AstroHunter

final class ChatScrollTests: XCTestCase {
    func testAutoScrollFollowsWhileAtBottomWithinThreshold() {
        var state = ChatScrollState()
        // Initial viewport at bottom: content 1000, viewport 500, topOffset 500 (distance 0)
        state.updateViewport(topOffset: 500, contentHeight: 1000, viewportHeight: 500, userInitiated: false)
        XCTAssertTrue(state.shouldAutoScroll)
        XCTAssertFalse(state.showJumpToLatest)

        // Streaming chunk adds 120 pt of content before programmatic scroll fires
        state.updateViewport(topOffset: 500, contentHeight: 1120, viewportHeight: 500, userInitiated: false)
        XCTAssertTrue(state.shouldAutoScroll, "Content growth alone must not pause auto-scroll")
        XCTAssertTrue(state.onContentStreamed())

        // Programmatic scroll lands within 40 pt of bottom
        state.updateViewport(topOffset: 600, contentHeight: 1120, viewportHeight: 500, userInitiated: false)
        XCTAssertTrue(state.shouldAutoScroll)
        XCTAssertFalse(state.isProgrammaticScroll)
    }

    func testScrollingUpPausesImmediatelyAndStaysStableAsContentGrows() {
        var state = ChatScrollState()
        state.updateViewport(topOffset: 500, contentHeight: 1000, viewportHeight: 500, userInitiated: false)
        XCTAssertTrue(state.shouldAutoScroll)

        // User scrolls up 15 pt (even within 40 pt threshold, upward scroll must pause immediately)
        state.updateViewport(topOffset: 485, contentHeight: 1000, viewportHeight: 500, userInitiated: true)
        XCTAssertFalse(state.shouldAutoScroll)
        XCTAssertTrue(state.showJumpToLatest)

        // Streaming chunks arrive while paused: onContentStreamed must refuse auto-scroll
        state.updateViewport(topOffset: 485, contentHeight: 1250, viewportHeight: 500, userInitiated: false)
        XCTAssertFalse(state.onContentStreamed())
        XCTAssertTrue(state.showJumpToLatest)
        XCTAssertEqual(state.lastTopOffset, 485)
    }

    func testScrollingUpInterruptsInFlightProgrammaticScroll() {
        var state = ChatScrollState()
        state.updateViewport(topOffset: 500, contentHeight: 1000, viewportHeight: 500, userInitiated: false)
        XCTAssertTrue(state.onContentStreamed())
        XCTAssertTrue(state.isProgrammaticScroll)

        // User scrolls up while a programmatic scroll was in flight
        state.updateViewport(topOffset: 420, contentHeight: 1080, viewportHeight: 500, userInitiated: true)
        XCTAssertFalse(state.shouldAutoScroll)
        XCTAssertTrue(state.showJumpToLatest)
        XCTAssertFalse(state.isProgrammaticScroll)
    }

    func testScrollingBackWithin40PxResumesAutoScroll() {
        var state = ChatScrollState()
        state.updateViewport(topOffset: 500, contentHeight: 1000, viewportHeight: 500, userInitiated: false)
        // Scroll up to 200 (distance 300)
        state.updateViewport(topOffset: 200, contentHeight: 1000, viewportHeight: 500, userInitiated: true)
        XCTAssertTrue(state.isPaused)

        // Scroll partway down to 440 (distance 60 > 40): remains paused
        state.updateViewport(topOffset: 440, contentHeight: 1000, viewportHeight: 500, userInitiated: true)
        XCTAssertTrue(state.isPaused)

        // Scroll down to 465 (distance 35 <= 40): resumes auto-scroll
        state.updateViewport(topOffset: 465, contentHeight: 1000, viewportHeight: 500, userInitiated: true)
        XCTAssertFalse(state.isPaused)
        XCTAssertFalse(state.showJumpToLatest)
        XCTAssertTrue(state.onContentStreamed())
    }

    func testJumpToLatestResumesAutoScroll() {
        var state = ChatScrollState()
        state.updateViewport(topOffset: 500, contentHeight: 1000, viewportHeight: 500, userInitiated: false)
        state.updateViewport(topOffset: 100, contentHeight: 1000, viewportHeight: 500, userInitiated: true)
        XCTAssertTrue(state.showJumpToLatest)

        state.jumpToLatest()
        XCTAssertTrue(state.shouldAutoScroll)
        XCTAssertFalse(state.showJumpToLatest)
        XCTAssertTrue(state.isProgrammaticScroll)
    }

    @MainActor
    func testAppKitScrollViewKeepsReadingPositionStableWhilePaused() {
        final class FlippedDocView: NSView {
            override var isFlipped: Bool { true }
        }

        let scrollView = NSScrollView(frame: NSRect(x: 0, y: 0, width: 400, height: 300))
        let docView = FlippedDocView(frame: NSRect(x: 0, y: 0, width: 400, height: 1000))
        scrollView.documentView = docView
        scrollView.contentView.setBoundsOrigin(NSPoint(x: 0, y: 700))
        scrollView.reflectScrolledClipView(scrollView.contentView)

        let controller = ChatScrollController()
        controller.attach(to: scrollView)
        XCTAssertTrue(controller.state.shouldAutoScroll)

        // Simulate user scrolling up (wheel / trackpad / keyboard / scrollbar drag all update bounds origin)
        scrollView.contentView.setBoundsOrigin(NSPoint(x: 0, y: 320))
        scrollView.reflectScrolledClipView(scrollView.contentView)
        controller.handleBoundsChange()
        XCTAssertFalse(controller.state.shouldAutoScroll)
        XCTAssertTrue(controller.state.showJumpToLatest)

        // Simulate new streaming output growing the document from 1000 -> 1400 pt
        docView.frame = NSRect(x: 0, y: 0, width: 400, height: 1400)
        controller.handleDocumentFrameChange()

        // Viewport must remain paused and pinned at y = 320 (not yanked to bottom)
        XCTAssertTrue(controller.state.isPaused)
        XCTAssertEqual(scrollView.documentVisibleRect.minY, 320, accuracy: 0.5)

        // Jump back to bottom
        controller.state.jumpToLatest()
        controller.scrollToBottomNow()
        XCTAssertFalse(controller.state.isPaused)
        XCTAssertEqual(scrollView.documentVisibleRect.minY, 1100, accuracy: 0.5)
    }

    @MainActor
    func testNonFlippedScrollViewKeepsReadingPositionStableWhilePaused() {
        final class NonFlippedDocView: NSView {
            override var isFlipped: Bool { false }
        }

        let scrollView = NSScrollView(frame: NSRect(x: 0, y: 0, width: 400, height: 300))
        let docView = NonFlippedDocView(frame: NSRect(x: 0, y: 0, width: 400, height: 1000))
        scrollView.documentView = docView
        // Bottom in non-flipped coordinates is minY == 0 (topOffset == 700)
        scrollView.contentView.setBoundsOrigin(NSPoint(x: 0, y: 0))
        scrollView.reflectScrolledClipView(scrollView.contentView)

        let controller = ChatScrollController()
        controller.attach(to: scrollView)
        XCTAssertTrue(controller.state.shouldAutoScroll)

        // Scroll up toward top: minY increases to 300 -> topOffset = 1000 - (300 + 300) = 400
        scrollView.contentView.setBoundsOrigin(NSPoint(x: 0, y: 300))
        scrollView.reflectScrolledClipView(scrollView.contentView)
        controller.handleBoundsChange()
        XCTAssertTrue(controller.state.isPaused)
        XCTAssertEqual(controller.state.lastTopOffset, 400, accuracy: 0.5)

        // Document grows at bottom from 1000 -> 1400; topOffset must remain 400 (minY becomes 700)
        docView.frame = NSRect(x: 0, y: 0, width: 400, height: 1400)
        controller.handleDocumentFrameChange()
        XCTAssertTrue(controller.state.isPaused)
        XCTAssertEqual(scrollView.documentVisibleRect.minY, 700, accuracy: 0.5)
    }

    func testResetForThreadClearsPausedState() {
        var state = ChatScrollState()
        state.updateViewport(topOffset: 500, contentHeight: 1000, viewportHeight: 500, userInitiated: false)
        state.updateViewport(topOffset: 100, contentHeight: 1000, viewportHeight: 500, userInitiated: true)
        XCTAssertTrue(state.isPaused)
        state.resetForThread()
        XCTAssertFalse(state.isPaused)
        XCTAssertTrue(state.shouldAutoScroll)
    }

    @MainActor
    func testHostedChatViewAttachesScrollObserverAndStaysUpWhileStreaming() throws {
        let app = AppState(startEngine: false)
        let chat = app.chat
        chat.active = "scroll-test-thread"
        chat.running = true
        chat.items = (0..<18).map { i in
            ChatItem(id: "m-\(i)", kind: i % 2 == 0 ? .user : .agent,
                     text: "Message \(i)\n" + String(repeating: "Detailed photometry line for scroll test.\n", count: 4))
        }

        let host = NSHostingView(
            rootView: ChatView()
                .environmentObject(app)
                .environmentObject(app.engine)
                .environmentObject(app.claude)
                .environmentObject(app.store)
                .environmentObject(chat)
                .frame(width: 720, height: 420)
        )
        let window = NSWindow(
            contentRect: NSRect(x: -2000, y: -2000, width: 720, height: 420),
            styleMask: [.titled],
            backing: .buffered,
            defer: false
        )
        window.contentView = host
        window.layoutIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.15))

        func findScrollView(in view: NSView) -> NSScrollView? {
            if let sv = view as? NSScrollView, sv.documentView != nil { return sv }
            for sub in view.subviews {
                if let found = findScrollView(in: sub) { return found }
            }
            return nil
        }

        let scrollView = try XCTUnwrap(findScrollView(in: host), "ChatView must host a real NSScrollView")
        let docHeight = scrollView.documentView?.bounds.height ?? 0
        let isFlipped = scrollView.documentView?.isFlipped ?? true
        let initialY = scrollView.documentVisibleRect.minY
        let postsBounds = scrollView.contentView.postsBoundsChangedNotifications
        XCTAssertGreaterThan(docHeight, scrollView.documentVisibleRect.height, "Fixture chat must overflow viewport")

        // Scroll away from bottom (toward top), respecting the documentView's coordinate system.
        let targetY: CGFloat = isFlipped ? 120 : max(0, docHeight - scrollView.documentVisibleRect.height - 120)
        scrollView.contentView.scroll(to: NSPoint(x: 0, y: targetY))
        scrollView.reflectScrolledClipView(scrollView.contentView)
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))

        let midY = scrollView.documentVisibleRect.minY
        // Stream several new chunks into the last agent message
        for chunk in 1...4 {
            chat.items[chat.items.count - 1].text += "\nStreamed chunk \(chunk): " + String(repeating: "transit check ", count: 12)
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        }

        // Scroll position must remain near targetY instead of being forced to the bottom
        let afterY = scrollView.documentVisibleRect.minY
        let afterDoc = scrollView.documentView?.bounds.height ?? 0
        let afterTopOffset = isFlipped ? afterY : max(0, afterDoc - (afterY + scrollView.documentVisibleRect.height))
        let expectedTopOffset = isFlipped ? targetY : max(0, docHeight - (targetY + scrollView.documentVisibleRect.height))
        XCTAssertEqual(
            afterTopOffset,
            expectedTopOffset,
            accuracy: 30,
            "postsBounds=\(postsBounds) isFlipped=\(isFlipped) initialY=\(initialY) targetY=\(targetY) midY=\(midY) afterY=\(afterY) doc=\(docHeight)->\(afterDoc)"
        )
    }
}
