import AppKit
import SwiftUI
import XCTest
@testable import F509Bar

@MainActor @Observable private final class Rows { var count = 12 }

private struct Sample: View {
    let rows: Rows
    var body: some View {
        VStack(spacing: 0) { ForEach(0..<rows.count, id: \.self) { _ in Color.clear.frame(height: 20) } }
            .frame(width: 320).fitsWindowHeight()
    }
}

@MainActor final class FitWindowTests: XCTestCase {
    /// The window never sizes itself here, as when `MenuBarExtra` leaves its panel too tall.
    func testWindowFollowsContentAndKeepsItsTopEdge() async throws {
        let rows = Rows()
        let host = NSHostingView(rootView: Sample(rows: rows)); host.sizingOptions = []
        let w = NSWindow(contentRect: NSRect(x: 100, y: 100, width: 320, height: 383), styleMask: .borderless, backing: .buffered, defer: false)
        w.isReleasedWhenClosed = false
        w.contentView = host
        w.alphaValue = 0; w.orderFrontRegardless(); defer { w.close() }
        let top = w.frame.maxY
        for (count, height) in [(12, 240.0), (4, 80), (18, 360)] {
            rows.count = count
            for _ in 0..<40 where w.frame.height != height { try await Task.sleep(for: .milliseconds(50)) }
            XCTAssertEqual(w.frame.height, height); XCTAssertEqual(w.frame.maxY, top)
        }
        // Left tall by something else, then shown again.
        w.setFrame(NSRect(x: 100, y: top - 383, width: 320, height: 383), display: false)
        NotificationCenter.default.post(name: NSWindow.didBecomeKeyNotification, object: w)
        for _ in 0..<40 where w.frame.height != 360 { try await Task.sleep(for: .milliseconds(50)) }
        XCTAssertEqual(w.frame.height, 360); XCTAssertEqual(w.frame.maxY, top)
    }
}
