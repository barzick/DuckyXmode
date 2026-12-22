import AppKit
import DuckyCore
import SwiftUI

/// `DuckyRGB --snapshot <folder>` draws each section to a PNG and quits (interface check, no permission needed).
enum Snapshot {
    static var folder: String? {
        let arguments = CommandLine.arguments
        guard let index = arguments.firstIndex(of: "--snapshot"), index + 1 < arguments.count else { return nil }
        return arguments[index + 1]
    }

    @MainActor static func run(into folder: String) {
        let model = AppModel.shared
        let views: [(String, AnyView)] = [
            ("alertes", AnyView(AlertsView())), ("musique", AnyView(MusicView())), ("repos", AnyView(IdleView())),
            ("connexions", AnyView(ConnectionsView())),
            ("style", AnyView(StyleEditor(style: .constant(AlertStyle(pattern: .blink, color: RGB(255, 80, 10)))).padding())),
            ("editeur", AnyView(EditorView())),
        ]
        for (name, view) in views {
            let host = NSHostingView(rootView: view
                .environment(model.controller).environment(model.presets).environment(model.audio)
                .environment(model.agents).environment(model.alerts).environment(model.idle).environment(model.sources))
            let window = NSWindow(contentRect: NSRect(x: -5000, y: -5000, width: 800, height: 700), styleMask: [.titled], backing: .buffered, defer: false)
            window.contentView = host
            window.orderBack(nil)
            RunLoop.main.run(until: Date().addingTimeInterval(1))
            if let image = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
                host.cacheDisplay(in: host.bounds, to: image)
                try? image.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: folder).appendingPathComponent("\(name).png"))
            }
            window.orderOut(nil)
        }
        exit(0)
    }
}
