import SwiftUI

extension View {
    /// Keeps the menu bar panel's window as tall as its content.
    /// `MenuBarExtra` can leave the window at an earlier, taller size, with the content floating in the middle.
    func fitsWindowHeight() -> some View { modifier(FitWindowHeight()) }
}

private struct FitWindowHeight: ViewModifier {
    @State private var height: CGFloat = 0
    func body(content: Content) -> some View {
        content
            .fixedSize(horizontal: false, vertical: true)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
            .background(WindowFitter(height: height))
    }
}

private struct WindowFitter: NSViewRepresentable {
    let height: CGFloat
    func makeNSView(context: Context) -> FitterView { FitterView() }
    func updateNSView(_ v: FitterView, context: Context) { v.height = height }
}

final class FitterView: NSView {
    var height: CGFloat = 0 { didSet { if height != oldValue { fitSoon() } } }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        NotificationCenter.default.removeObserver(self)
        guard let window else { return }
        // The panel can also be shown again at a stale size.
        for n in [NSWindow.didBecomeKeyNotification, NSWindow.didChangeOcclusionStateNotification] {
            NotificationCenter.default.addObserver(self, selector: #selector(fitSoon), name: n, object: window)
        }
        fitSoon()
    }

    /// Waits for the current layout pass, which must not resize its own window.
    @objc private func fitSoon() { DispatchQueue.main.async { [weak self] in self?.fit() } }

    private func fit() {
        guard let window, height > 0 else { return }
        var f = window.frame
        let wanted = window.frameRect(forContentRect: NSRect(x: 0, y: 0, width: f.width, height: height.rounded(.up))).height
        guard abs(f.height - wanted) >= 1 else { return }
        f.origin.y = f.maxY - wanted  // The top edge stays under the menu bar.
        f.size.height = wanted
        window.setFrame(f, display: true)
        window.invalidateShadow()
    }
}
