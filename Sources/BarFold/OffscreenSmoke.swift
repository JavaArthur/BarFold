import AppKit
import SwiftUI
import BarFoldCore

/// Renders the actual views without creating status items or ordering any window on screen.
@MainActor enum OffscreenSmoke {
    static func run(directory: URL) async throws {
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
        try await verifyPoolInteractions()
        try await verifyAssistedDrop()
        try await verifyCatalogRecovery(model)
        try PoolDragSmoke.run(report: directory)
        for small in [false, true] {
            let settings = small ? NSSize(width: 580, height: 510) : NSSize(width: 780, height: 640)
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
                guard reference.resolve(in: Array(model.items.reversed()), session: session)?.id == reference.id,
                      reference.resolve(in: model.items, session: UUID()) == nil,
                      reference.resolve(in: Array(model.items.dropFirst()), session: session) == nil else {
                    throw CocoaError(.coderInvalidValue)
                }
                model.mode = .allVisible
                try preview("readonly", SettingsView(model: model, initialPage: .icons), settings)
                model.postEventGranted = true
                model.preferences.assistedPoolDrop = true
                let previous = model.items
                model.items = IconPoolFixtures.make()
                try preview("icons", SettingsView(model: model, initialPage: .icons), settings)
                model.applyCatalog(nil)
                try preview("layout-retained", SettingsView(model: model, initialPage: .icons), settings)
                model.applyCatalog([])
                model.applyCatalog(nil)
                try preview("layout-unavailable", SettingsView(model: model, initialPage: .icons), settings)
                model.applyCatalog(IconPoolFixtures.make())
                let notes = model.items[2]
                let sizes = NSSize(width: settings.width - 40, height: settings.height - 185)
                try preview("list", IconManager(model: model, startInList: true)
                    .background(Color(nsColor: .windowBackgroundColor)), sizes)
                let selection = IconSelection(items: model.items, session: session, enabled: true, allowsPermanent: true)
                let all = model.items.map { item in
                    MenuItem(id: item.id, pid: 0, title: item.title, appName: item.appName,
                             rect: .zero, section: .hidden, image: item.image)
                }
                let crowded = IconSelection(items: all, session: session, enabled: true, allowsPermanent: true)
                @MainActor func pools(_ state: PoolFocus, _ board: IconSelection,
                                      _ pending: PlacementGuide? = nil) -> some View {
                    IconPools(selection: board, focus: .constant(state), placement: pending, onMove: { _, _ in })
                        .padding(10).background(Color(nsColor: .windowBackgroundColor))
                }
                try preview("hover", pools(PoolFocus(hovered: notes.id), selection), sizes)
                if let longName = model.items.max(by: { $0.title.count < $1.title.count }) {
                    try preview("long-name", IconPools(selection: selection,
                        focus: .constant(PoolFocus(hovered: longName.id)), animate: false, onMove: { _, _ in })
                        .padding(10).background(Color(nsColor: .windowBackgroundColor)), sizes)
                }
                try preview("drop", pools(PoolFocus(target: .hidden), selection), sizes)
                try preview("crowded", pools(PoolFocus(), crowded), sizes)
                try preview("waiting", pools(PoolFocus(), selection, PlacementGuide(notes, to: .alwaysHidden)), sizes)
                try preview("preview", PoolPreview(), NSSize(width: settings.width, height: small ? 435 : 555))
                model.items = previous
                let item = model.items[0]
                let guide = PlacementGuide(item, to: .visible)
                let wrongOwner = MenuItem(id: item.id, pid: 123, title: item.title, appName: item.appName,
                                          rect: item.rect, section: .visible)
                let moved = MenuItem(id: item.id, pid: item.pid, title: item.title, appName: item.appName,
                                     rect: item.rect, section: .visible)
                let updated = AppModel.editorOrder([moved] + previous.dropFirst(), previous: previous)
                guard updated.last?.id == moved.id, updated.first?.id == previous[1].id else {
                    throw CocoaError(.coderInvalidValue)
                }
                guard !guide.isConfirmed(in: model.items), !guide.isConfirmed(in: [wrongOwner]),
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

    private static func verifyAssistedDrop() async throws {
        let origin = CGPoint(x: 530, y: 450)
        let start = CGPoint(x: 1930, y: 15), end = CGPoint(x: 1429, y: 15)
        for cutoff in [0, 1, 6, 13, 14, 15] {
            var trace: [(MenuBarGesture.Step, CGPoint)] = []
            var restored: [CGPoint] = []
            var pointer = origin
            do {
                try await MenuBarGesture.run(from: start, to: end, origin: origin, canContinue: {
                    $0 == pointer && trace.count < cutoff
                }, position: { point in
                    pointer = point
                    return point == start && trace.isEmpty
                }, send: { step, point in
                    trace.append((step, point))
                    pointer = point
                }, restore: { restored.append($0) })
                guard cutoff >= 14 else { throw CocoaError(.coderInvalidValue) }
            } catch InteractionFailure.interrupted {
                guard cutoff < 14 else { throw CocoaError(.coderInvalidValue) }
            }
            if cutoff == 0 {
                guard trace.isEmpty && restored.isEmpty && pointer == origin else { throw CocoaError(.coderInvalidValue) }
                continue
            }
            guard trace.first?.0 == .down, trace.first?.1 == start,
                  cutoff <= 1 || trace[1].1.x == start.x - 6,
                  trace.last?.0 == .up, trace.last?.1 == trace.dropLast().last?.1,
                  trace.dropFirst().dropLast().allSatisfy({ $0.0 == .drag && $0.1.y == start.y }),
                  trace.count == min(14, cutoff + 1), cutoff < 14 || trace.last?.1 == end,
                  restored == (cutoff == 15 ? [origin] : []) else { throw CocoaError(.coderInvalidValue) }
        }
        if StatusLayout.usesHostedBar {
            guard let up = NSEvent.mouseEvent(with: .leftMouseUp, location: origin, modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: 0, context: nil,
                eventNumber: 1, clickCount: 1, pressure: 0) else { throw CocoaError(.coderInvalidValue) }
            var captures = 0
            func capture(_ event: NSEvent) throws -> PoolRelease {
                guard event === up else { throw CocoaError(.coderInvalidValue) }
                captures += 1
                return try PoolRelease(editor: nil, event: event)
            }
            guard case .guided = try PlacementMethod.resolve(drop: nil, assisted: true, canPost: true, capture: capture),
                  case .guided = try PlacementMethod.resolve(drop: up, assisted: false, canPost: true, capture: capture)
            else { throw CocoaError(.coderInvalidValue) }
            do {
                _ = try PlacementMethod.resolve(drop: up, assisted: true, canPost: false, capture: capture)
                throw CocoaError(.coderInvalidValue)
            } catch InteractionFailure.postPermission {}
            do {
                _ = try PlacementMethod.resolve(drop: up, assisted: true, canPost: true, capture: capture)
                throw CocoaError(.coderInvalidValue)
            } catch InteractionFailure.invalidRelease {}
            guard captures == 1 else { throw CocoaError(.coderInvalidValue) }
            print("PASS explicit drop captured once, missing access and invalid releases never fall back to manual placement")
        }
        print("PASS in-memory drag, interrupted press/drag/release, no replay or late restore")
    }

    private static func verifyCatalogRecovery(_ model: AppModel) async throws {
        let divider = CGRect(x: 100, y: 0, width: 76, height: 30)
        let control = CGRect(x: 320, y: 0, width: 40, height: 30)
        let first = CatalogLayout(divider: divider, always: nil, requiresAlways: false, control: control)
        let last = CatalogLayout(divider: divider.offsetBy(dx: 34, dy: 0), always: nil,
                                 requiresAlways: false, control: control)
        let icons = IconPoolFixtures.make()
        var frames = [nil, first, last, last, last].makeIterator()
        var scans = 0
        let recovered = await ItemCatalog.stableRead(layout: { frames.next() ?? nil }) { layout in
            scans += 1
            return layout == last ? icons : []
        }
        model.applyCatalog(recovered)
        guard scans == 2, !model.layoutUnavailable, model.items.count == icons.count else {
            throw CocoaError(.coderInvalidValue)
        }
        let unavailable = await ItemCatalog.stableRead(layout: { nil }) { _ in scans += 1; return [] }
        model.applyCatalog(unavailable)
        guard scans == 2, model.layoutUnavailable, model.items.map(\.id) == icons.map(\.id) else {
            throw CocoaError(.coderInvalidValue)
        }
        let empty = await ItemCatalog.stableRead(layout: { last }) { _ in scans += 1; return [] }
        model.applyCatalog(empty)
        guard scans == 3, !model.layoutUnavailable, model.items.isEmpty else {
            throw CocoaError(.coderInvalidValue)
        }
        print("PASS missing layout, mid-scan drift, retained icons and a genuine empty scan")
    }

    private static func verifyPoolInteractions() async throws {
        guard ItemCatalog.systemSymbol(for: "Wi‑Fi，已连接") == "wifi",
              ItemCatalog.systemSymbol(for: "音量 50%") == "speaker.wave.2",
              ItemCatalog.systemSymbol(for: "第三方应用") == nil else { throw CocoaError(.coderInvalidValue) }
        var sample = PoolExamples()
        let start = sample.selection
        let source = sample.items[2]
        let reference = IconReference(session: start.session, id: source.id)
        let other = IconReference(session: UUID(), id: source.id)
        let locked = IconSelection(items: sample.items, session: start.session, enabled: true, allowsPermanent: false)
        let busy = IconSelection(items: sample.items, session: start.session, enabled: false, allowsPermanent: true)
        guard start.resolve([reference], to: .visible) == nil,
              start.resolve([reference, reference], to: .hidden) == nil,
              start.resolve([other], to: .hidden) == nil,
              locked.resolve([reference], to: .alwaysHidden) == nil,
              busy.resolve([reference], to: .hidden) == nil else { throw CocoaError(.coderInvalidValue) }
        for destination in [ItemSection.hidden, .alwaysHidden, .visible] {
            guard let item = sample.selection.resolve([reference], to: destination) else { throw CocoaError(.coderInvalidValue) }
            sample.move(item, to: destination)
            guard sample.items.count == start.items.count, Set(sample.items.map(\.id)).count == start.items.count,
                  sample.selection.resolve([reference], to: destination) == nil,
                  sample.items.first(where: { $0.id == source.id })?.section == destination else {
                throw CocoaError(.coderInvalidValue)
            }
        }
        var focus = PoolFocus()
        focus.hover(source.id, inside: true)
        focus.hover("other", inside: false)
        guard focus.hovered == source.id else { throw CocoaError(.coderInvalidValue) }
        focus.drag(from: .visible, over: .hidden, selection: start)
        guard focus.hovered == nil && focus.target == .hidden else { throw CocoaError(.coderInvalidValue) }
        focus.drag(from: .visible, over: .alwaysHidden, selection: locked)
        guard focus.target == nil else { throw CocoaError(.coderInvalidValue) }
        focus.drag(from: .visible, over: .alwaysHidden, selection: start)
        guard focus.hovered == nil && focus.target == .alwaysHidden else { throw CocoaError(.coderInvalidValue) }
        focus.drag(from: .visible, over: nil, selection: start)
        guard focus == PoolFocus() else { throw CocoaError(.coderInvalidValue) }
        print("PASS pool round trip, stale drag, locked, busy, hover and target transitions")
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
