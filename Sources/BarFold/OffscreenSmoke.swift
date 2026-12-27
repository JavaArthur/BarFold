import AppKit
import SwiftUI
import BarFoldCore

/// Renders the actual views without creating status items or ordering any window on screen.
@MainActor enum OffscreenSmoke {
    static func run(directory: URL) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let model = AppModel(configURL: directory.appendingPathComponent("config.json"), testMode: true, offscreen: true)
        model.preferences.hoverToExpand = true
        model.preferences.launchCollapsed = true
        model.preferences.autoCollapseSeconds = 1

        let fixtures: [(String, String, ItemSection)] = [
            ("同步与备份 · 正在检查所有文件夹的最新更改", "icloud", .hidden),
            ("声音输出", "speaker.wave.2", .visible),
            ("后台助手", "gearshape", .alwaysHidden)
        ]
        for small in [false, true] {
            let settings = small ? NSSize(width: 580, height: 510) : NSSize(width: 704, height: 600)
            let palette = small ? NSSize(width: 560, height: 360) : NSSize(width: 640, height: 490)
            for dark in [false, true] {
                @MainActor func preview<V: View>(_ name: String, _ view: V, _ size: NSSize) throws {
                    let filename = "\(name)-\(small ? "small" : "default")-\(dark ? "dark" : "light").png"
                    try autoreleasepool {
                        try render(view, size: size, dark: dark, to: directory.appendingPathComponent(filename))
                    }
                    print("PASS \(filename)")
                }
                model.preferences.alwaysHiddenEnabled = small
                model.preferences.setupCompleted = false
                model.mode = .expanded
                model.items = []
                model.accessibilityGranted = false
                model.postEventGranted = false
                try preview("access", SettingsView(model: model, initialPage: .icons), settings)
                try preview("general", SettingsView(model: model, initialPage: .general), settings)
                model.preferences.setupCompleted = true
                model.mode = .manual
                try preview("manual", SettingsView(model: model, initialPage: .general), settings)
                for second in [0, 2, 4, 6, 7, 9] {
                    let demo = ArrangementExample(permanent: small, time: Double(second), playing: true, hover: true)
                        .background(Color(nsColor: .windowBackgroundColor))
                    try preview("demo-\(second)", demo, NSSize(width: 460, height: 102))
                }
                model.mode = .expanded
                try preview("controls", SettingsView(model: model, initialPage: .controls), settings)
                try preview("permissions", SettingsView(model: model, initialPage: .permissions), settings)
                try preview("empty", PaletteView(model: model), palette)
                model.accessibilityGranted = true
                model.preferences.alwaysHiddenEnabled = true
                model.items = fixtures.map { title, symbol, section in
                    MenuItem(id: symbol, pid: 0, title: title, appName: "示例应用", rect: .zero,
                             section: section, image: NSImage(systemSymbolName: symbol, accessibilityDescription: nil))
                }
                let session = UUID()
                let reference = IconReference(session: session, id: model.items[0].id)
                let decoded = try JSONDecoder().decode(IconReference.self, from: JSONEncoder().encode(reference))
                guard decoded.resolve(in: Array(model.items.reversed()), session: session)?.id == reference.id,
                      decoded.resolve(in: model.items, session: UUID()) == nil,
                      decoded.resolve(in: Array(model.items.dropFirst()), session: session) == nil else {
                    throw CocoaError(.coderInvalidValue)
                }
                model.mode = .allVisible
                try preview("readonly", SettingsView(model: model, initialPage: .icons), settings)
                model.postEventGranted = true
                try preview("icons", SettingsView(model: model, initialPage: .icons), settings)
                let item = model.items[0]
                let guide = PlacementGuide(item, to: .visible)
                let wrongOwner = MenuItem(id: item.id, pid: 123, title: item.title, appName: item.appName,
                                          rect: item.rect, section: .visible)
                let moved = MenuItem(id: item.id, pid: item.pid, title: item.title, appName: item.appName,
                                     rect: item.rect, section: .visible)
                guard item.needsNativeDrag(canPost: true) == StatusLayout.usesHostedBar,
                      !guide.isConfirmed(in: model.items), !guide.isConfirmed(in: [wrongOwner]),
                      !guide.isConfirmed(in: []), guide.isConfirmed(in: [moved]) else {
                    throw CocoaError(.coderInvalidValue)
                }
                for section in ItemSection.allCases {
                    let hint = PlacementGuide(item, to: section)
                    try preview("placement-\(section.rawValue)", PlacementNotice(model: model, guide: hint)
                        .background(Color(nsColor: .windowBackgroundColor)), NSSize(width: settings.width - 44, height: 94))
                }
                try preview("granted", SettingsView(model: model, initialPage: .permissions), settings)
                model.mode = .expanded
                try preview("palette", PaletteView(model: model), palette)
                model.mode = .allVisible
                try preview("arrange", PaletteView(model: model), palette)
            }
        }
        print("PASS drag identity, stale sessions, removed items and confirmed placement")
    }

    private static func render<V: View>(_ view: V, size: NSSize, dark: Bool, to url: URL) throws {
        // A never-shown window supplies AppKit traits to NSSearchField and the shortcut recorder.
        let rect = NSRect(origin: .zero, size: size)
        let window = NSWindow(contentRect: rect, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.ignoresMouseEvents = true
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        defer { window.close() }
        let host = NSHostingView(rootView: view.environment(\.colorScheme, dark ? .dark : .light))
        host.sizingOptions = []
        window.contentView = host
        host.frame = rect
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.04))
        host.layoutSubtreeIfNeeded()
        guard !window.isVisible, !window.isKeyWindow, host.bounds.size == size,
              let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds) else {
            throw CocoaError(.fileWriteUnknown, userInfo: [NSURLErrorKey: url])
        }
        host.cacheDisplay(in: host.bounds, to: bitmap)
        // A PNG alone can be a blank background or a failed appearance override.
        var samples: [CGFloat] = []
        for x in stride(from: 0, to: bitmap.pixelsWide, by: 9) {
            for y in stride(from: 0, to: bitmap.pixelsHigh, by: 9) {
                if let color = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.genericGray), color.alphaComponent > 0.5 {
                    samples.append(color.whiteComponent)
                }
            }
        }
        guard let min = samples.min(), let max = samples.max(), max - min > 0.2,
              (samples.reduce(0, +) / CGFloat(samples.count) < 0.5) == dark,
              let data = bitmap.representation(using: .png, properties: [:]) else {
            throw CocoaError(.fileWriteUnknown, userInfo: [NSLocalizedDescriptionKey: "\(url.lastPathComponent) is blank or has the wrong appearance"])
        }
        try data.write(to: url, options: .atomic)
    }
}
