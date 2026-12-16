import AppKit
import SwiftUI
import XCTest
@testable import F509Bar
@testable import F509Kit

private final class Store: CredentialStore, @unchecked Sendable {
    func password() -> String? { nil }
    func save(_ p: String) throws {}
    func clear() {}
}

/// Draws the panel to PNGs in $F509_RENDER so the layout can be looked at.
@MainActor final class PanelRenderTests: XCTestCase {
    func testRender() async throws {
        let env = ProcessInfo.processInfo.environment
        guard let dir = env["F509_RENDER"], env["F509_MOCK"] != nil else { throw XCTSkip("set F509_RENDER") }
        let name = "F509Test-render"
        defer { UserDefaults.standard.removePersistentDomain(forName: name) }
        let m = Monitor(credentials: Store(), defaults: UserDefaults(suiteName: name)!, candidates: { ["127.0.0.1:18443"] })
        await m.tick(); try draw(m, "\(dir)/signin.png")
        await m.signIn("test-password"); XCTAssertEqual(m.phase, .online); try draw(m, "\(dir)/online.png")
    }
    private func draw(_ m: Monitor, _ path: String) throws {
        let v = NSHostingView(rootView: PanelView(monitor: m).background(Color(nsColor: .windowBackgroundColor)))
        v.appearance = NSAppearance(named: .aqua)
        v.frame.size = v.fittingSize
        let w = NSWindow(contentRect: v.frame, styleMask: .borderless, backing: .buffered, defer: false)
        w.contentView = v; v.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: .now + 0.3)
        let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds)!
        v.cacheDisplay(in: v.bounds, to: rep)
        try rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
    }
}
