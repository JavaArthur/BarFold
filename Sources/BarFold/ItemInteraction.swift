import AppKit
import ApplicationServices
import BarFoldCore

enum InteractionFailure: LocalizedError {
    case permission, postPermission, interrupted, stale, offscreen, creation, position, unconfirmed, fixed
    case invalidRelease, expired
    var errorDescription: String? {
        switch self {
        case .permission: return "BarFold 尚未获得辅助功能权限。请在权限页重新检测。"
        case .postPermission: return "能读取图标，但系统尚未允许模拟鼠标操作。请在辅助功能中确认当前 BarFold 已开启，再重新检测。"
        case .invalidRelease: return "未确认松手操作。请在当前窗口直接拖放，无需按键。"
        case .expired: return "核对图标位置超时，本次没有移动。"
        case .interrupted: return "检测到其他操作，已停止本次移动。"
        case .stale: return "未能核实图标或分区的当前位置。"
        case .offscreen: return "这个图标不在可见范围内，无法确认它的位置。"
        case .creation: return "无法创建鼠标事件，请稍后再试。"
        case .position: return "系统未确认这次移动，图标按实际位置显示。"
        case .unconfirmed: return "应用未及时响应，请查看菜单是否已经打开。"
        case .fixed: return "这个系统图标的位置固定，无法移动。"
        }
    }
}

@MainActor final class ItemInteraction {
    private(set) var busy = false

    func click(_ item: MenuItem, layout: StatusLayout) async throws {
        guard !busy else { throw InteractionFailure.stale }
        busy = true
        defer { busy = false }
        if let element = item.axElement {
            _ = try await target(item, layout: layout, section: item.section)
            switch await Self.press(element) {
            case .success: return
            case .actionUnsupported, .notImplemented: break
            // An AX press can time out while the menu is tracking. A second
            // synthetic click would close that menu or activate a different item.
            case .cannotComplete: throw InteractionFailure.unconfirmed
            default: throw InteractionFailure.stale
            }
        }
        let source = try await target(item, layout: layout, section: item.section, verifyPointer: true)
        try await gesture(for: item, from: source.point, to: nil)
    }

    func move(_ item: MenuItem, to section: ItemSection, layout: StatusLayout,
              release: PoolRelease? = nil) async throws {
        guard !busy, section != item.section else { throw InteractionFailure.stale }
        busy = true
        defer { busy = false }
        if let release {
            guard StatusLayout.usesHostedBar, let element = item.axElement,
                  let snapshot = layout.catalogLayout else { throw InteractionFailure.stale }
            let source = try await target(item, layout: layout, section: item.section, verifyPointer: true)
            let slots = try await Self.liveSlots(element, at: source.point, screen: source.screen, divider: snapshot.divider)
            guard let destination = snapshot.hostedDropPoint(for: section, source: source.point,
                                                             slots: slots, screen: source.screen) else {
                throw InteractionFailure.stale
            }
            let current = try await target(item, layout: layout, section: item.section, verifyPointer: true)
            guard snapshot == layout.catalogLayout, current.point == source.point,
                  current.screen == source.screen else { throw InteractionFailure.stale }
            try await release.perform(from: source.point, to: destination)
        } else {
            guard !StatusLayout.usesHostedBar else { throw InteractionFailure.stale }
            let source = try await target(item, layout: layout, section: item.section, verifyPointer: true)
            guard layout.pairedForMove, let divider = layout.dividerRect,
                  let destination = MenuGeometry.dropPoint(for: section, divider: divider,
                                                           alwaysDivider: layout.permanentRect, screen: source.screen) else {
                throw InteractionFailure.position
            }
            try await gesture(for: item, from: source.point, to: destination)
        }
        // Both the item and the dividers can animate. Re-read the live layout
        // without posting a second drag, even if the first read is stale.
        var confirmed = false
        for delay in [180, 140, 220, 250] {
            try await Task.sleep(for: .milliseconds(delay))
            do {
                _ = try await target(item, layout: layout, section: section, verifyPointer: true)
                if confirmed { return }
                confirmed = true
            } catch InteractionFailure.stale {
                confirmed = false
            } catch InteractionFailure.offscreen {
                confirmed = false
            }
        }
        throw InteractionFailure.position
    }

    private nonisolated static func liveSlots(_ element: AXUIElement, at point: CGPoint,
                                              screen: CGRect, divider: CGRect) async throws -> [CGRect] {
        // The host exposes the clock and Control Center identifiers on the
        // hit-tested child, even when the owner's AX proxy has no identifier.
        var hit: AXUIElement?
        guard AXUIElementCopyElementAtPosition(AXUIElementCreateSystemWide(), Float(point.x), Float(point.y),
                                               &hit) == .success, let hit else { throw InteractionFailure.stale }
        AXUIElementSetMessagingTimeout(hit, 0.08)
        for candidate in [hit, element] {
            var value: CFTypeRef?
            AXUIElementCopyAttributeValue(candidate, kAXIdentifierAttribute as CFString, &value)
            let identifier = (value as? String ?? "").lowercased()
            if identifier.hasPrefix("live-activity-pill") ||
                ["com.apple.menuextra.clock", "com.apple.menuextra.controlcenter"].contains(identifier) {
                throw InteractionFailure.fixed
            }
        }
        return StatusAccessibility.hostedBarFrames(screen: screen, divider: divider)
    }

    private nonisolated static func press(_ element: AXUIElement) async -> AXError {
        AXUIElementPerformAction(element, kAXPressAction as CFString)
    }

    private nonisolated static func currentRect(_ item: MenuItem, verifyPointer: Bool) async throws -> CGRect {
        guard ItemCatalog.accessibilityPermission else { throw InteractionFailure.permission }
        guard let element = item.axElement else {
            guard let window = item.window, window.pid == item.pid,
                  let rect = window.currentRect(verifyPointer: verifyPointer) else { throw InteractionFailure.stale }
            return rect
        }
        guard StatusAccessibility.pid(of: element) == item.pid,
              let snapshot = StatusAccessibility.snapshot(of: element, pid: item.pid),
              snapshot.id == item.id else { throw InteractionFailure.stale }
        let rect = snapshot.rect
        if let window = item.window {
            guard let windowRect = window.currentRect(), CatalogPolicy.samePosition(windowRect, rect) else {
                throw InteractionFailure.stale
            }
        }
        if verifyPointer && !StatusAccessibility.hit(element, at: rect) { throw InteractionFailure.stale }
        return rect
    }

    private func target(_ item: MenuItem, layout: StatusLayout, section: ItemSection,
                        verifyPointer: Bool = false) async throws -> (point: CGPoint, screen: CGRect) {
        let rect = try await Self.currentRect(item, verifyPointer: verifyPointer)
        try Task.checkCancellation()
        guard let snapshot = layout.catalogLayout else { throw InteractionFailure.stale }
        let screens = NSScreen.screens.map { StatusLayout.quartzRect($0.frame) }
        guard let screen = screens.first(where: { $0.contains(snapshot.divider) }),
              MenuGeometry.validTarget(rect, on: [screen]) else { throw InteractionFailure.offscreen }
        let point = CGPoint(x: rect.midX, y: rect.midY)
        guard CatalogPolicy.section(of: rect, divider: snapshot.divider, alwaysDivider: snapshot.always,
                                    screen: screen, includeAlwaysHidden: true,
                                    excluding: snapshot.excluding) == section else {
            throw InteractionFailure.stale
        }
        return (point, screen)
    }

    private func gesture(for item: MenuItem, from start: CGPoint, to destination: CGPoint?) async throws {
        guard ItemCatalog.accessibilityPermission else { throw InteractionFailure.permission }
        guard CGPreflightPostEventAccess() else { throw InteractionFailure.postPermission }
        guard let source = CGEventSource(stateID: .privateState) else { throw InteractionFailure.creation }
        source.localEventsSuppressionInterval = 0
        source.setLocalEventsFilterDuringSuppressionState(
            [.permitLocalMouseEvents, .permitLocalKeyboardEvents, .permitSystemDefinedEvents],
            state: .eventSuppressionStateRemoteMouseDrag)

        // Control Center can host a validated status window for another process.
        // Keep the entire gesture in that process, never in the global HID stream.
        let pid = item.window?.pid ?? item.pid
        guard pid > 0, pid != ProcessInfo.processInfo.processIdentifier else { throw InteractionFailure.stale }
        let moves = CGEventSource.counterForEventType(.hidSystemState, eventType: .mouseMoved)
        func checkInput() throws {
            try Task.checkCancellation()
            guard !CGEventSource.buttonState(.hidSystemState, button: .left),
                  !CGEventSource.buttonState(.hidSystemState, button: .right),
                  !CGEventSource.buttonState(.hidSystemState, button: .center),
                  CGEventSource.counterForEventType(.hidSystemState, eventType: .mouseMoved) == moves else {
                throw InteractionFailure.interrupted
            }
        }
        func event(_ type: CGEventType, at point: CGPoint) throws -> CGEvent {
            guard let event = CGEvent(mouseEventSource: source, mouseType: type, mouseCursorPosition: point, mouseButton: .left)
            else { throw InteractionFailure.creation }
            event.flags = destination == nil ? [] : .maskCommand
            event.setIntegerValueField(.mouseEventClickState, value: 1)
            if let window = item.window {
                event.setIntegerValueField(.mouseEventWindowUnderMousePointer, value: Int64(window.id))
                event.setIntegerValueField(.mouseEventWindowUnderMousePointerThatCanHandleThisEvent, value: Int64(window.id))
            }
            return event
        }
        let down = try event(.leftMouseDown, at: start)
        let up = try event(.leftMouseUp, at: start)
        up.setIntegerValueField(.mouseEventNumber, value: down.getIntegerValueField(.mouseEventNumber))
        try checkInput()
        down.postToPid(pid)
        defer {
            // On cancellation release at the last delivered point, not the
            // requested endpoint. Do not warp the user's pointer back.
            up.timestamp = DispatchTime.now().uptimeNanoseconds
            up.postToPid(pid)
        }
        guard let destination else { return }
        for step in 1...8 {
            try await Task.sleep(for: .milliseconds(20))
            try checkInput()
            let t = Double(step) / 8
            let point = CGPoint(x: start.x + (destination.x - start.x) * t, y: start.y + (destination.y - start.y) * t)
            let drag = try event(.leftMouseDragged, at: point)
            drag.postToPid(pid)
            up.location = point
        }
    }
}
