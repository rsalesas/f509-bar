import AppKit
import UpdateKit
import UpdateKitUI

/// In-app updates. Deliberately knows nothing about the router: no F509Kit import, so neither the
/// password nor anything read from the router can reach an update request.
@MainActor
final class Updates {
    static let shared = Updates()

    static let bundleIdentifier = "com.salesas.f509bar"
    static let configuration = UpdaterConfiguration(
        // No space: UpdateKit writes this name into the User-Agent.
        appName: "F509Bar", bundleIdentifier: bundleIdentifier, teamIdentifier: "42SSLNY3WS",
        manifestURL: URL(string: "https://dl.salesas.com/f509-bar/latest/appcast.json")!,
        // App version, macOS version and "first check today/this week/this month". No identifier.
        userAgent: .app(firstCheckMarks: true))

    /// A copy run from a build folder by `swift run` or tests never checks.
    static var applicable: Bool {
        Bundle.main.bundlePath.hasSuffix(".app") && Bundle.main.bundleIdentifier == bundleIdentifier
    }

    let checker = UpdateChecker(configuration: Updates.configuration)
    private var timer: Timer?

    /// At most once a day, unless turned off. The app stays open, so look again as days pass.
    func launched() {
        guard Self.applicable else { return }
        AppUpdater.sweepStaleStaging()
        Task { await checker.checkIfDue() }
        timer = Timer.scheduledTimer(withTimeInterval: 3600, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { _ = Task { await self?.checker.checkIfDue() } }
        }
    }

    /// The person asked, so every outcome gets an answer. Nothing installs without their say.
    func checkNow() {
        guard Self.applicable else { return }
        Task {
            await checker.check()
            NSApp.activate()
            UpdateAlert.present(for: checker)
        }
    }
}
