// Draws the app icon. Usage: swift tools/icon.swift OUT.icns
import AppKit
import SwiftUI

struct Icon: View {
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 186, style: .continuous)
                .fill(LinearGradient(colors: [Color(red: 0.07, green: 0.62, blue: 0.56), Color(red: 0.04, green: 0.22, blue: 0.36)],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
                .overlay(RoundedRectangle(cornerRadius: 186, style: .continuous).strokeBorder(.white.opacity(0.18), lineWidth: 4))
            HStack(alignment: .bottom, spacing: 38) {
                ForEach(0..<4) { i in
                    RoundedRectangle(cornerRadius: 30, style: .continuous)
                        .fill(.white.opacity(i == 3 ? 0.35 : 1))
                        .frame(width: 92, height: 130 + CGFloat(i) * 98)
                }
            }
        }
        .frame(width: 824, height: 824)
        .shadow(color: .black.opacity(0.3), radius: 14, y: 10)
        .frame(width: 1024, height: 1024)
    }
}

@MainActor func main() throws {
    let out = URL(fileURLWithPath: CommandLine.arguments[1])
    let set = FileManager.default.temporaryDirectory.appendingPathComponent("f509-\(UUID().uuidString).iconset")
    try FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: set) }
    for base in [16, 32, 128, 256, 512] {
        for scale in [1, 2] {
            let r = ImageRenderer(content: Icon().scaleEffect(CGFloat(base * scale) / 1024).frame(width: CGFloat(base * scale), height: CGFloat(base * scale)))
            let rep = NSBitmapImageRep(cgImage: r.cgImage!)
            try rep.representation(using: .png, properties: [:])!
                .write(to: set.appendingPathComponent("icon_\(base)x\(base)\(scale == 2 ? "@2x" : "").png"))
        }
    }
    let p = try Process.run(URL(fileURLWithPath: "/usr/bin/iconutil"), arguments: ["-c", "icns", set.path, "-o", out.path])
    p.waitUntilExit(); exit(p.terminationStatus)
}
try MainActor.assumeIsolated { try main() }
