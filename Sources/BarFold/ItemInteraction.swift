import AppKit
import ApplicationServices
import BarFoldCore

enum InteractionFailure: LocalizedError {
    case permission, stale, offscreen, creation, position, unconfirmed
    var errorDescription: String? {
        switch self {
        case .permission: return "请先在系统设置中授予 BarFold 辅助功能权限。"
        case .stale: return "图标或分界线已变化，请刷新后再试。"
        case .offscreen: return "这个图标仍在屏幕外。请先展开全部图标，或按住 Command 手动调整位置。"
        case .creation: return "无法创建鼠标事件，请稍后再试。"
        case .position: return "未能确认图标已移入目标分区。部分系统图标无法移动，可按住 Command 手动尝试。"
        case .unconfirmed: return "应用未及时响应，请查看菜单是否已经打开。"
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
        try await gesture(from: source.point, to: nil)
    }

    func move(_ item: MenuItem, to section: ItemSection, layout: StatusLayout) async throws {
        guard !busy, section != item.section else { throw InteractionFailure.stale }
        busy = true
        defer { busy = false }
        let source = try await target(item, layout: layout, section: item.section, verifyPointer: true)
        guard let divider = layout.dividerRect,
              let destination = MenuGeometry.dropPoint(for: section, divider: divider,
                                                       alwaysDivider: layout.permanentRect, screen: source.screen) else {
            throw InteractionFailure.position
        }
        try await gesture(from: source.point, to: destination)
        try await Task.sleep(nanoseconds: 300_000_000)
        do {
            _ = try await target(item, layout: layout, section: section)
        } catch InteractionFailure.stale {
            throw InteractionFailure.position
        }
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
              StatusAccessibility.identity(of: element, pid: item.pid) == item.id,
              let rect = StatusAccessibility.rect(of: element) else { throw InteractionFailure.stale }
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
        guard let divider = layout.dividerRect, layout.permanent == nil || layout.permanentRect != nil else {
            throw InteractionFailure.stale
        }
        let screens = NSScreen.screens.map { StatusLayout.quartzRect($0.frame) }
        guard let screen = screens.first(where: { $0.contains(divider) }),
              MenuGeometry.validTarget(rect, on: [screen]) else { throw InteractionFailure.offscreen }
        let point = CGPoint(x: rect.midX, y: rect.midY)
        guard CatalogPolicy.section(of: rect, divider: divider, alwaysDivider: layout.permanentRect,
                                    screen: screen, includeAlwaysHidden: true) == section else {
            throw InteractionFailure.stale
        }
        return (point, screen)
    }

    private func gesture(from start: CGPoint, to destination: CGPoint?) async throws {
        let original = CGEvent(source: nil)?.location
        let source = CGEventSource(stateID: .hidSystemState)
        guard let down = CGEvent(mouseEventSource: source, mouseType: .leftMouseDown, mouseCursorPosition: start, mouseButton: .left),
              let up = CGEvent(mouseEventSource: source, mouseType: .leftMouseUp, mouseCursorPosition: destination ?? start, mouseButton: .left) else {
            throw InteractionFailure.creation
        }
        let flags: CGEventFlags = destination == nil ? [] : .maskCommand
        down.flags = flags; up.flags = flags
        // Always release the mouse button, including cancellation during the drag.
        down.post(tap: .cghidEventTap)
        defer {
            up.post(tap: .cghidEventTap)
            if let original { CGWarpMouseCursorPosition(original) }
        }
        try await Task.sleep(nanoseconds: 70_000_000)
        if let destination {
            for step in 1...8 {
                let t = Double(step) / 8
                let point = CGPoint(x: start.x + (destination.x - start.x) * t, y: start.y + (destination.y - start.y) * t)
                guard let drag = CGEvent(mouseEventSource: source, mouseType: .leftMouseDragged, mouseCursorPosition: point, mouseButton: .left) else { throw InteractionFailure.creation }
                drag.flags = .maskCommand; drag.post(tap: .cghidEventTap)
                try await Task.sleep(nanoseconds: 20_000_000)
            }
        }
    }
}
