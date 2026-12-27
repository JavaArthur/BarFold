import AppKit
import ApplicationServices
import Foundation

enum StatusAccessibility {
    private static func attribute(_ key: String, of element: AXUIElement) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, key as CFString, &value) == .success else { return nil }
        return value
    }

    private static func element(_ value: CFTypeRef?) -> AXUIElement? {
        guard let value, CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return unsafeBitCast(value, to: AXUIElement.self)
    }

    static func extras(pid: pid_t) -> [AXUIElement] {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.08)
        guard let menu = element(attribute(kAXExtrasMenuBarAttribute, of: app)) else { return [] }
        AXUIElementSetMessagingTimeout(menu, 0.08)
        var children = attribute(kAXChildrenAttribute, of: menu) as? [AXUIElement] ?? []
        if children.isEmpty {
            children = attribute(kAXVisibleChildrenAttribute, of: menu) as? [AXUIElement] ?? []
        }
        for child in children { AXUIElementSetMessagingTimeout(child, 0.08) }
        return children
    }

    static func pid(of element: AXUIElement) -> pid_t? {
        var pid: pid_t = 0
        return AXUIElementGetPid(element, &pid) == .success ? pid : nil
    }

    /// The merged menu-bar window exposes the current slots as direct AX children.
    /// Keep only geometry, never names or actions, from the hosting process.
    static func hostedBarFrames(screen: CGRect, divider: CGRect) -> [CGRect] {
        guard AXIsProcessTrusted(),
              let host = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.MenuBarAgent").first,
              host.processIdentifier > 0 else { return [] }
        let app = AXUIElementCreateApplication(host.processIdentifier)
        AXUIElementSetMessagingTimeout(app, 0.08)
        guard let windows = attribute(kAXWindowsAttribute, of: app) as? [AXUIElement] else { return [] }
        var frames: [CGRect] = []
        for window in windows {
            if Task.isCancelled { return [] }
            AXUIElementSetMessagingTimeout(window, 0.08)
            guard let children = attribute(kAXChildrenAttribute, of: window) as? [AXUIElement] else { continue }
            for child in children {
                if Task.isCancelled { return [] }
                AXUIElementSetMessagingTimeout(child, 0.08)
                guard let frame = rect(of: child), frame.width > 0, frame.height > 0,
                      abs(frame.midY - divider.midY) < 12,
                      screen.contains(CGPoint(x: frame.midX, y: frame.midY)) else { continue }
                frames.append(frame)
            }
        }
        return frames
    }

    static func identity(of element: AXUIElement, pid: pid_t) -> String {
        let identifier = attribute(kAXIdentifierAttribute, of: element) as? String ?? ""
        return identity(of: element, pid: pid, identifier: identifier)
    }

    private static func identity(of element: AXUIElement, pid: pid_t, identifier: String) -> String {
        // Some applications omit AXIdentifier or reuse it for every status item.
        return "ax:\(pid):\(CFHash(element)):\(identifier)"
    }

    /// Fetch geometry, identity and text in one IPC round trip per extra.
    /// Unsupported attributes can be AXError objects in a successful reply.
    static func snapshot(of element: AXUIElement, pid: pid_t) -> (id: String, rect: CGRect, title: String?, identifier: String?)? {
        let keys = [kAXPositionAttribute, kAXSizeAttribute, kAXIdentifierAttribute,
                    kAXTitleAttribute, kAXDescriptionAttribute, kAXHelpAttribute]
        var response: CFArray?
        let error = AXUIElementCopyMultipleAttributeValues(element, keys as CFArray, [], &response)
        let values: [AnyObject]
        if error == .success, let list = response as? [AnyObject], list.count == keys.count {
            values = list
        } else {
            guard error != .cannotComplete, !Task.isCancelled else { return nil }
            values = keys.map { attribute($0, of: element) ?? NSNull() }
        }
        guard let rect = rect(position: values[0], size: values[1]) else { return nil }
        let id = identity(of: element, pid: pid, identifier: values[2] as? String ?? "")
        let title = values.dropFirst(3).lazy.compactMap { ($0 as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first { !$0.isEmpty }
        return (id, rect, title, values[2] as? String)
    }

    static func rect(of element: AXUIElement) -> CGRect? {
        guard let position = attribute(kAXPositionAttribute, of: element),
              let size = attribute(kAXSizeAttribute, of: element) else { return nil }
        return rect(position: position, size: size)
    }

    private static func rect(position: CFTypeRef, size: CFTypeRef) -> CGRect? {
        guard CFGetTypeID(position) == AXValueGetTypeID(), CFGetTypeID(size) == AXValueGetTypeID() else { return nil }
        var point = CGPoint.zero
        var dimensions = CGSize.zero
        guard AXValueGetValue(unsafeBitCast(position, to: AXValue.self), .cgPoint, &point),
              AXValueGetValue(unsafeBitCast(size, to: AXValue.self), .cgSize, &dimensions) else { return nil }
        return CGRect(origin: point, size: dimensions)
    }

    static func hit(_ target: AXUIElement, at rect: CGRect) -> Bool {
        hitElement(target, at: rect) != nil
    }

    static func identifier(at rect: CGRect, for target: AXUIElement) -> String? {
        guard let element = hitElement(target, at: rect) else { return nil }
        return attribute(kAXIdentifierAttribute, of: element) as? String
    }

    private static func hitElement(_ target: AXUIElement, at rect: CGRect) -> AXUIElement? {
        var result: AXUIElement?
        guard AXUIElementCopyElementAtPosition(AXUIElementCreateSystemWide(), Float(rect.midX), Float(rect.midY),
                                               &result) == .success, let result else { return nil }
        if CFEqual(result, target) { return result }
        // A menu extra may expose its image or label as the hit-tested child.
        AXUIElementSetMessagingTimeout(result, 0.08)
        guard let parent = element(attribute(kAXParentAttribute, of: result)) else { return nil }
        return CFEqual(parent, target) ? result : nil
    }
}
