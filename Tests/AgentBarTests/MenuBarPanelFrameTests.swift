import AppKit
import SwiftUI
import XCTest
@testable import AgentBar

final class MenuBarPanelFrameTests: XCTestCase {
    @MainActor
    func testPanelAnchorsBelowStatusItemAndStaysOnScreen() {
        let screen = NSRect(x: 0, y: 0, width: 1440, height: 900)
        let anchor = NSRect(x: 1280, y: 878, width: 80, height: 22)
        let frame = MenuBarPanel.frame(for: NSSize(width: 420, height: 360), below: anchor, in: screen)

        XCTAssertEqual(frame.width, 420)
        XCTAssertEqual(frame.height, 360)
        XCTAssertEqual(frame.maxY, 872, accuracy: 0.1)
        XCTAssertEqual(frame.maxX, 1434, accuracy: 0.1)
        XCTAssertGreaterThanOrEqual(frame.minX, 6)
    }

    @MainActor
    func testUsageRevealKeepsTopFixedWhenReversingAndHittingScreenLimit() {
        let screen = NSRect(x: -1440, y: 78, width: 1440, height: 972)
        let anchor = NSRect(x: -680, y: 1050, width: 80, height: 30)
        let heights: [CGFloat] = [427, 524, 680, 515, 860, 940, 1024, 512, 427]
        let frames = heights.map { height in
            MenuBarPanel.frame(for: NSSize(width: 420, height: height), below: anchor, in: screen)
        }

        XCTAssertEqual(frames.map(\.height), [427, 524, 680, 515, 860, 892, 892, 512, 427])
        XCTAssertEqual(frames.first, frames.last)
        for frame in frames {
            XCTAssertEqual(frame.maxY, anchor.minY - 6)
            XCTAssertEqual(frame.midX, anchor.midX)
            XCTAssertTrue(screen.contains(frame))
        }
    }

    @MainActor
    func testUsageRevealReportsIntermediateHeightWithoutCompressingContent() {
        for height: CGFloat in [0, 124, 439, 210, 0] {
            let view = NSHostingView(rootView:
                VStack(spacing: 0) {
                    Color.clear.frame(height: 392)
                    Color.clear.frame(height: 439)
                        .modifier(MenuBarPanelView.UsageReveal(animatableData: height))
                    Color.clear.frame(height: 35)
                }
                .frame(width: 420)
            )
            XCTAssertEqual(view.fittingSize, NSSize(width: 420, height: 427 + height))
        }
    }

    @MainActor
    func testOutsideClickDismissesAndStatusItemClickIsSeparate() {
        let panel = NSRect(x: 100, y: 400, width: 420, height: 360)
        let statusItem = NSRect(x: 900, y: 878, width: 80, height: 22)
        let child = NSRect(x: 140, y: 360, width: 220, height: 180)

        XCTAssertEqual(
            MenuBarPanel.dismissAction(at: NSPoint(x: 200, y: 600), panelFrame: panel, statusItemRect: statusItem, childFrames: []),
            .ignore
        )
        XCTAssertEqual(
            MenuBarPanel.dismissAction(at: NSPoint(x: 20, y: 20), panelFrame: panel, statusItemRect: statusItem, childFrames: []),
            .outside
        )
        XCTAssertEqual(
            MenuBarPanel.dismissAction(at: NSPoint(x: 920, y: 888), panelFrame: panel, statusItemRect: statusItem, childFrames: [child]),
            .statusItem
        )
        XCTAssertEqual(
            MenuBarPanel.dismissAction(at: NSPoint(x: 180, y: 370), panelFrame: panel, statusItemRect: statusItem, childFrames: [child]),
            .ignore
        )
    }

    @MainActor
    func testDismissUsesEventLocationRatherThanAnotherCursor() {
        let event = NSEvent.mouseEvent(
            with: .leftMouseDown,
            location: NSPoint(x: 12, y: 34),
            modifierFlags: [],
            timestamp: 0,
            windowNumber: 0,
            context: nil,
            eventNumber: 1,
            clickCount: 1,
            pressure: 1
        )
        XCTAssertNotNil(event)
        guard let event else { return }
        XCTAssertTrue(MenuBarPanel.isDismissTrigger(event))
        XCTAssertEqual(MenuBarPanel.screenPoint(of: event), NSPoint(x: 12, y: 34))
    }
}
