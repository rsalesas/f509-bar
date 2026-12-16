import F509Kit
import SwiftUI

@main
struct F509BarApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate

    var body: some Scene {
        MenuBarExtra {
            PanelView(monitor: delegate.monitor)
                .onAppear { delegate.monitor.isPanelOpen = true }
                .onDisappear { delegate.monitor.isPanelOpen = false }
        } label: {
            MenuBarLabel(monitor: delegate.monitor)
        }
        .menuBarExtraStyle(.window)
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let monitor = Monitor()
    func applicationDidFinishLaunching(_ n: Notification) { monitor.start(); Updates.shared.launched() }
    /// Signing out frees the router's only session for its web page.
    func applicationShouldTerminate(_ app: NSApplication) -> NSApplication.TerminateReply {
        Task {
            await withTaskGroup(of: Void.self) { g in
                g.addTask { await self.monitor.stop() }
                g.addTask { try? await Task.sleep(for: .seconds(2)) }
                await g.next(); g.cancelAll()
            }
            app.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }
}

struct MenuBarLabel: View {
    let monitor: Monitor
    var body: some View {
        if monitor.phase == .online, let s = monitor.snapshot {
            if s.link == .connected {
                Image(systemName: "cellularbars", variableValue: Double(s.bars ?? 0) / 4)
            } else {
                Image(systemName: "antenna.radiowaves.left.and.right.slash")
            }
            if let p = s.battery?.percent { Text("\(p)%") }
        } else {
            Image(systemName: "antenna.radiowaves.left.and.right.slash")
        }
    }
}
