import AppKit
import BarFoldCore

/// A single use of the current pool's mouse-up. Never created by clicks,
/// list selection, startup, a menu command or a delayed layout refresh.
@MainActor final class PoolRelease {
    private weak var editor: NSWindow?
    private let origin: CGPoint
    private let time: TimeInterval
    private let activity: [UInt32]
    private var consumed = false

    init?(editor: NSWindow?) {
        guard let editor, editor.isKeyWindow, NSApp.isActive,
              let event = NSApp.currentEvent, event.type == .leftMouseUp,
              event.window === editor, NSEvent.pressedMouseButtons == 0,
              event.modifierFlags.intersection([.command, .option, .shift, .control]).isEmpty,
              let point = CGEvent(source: nil)?.location else { return nil }
        let screen = editor.convertPoint(toScreen: event.locationInWindow)
        let release = StatusLayout.quartzRect(CGRect(origin: screen, size: .zero)).origin
        guard hypot(release.x - point.x, release.y - point.y) < 3 else { return nil }
        self.editor = editor
        origin = point
        time = event.timestamp
        activity = Self.inputCounts()
    }

    // Only counters, no global event tap, keyboard contents or input suppression.
    private static func inputCounts() -> [UInt32] {
        [CGEventType.mouseMoved, .rightMouseDown, .otherMouseDown, .scrollWheel,
         .keyDown, .flagsChanged].map { CGEventSource.counterForEventType(.hidSystemState, eventType: $0) }
    }

    func perform(from start: CGPoint, to end: CGPoint) async throws {
        guard !consumed else { throw InteractionFailure.interrupted }
        consumed = true
        let age = ProcessInfo.processInfo.systemUptime - time
        guard (0...1.5).contains(age), NSEvent.pressedMouseButtons == 0,
              ItemCatalog.accessibilityPermission, CGPreflightPostEventAccess(),
              let source = CGEventSource(stateID: .privateState) else { throw InteractionFailure.interrupted }
        source.localEventsSuppressionInterval = 0
        source.setLocalEventsFilterDuringSuppressionState(
            [.permitLocalMouseEvents, .permitLocalKeyboardEvents, .permitSystemDefinedEvents],
            state: .eventSuppressionStateRemoteMouseDrag)
        guard let down = CGEvent(mouseEventSource: source, mouseType: .leftMouseDown,
                                 mouseCursorPosition: start, mouseButton: .left),
              let up = CGEvent(mouseEventSource: source, mouseType: .leftMouseUp,
                               mouseCursorPosition: end, mouseButton: .left),
              let drag = CGEvent(mouseEventSource: source, mouseType: .leftMouseDragged,
                                 mouseCursorPosition: start, mouseButton: .left) else { throw InteractionFailure.creation }
        let number = down.getIntegerValueField(.mouseEventNumber)
        for event in [down, drag, up] {
            event.flags = .maskCommand
            event.setIntegerValueField(.mouseEventNumber, value: number)
            event.setIntegerValueField(.mouseEventClickState, value: 1)
        }
        let pressCount = CGEventSource.counterForEventType(.hidSystemState, eventType: .leftMouseDown)
        let dragCount = CGEventSource.counterForEventType(.hidSystemState, eventType: .leftMouseDragged)
        var sentPress: UInt32 = 0
        var sentDrags: UInt32 = 0
        try await MenuBarGesture.run(from: start, to: end, origin: origin, canContinue: { expected in
            guard self.editor?.isKeyWindow == true, NSApp.isActive,
                  Self.inputCounts() == self.activity,
                  CGEventSource.counterForEventType(.hidSystemState, eventType: .leftMouseDown) &- pressCount <= sentPress,
                  CGEventSource.counterForEventType(.hidSystemState, eventType: .leftMouseDragged) &- dragCount <= sentDrags,
                  let pointer = CGEvent(source: nil)?.location else { return false }
            return hypot(pointer.x - expected.x, pointer.y - expected.y) < 3
        }, send: { kind, point in
            let event: CGEvent
            switch kind {
            case .down: event = down; sentPress += 1
            case .drag: event = drag; sentDrags += 1
            case .up: event = up
            }
            event.location = point
            event.timestamp = DispatchTime.now().uptimeNanoseconds
            event.post(tap: .cghidEventTap)
        }, restore: { point in
            CGWarpMouseCursorPosition(point)
        })
    }
}

/// Kept independent of Quartz posting so offline tests exercise the same
/// release, interruption and pointer restoration paths without touching input.
@MainActor enum MenuBarGesture {
    enum Step: Equatable { case down, drag, up }

    static func run(from start: CGPoint, to end: CGPoint, origin: CGPoint,
                    canContinue: (CGPoint) -> Bool, send: (Step, CGPoint) -> Void,
                    restore: (CGPoint) -> Void) async throws {
        guard !Task.isCancelled, canContinue(origin) else { throw InteractionFailure.interrupted }
        var last = start
        var pressed = true
        send(.down, start)
        defer {
            // Do not finish a cancelled move at the intended destination.
            if pressed { send(.up, last) }
        }
        for index in 1...12 {
            try await Task.sleep(for: .milliseconds(index == 1 ? 45 : 18))
            guard canContinue(last) else { throw InteractionFailure.interrupted }
            let progress = CGFloat(index) / 12
            last = CGPoint(x: start.x + (end.x - start.x) * progress, y: start.y)
            send(.drag, last)
        }
        try await Task.sleep(for: .milliseconds(38))
        guard canContinue(last) else { throw InteractionFailure.interrupted }
        send(.up, last)
        pressed = false
        try await Task.sleep(for: .milliseconds(20))
        if canContinue(last) { restore(origin) }
    }
}
