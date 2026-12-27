import AppKit
import ApplicationServices
import BarFoldCore

enum InteractionFailure: LocalizedError {
    case permission, stale, unavailable, unconfirmed, fixed
    var errorDescription: String? {
        switch self {
        case .permission: return "请在权限页重新检测辅助功能。"
        case .stale: return "未能核实图标或分区的当前位置。"
        case .unavailable: return "这个图标没有提供打开菜单的操作。"
        case .unconfirmed: return "应用未及时响应，请查看菜单是否已经打开。"
        case .fixed: return "这个系统图标的位置固定。"
        }
    }
}

@MainActor final class ItemInteraction {
    func click(_ item: MenuItem, layout: StatusLayout) async throws {
        guard let element = item.axElement else { throw InteractionFailure.unavailable }
        _ = try await verified(item, layout: layout)
        switch await Self.press(element) {
        case .success: return
        case .cannotComplete: throw InteractionFailure.unconfirmed
        case .actionUnsupported, .notImplemented: throw InteractionFailure.unavailable
        default: throw InteractionFailure.stale
        }
    }

    private nonisolated static func press(_ element: AXUIElement) async -> AXError {
        AXUIElementPerformAction(element, kAXPressAction as CFString)
    }

    /// Called once for the explicit drop/selection. A refresh can never write.
    func move(_ item: MenuItem, to section: ItemSection, in catalog: [MenuItem],
              layout: StatusLayout, access: MenuBarLayoutAccess) async throws {
        guard StatusLayout.usesHostedBar, let bundle = item.bundleID, item.ruleKey != nil,
              let owner = NSRunningApplication(processIdentifier: item.pid), owner.bundleIdentifier == bundle,
              let snapshot = layout.catalogLayout else { throw MenuOrderError.ambiguous }
        let identifier = try await verified(item, layout: layout)
        if let name = identifier?.lowercased(),
           ["com.apple.menuextra.clock", "com.apple.menuextra.controlcenter"].contains(name) ||
            name.hasPrefix("live-activity-pill") { throw InteractionFailure.fixed }
        guard NSApp.isActive, !owner.isTerminated, ItemCatalog.accessibilityPermission,
              snapshot == layout.catalogLayout else { throw MenuOrderError.changed }
        let single = catalog.filter { $0.bundleID == bundle }.count == 1
        try access.withTable { table in
            let weights = try table.weights()
            guard let edit = MenuOrder.edit(weights: weights, bundle: bundle, identifier: identifier,
                                            single: single, destination: section, permanent: snapshot.always != nil)
            else { throw MenuOrderError.ambiguous }
            if weights[edit.key] != edit.weight { try table.commit(edit, matching: weights) }
        }
    }

    func confirmed(_ item: MenuItem, layout: StatusLayout) async -> Bool {
        do { _ = try await verified(item, layout: layout); return true }
        catch { return false }
    }

    private func verified(_ item: MenuItem, layout: StatusLayout) async throws -> String? {
        let (rect, identifier) = try await Self.source(item)
        try Task.checkCancellation()
        guard let snapshot = layout.catalogLayout,
              let screen = NSScreen.screens.map({ StatusLayout.quartzRect($0.frame) }).first(where: { $0.contains(snapshot.divider) }),
              CatalogPolicy.section(of: rect, divider: snapshot.divider, alwaysDivider: snapshot.always,
                                    screen: screen, includeAlwaysHidden: true,
                                    excluding: snapshot.excluding) == item.physicalSection else {
            throw InteractionFailure.stale
        }
        return identifier
    }

    private nonisolated static func source(_ item: MenuItem) async throws -> (CGRect, String?) {
        guard ItemCatalog.accessibilityPermission else { throw InteractionFailure.permission }
        guard let element = item.axElement, StatusAccessibility.pid(of: element) == item.pid,
              let fresh = StatusAccessibility.snapshot(of: element, pid: item.pid),
              fresh.id == item.id, CatalogPolicy.samePosition(fresh.rect, item.rect),
              StatusAccessibility.hit(element, at: fresh.rect) else { throw InteractionFailure.stale }
        if let window = item.window {
            guard let windowRect = window.currentRect(), CatalogPolicy.samePosition(windowRect, fresh.rect)
            else { throw InteractionFailure.stale }
        }
        let hit = StatusAccessibility.identifier(at: fresh.rect, for: element)
        let system = ["com.apple.controlcenter", "com.apple.systemuiserver", "com.apple.MenuBarAgent"].contains(item.bundleID ?? "")
        let identifier = system ? hit ?? fresh.identifier : fresh.identifier
        guard identifier == item.identifier else { throw InteractionFailure.stale }
        return (fresh.rect, identifier)
    }
}
