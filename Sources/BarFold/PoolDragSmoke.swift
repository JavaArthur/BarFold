import AppKit
import SwiftUI
import BarFoldCore

/// A separate opt-in test gives AppKit a window number for NSWindow.sendEvent.
/// Keep it transparent, outside all displays, nonactivating and click-through.
private final class PoolTestPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

@MainActor enum PoolDragSmoke {
    nonisolated private static let notesID = "fixture.app.Notes"

    static func run(windowDispatch: Bool = false, report: URL? = nil) throws {
        let foreground = NSWorkspace.shared.frontmostApplication?.processIdentifier
        for size in [NSSize(width: 780, height: 555), NSSize(width: 580, height: 435)] {
            try exercise(size, windowDispatch: windowDispatch, report: report)
        }
        guard NSWorkspace.shared.frontmostApplication?.processIdentifier == foreground else {
            throw failure("foreground application changed during test")
        }
    }

    private static func exercise(_ size: NSSize, windowDispatch: Bool, report: URL?) throws {
        let window: NSWindow
        if windowDispatch {
            let right = NSScreen.screens.map { $0.frame.maxX }.max() ?? 0
            let panel = PoolTestPanel(contentRect: NSRect(x: right + 1000, y: 0, width: size.width, height: size.height),
                                      styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            panel.ignoresMouseEvents = true
            panel.isReleasedWhenClosed = false
            panel.alphaValue = 0
            panel.hasShadow = false
            panel.contentView = NSHostingView(rootView: PoolPreview())
            panel.orderBack(nil)
            window = panel
        } else {
            window = PoolPreview.makeWindow()
        }
        defer { window.close() }
        window.setContentSize(size)
        guard let content = window.contentView else { throw failure("missing preview content") }

        func settle(_ seconds: TimeInterval) throws {
            content.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date(timeIntervalSinceNow: seconds))
            content.layoutSubtreeIfNeeded()
            guard !window.isKeyWindow, !window.isMainWindow,
                  windowDispatch ? window.alphaValue == 0 && window.ignoresMouseEvents &&
                    !NSScreen.screens.contains(where: { $0.frame.intersects(window.frame) }) : !window.isVisible
            else { throw failure("preview could interfere with desktop") }
        }
        try settle(0.12)
        guard content.bounds.size == size else { throw failure("expected \(size), got \(content.bounds.size)") }

        var eventNumber = 0
        func drag(_ id: String = notesID, from source: ItemSection, into destination: ItemSection?, landing: NSPoint? = nil) throws {
            let before = tiles(in: content)
            let matches = before.filter { $0.itemID == id }
            guard matches.count == 1, let tile = matches.first, tile.section == source else {
                throw failure("expected one \(id) in \(source), found \(matches.map(\.section)) among \(before.count) tiles")
            }
            let start = center(tile)
            let firstPeer = before.first { $0.section == destination && $0.itemID != id }
            let fixedCenter = firstPeer.map(center)
            // NSView.hitTest takes a point in its superview's coordinates.
            let probe = content.superview?.convert(start, from: nil) ?? start
            guard let hit = content.hitTest(probe) as? PoolPointerView, hit === tile else {
                throw failure("\(id) center \(start) did not hit its pointer view in \(size)")
            }
            let end: NSPoint
            if let landing {
                end = landing
            } else if let destination {
                guard let peer = before.first(where: { $0.section == destination && $0.itemID != id }) else {
                    throw failure("missing target in \(destination)")
                }
                end = center(peer)
            } else {
                end = NSPoint(x: -32, y: start.y)
            }

            var clicked = false
            eventNumber += 1
            func send(_ type: NSEvent.EventType, _ point: NSPoint) throws {
                guard let event = NSEvent.mouseEvent(with: type, location: point, modifierFlags: [],
                    timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                    context: nil, eventNumber: eventNumber, clickCount: 1, pressure: type == .leftMouseUp ? 0 : 1)
                else { throw failure("could not create \(type)") }
                // SwiftUI may replace the closures during a drag. Capture clicks
                // at dispatch time so a broken cancellation cannot open a popover.
                hit.onClick = { clicked = true }
                if windowDispatch { window.sendEvent(event); return }
                switch type {
                case .leftMouseDown: hit.mouseDown(with: event)
                case .leftMouseDragged: hit.mouseDragged(with: event)
                case .leftMouseUp: hit.mouseUp(with: event)
                default: throw failure("unexpected event \(type)")
                }
            }

            let mid = NSPoint(x: (start.x + end.x) / 2, y: (start.y + end.y) / 2)
            try send(.leftMouseDown, start)
            try send(.leftMouseDragged, mid)
            guard hit.isDragging else { throw failure("drag never began at \(start) in \(size)") }
            try settle(0.08)
            guard hit.isDragging, hit.window === window else { throw failure("lost source during redraw") }
            try send(.leftMouseDragged, end)
            try settle(0.10)
            if let report, landing != nil, size.width == 780 {
                // Render this never-shown example view, never screen contents.
                guard !window.isVisible, let bitmap = content.bitmapImageRepForCachingDisplay(in: content.bounds)
                else { throw failure("missing drag preview") }
                content.cacheDisplay(in: content.bounds, to: bitmap)
                guard let data = bitmap.representation(using: .png, properties: [:]) else { throw failure("missing PNG") }
                try data.write(to: report.appendingPathComponent("pool-drag.png"))
            }
            try send(.leftMouseUp, end)
            try settle(0.50)
            let after = tiles(in: content)
            let placed = after.filter { $0.itemID == id }
            let expected = destination ?? source
            if destination != source, let firstPeer, let fixedCenter,
               let peer = after.first(where: { $0.itemID == firstPeer.itemID }),
               center(peer) != fixedCenter {
                throw failure("appending an icon shifted its neighbour from \(fixedCenter) to \(center(peer))")
            }
            guard !clicked, !hit.isDragging, before.count == after.count, placed.count == 1, placed.first?.section == expected else {
                throw failure("\(id) \(source) → \(expected) at \(end) in \(size), got \(placed.map(\.section)), click=\(clicked)")
            }
        }

        try drag(from: .visible, into: .hidden)
        try drag(from: .hidden, into: .alwaysHidden)
        try drag(from: .alwaysHidden, into: .visible)
        try drag(from: .visible, into: nil)
        try drag(from: .visible, into: .visible)
        let deep = tiles(in: content).filter { $0.section == .alwaysHidden }
        guard let original = deep.first else { throw failure("no items in last pool") }
        let landing = center(original)
        for id in deep.map(\.itemID) {
            try drag(id, from: .alwaysHidden, into: .visible)
        }
        guard !tiles(in: content).contains(where: { $0.section == .alwaysHidden }) else {
            throw failure("expected an empty destination")
        }
        try drag(from: .visible, into: .alwaysHidden, landing: landing)
        let route = windowDispatch ? "NSWindow.sendEvent" : "direct hit-view mouse methods"
        print("PASS hidden pool preview \(Int(size.width))×\(Int(size.height)) via \(route): Notes round trip, empty pool, outside and same-pool cancellation, no clicks")
    }

    private static func center(_ view: NSView) -> NSPoint {
        view.convert(NSPoint(x: view.bounds.midX, y: view.bounds.midY), to: nil)
    }

    private static func tiles(in view: NSView) -> [PoolPointerView] {
        if let tile = view as? PoolPointerView { return [tile] }
        return view.subviews.flatMap { tiles(in: $0) }
    }

    private static func failure(_ detail: String) -> NSError {
        NSError(domain: "BarFold.PoolDragSmoke", code: 1, userInfo: [NSLocalizedDescriptionKey: detail])
    }
}
