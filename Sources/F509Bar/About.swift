import AppKit

/// The standard About box: icon, name and version from the app's Info.plist, plus a link to the source.
@MainActor
enum About {
    static let source = URL(string: "https://github.com/rsalesas/f509-bar")!

    static var options: [NSApplication.AboutPanelOptionKey: Any] {
        let centred = NSMutableParagraphStyle()
        centred.alignment = .center
        centred.paragraphSpacing = 4
        let base: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: NSFont.smallSystemFontSize), .foregroundColor: NSColor.labelColor, .paragraphStyle: centred,
        ]
        let credits = NSMutableAttributedString(string: "Signal, battery and data for your D-Link F509.\n", attributes: base)
        credits.append(NSAttributedString(string: "Source code on GitHub", attributes: base.merging([.link: source]) { $1 }))
        // The build number is the version again, so leave it out.
        return [.credits: credits, .version: ""]
    }

    static func show() {
        // A menu bar app is never in front by itself, so the box would open behind other windows.
        NSApp.activate(ignoringOtherApps: true)
        NSApp.orderFrontStandardAboutPanel(options: options)
    }
}
