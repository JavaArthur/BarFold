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
        guard let children = attribute(kAXChildrenAttribute, of: menu) as? [AXUIElement] else { return [] }
        for child in children { AXUIElementSetMessagingTimeout(child, 0.08) }
        return children
    }

    static func pid(of element: AXUIElement) -> pid_t? {
        var pid: pid_t = 0
        return AXUIElementGetPid(element, &pid) == .success ? pid : nil
    }

    static func identity(of element: AXUIElement, pid: pid_t) -> String {
        // Some applications omit AXIdentifier or reuse it for every status item.
        let identifier = attribute(kAXIdentifierAttribute, of: element) as? String ?? ""
        return "ax:\(pid):\(CFHash(element)):\(identifier)"
    }

    static func title(of element: AXUIElement) -> String? {
        for key in [kAXTitleAttribute, kAXDescriptionAttribute, kAXHelpAttribute] {
            if let value = attribute(key, of: element) as? String {
                let text = value.trimmingCharacters(in: .whitespacesAndNewlines)
                if !text.isEmpty { return text }
            }
        }
        return nil
    }

    static func rect(of element: AXUIElement) -> CGRect? {
        guard let position = attribute(kAXPositionAttribute, of: element),
              let size = attribute(kAXSizeAttribute, of: element),
              CFGetTypeID(position) == AXValueGetTypeID(), CFGetTypeID(size) == AXValueGetTypeID() else { return nil }
        var point = CGPoint.zero
        var dimensions = CGSize.zero
        guard AXValueGetValue(unsafeBitCast(position, to: AXValue.self), .cgPoint, &point),
              AXValueGetValue(unsafeBitCast(size, to: AXValue.self), .cgSize, &dimensions) else { return nil }
        return CGRect(origin: point, size: dimensions)
    }

    static func hit(_ target: AXUIElement, at rect: CGRect) -> Bool {
        var result: AXUIElement?
        guard AXUIElementCopyElementAtPosition(AXUIElementCreateSystemWide(), Float(rect.midX), Float(rect.midY),
                                               &result) == .success, let result else { return false }
        if CFEqual(result, target) { return true }
        // A menu extra may expose its image or label as the hit-tested child.
        AXUIElementSetMessagingTimeout(result, 0.08)
        guard let parent = element(attribute(kAXParentAttribute, of: result)) else { return false }
        return CFEqual(parent, target)
    }
}
