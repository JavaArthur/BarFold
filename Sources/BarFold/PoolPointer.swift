import SwiftUI
import BarFoldCore

/// The scroll views and the board do not share an origin. Use the window's
/// live coordinates so a scrolled tile can land anywhere in another pool.
@MainActor final class PoolSpace {
    weak var canvas: NSView?
    private let zones = NSHashTable<PoolMarkerView>.weakObjects()

    func register(_ view: PoolMarkerView, section: ItemSection?) {
        if let section {
            view.section = section
            zones.add(view)
        } else {
            canvas = view
        }
    }

    func locate(_ point: CGPoint, in window: NSWindow) -> (CGPoint, ItemSection?)? {
        guard let canvas, canvas.window === window else { return nil }
        let region = zones.allObjects.first {
            $0.window === window && $0.bounds.contains($0.convert(point, from: nil))
        }
        return (canvas.convert(point, from: nil), region?.section)
    }
}

final class PoolMarkerView: NSView {
    var section: ItemSection?
    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

struct PoolMarker: NSViewRepresentable {
    let space: PoolSpace
    var section: ItemSection?

    func makeNSView(context: Context) -> PoolMarkerView {
        let view = PoolMarkerView()
        space.register(view, section: section)
        return view
    }
    func updateNSView(_ view: PoolMarkerView, context: Context) {}
}

struct PoolPointer: NSViewRepresentable {
    let item: MenuItem
    let session: UUID
    let space: PoolSpace
    let onClick: () -> Void
    let onDrag: (CGPoint, ItemSection?) -> Void
    let onFinish: (ItemSection?, NSEvent?) -> Void

    func makeNSView(context: Context) -> PoolPointerView { PoolPointerView() }

    func updateNSView(_ view: PoolPointerView, context: Context) {
        view.configure(item: item, session: session, space: space)
        view.onClick = onClick
        view.onDrag = onDrag
        view.onFinish = onFinish
    }
}

/// AppKit keeps routing dragged/up events to the original mouse-down view
/// after the pointer leaves its bounds. No pasteboard or global monitor.
final class PoolPointerView: NSView {
    private(set) var itemID = ""
    private(set) var section: ItemSection = .visible
    private(set) var isDragging = false
    private var session: UUID?
    private var start: NSPoint?
    private weak var space: PoolSpace?
    var onClick: () -> Void = {}
    var onDrag: (CGPoint, ItemSection?) -> Void = { _, _ in }
    var onFinish: (ItemSection?, NSEvent?) -> Void = { _, _ in }

    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    func configure(item: MenuItem, session: UUID, space: PoolSpace) {
        if self.session != session || itemID != item.id || section != item.section {
            start = nil
            isDragging = false
        }
        self.session = session
        itemID = item.id
        section = item.section
        self.space = space
    }

    override func mouseDown(with event: NSEvent) {
        start = event.locationInWindow
        isDragging = false
    }

    private func moved(from start: NSPoint, to end: NSPoint) -> Bool {
        hypot(end.x - start.x, end.y - start.y) >= 3
    }

    override func mouseDragged(with event: NSEvent) {
        guard let start, let window, isDragging || moved(from: start, to: event.locationInWindow),
              let (point, zone) = space?.locate(event.locationInWindow, in: window) else { return }
        isDragging = true
        onDrag(point, zone)
    }

    override func mouseUp(with event: NSEvent) {
        guard let start, let window else { return }
        // Fast flicks can deliver a final mouse-up beyond the last drag event.
        let dragged = isDragging || moved(from: start, to: event.locationInWindow)
        self.start = nil
        isDragging = false
        if dragged {
            // Pass the actual mouse-up synchronously, before SwiftUI changes
            // the view tree. NSApp.currentEvent can be an unrelated event.
            onFinish(space?.locate(event.locationInWindow, in: window)?.1, event)
        } else if bounds.contains(convert(event.locationInWindow, from: nil)) {
            onClick()
        }
    }

    override func cancelOperation(_ sender: Any?) {
        guard start != nil else { return }
        start = nil
        isDragging = false
        onFinish(nil, nil)
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        if let window {
            NotificationCenter.default.removeObserver(self, name: NSWindow.didResignKeyNotification, object: window)
        }
        super.viewWillMove(toWindow: newWindow)
        if let newWindow {
            NotificationCenter.default.addObserver(self, selector: #selector(cancelOperation(_:)),
                                                   name: NSWindow.didResignKeyNotification, object: newWindow)
        }
    }
}
