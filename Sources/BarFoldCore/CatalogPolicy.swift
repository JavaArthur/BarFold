import CoreGraphics

public enum CatalogPolicy {
    public static func section(of rect: CGRect, divider: CGRect, alwaysDivider: CGRect?,
                               screen: CGRect, includeAlwaysHidden: Bool) -> ItemSection? {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        guard MenuGeometry.validTarget(rect, on: [screen]), rect.minX >= screen.minX, rect.maxX <= screen.maxX,
              abs(rect.midY - divider.midY) < 12, !divider.contains(center) else { return nil }
        if let alwaysDivider {
            guard alwaysDivider.maxX <= divider.minX, !alwaysDivider.contains(center) else { return nil }
        }
        let section = MenuGeometry.section(item: rect, divider: divider, alwaysDivider: alwaysDivider)
        return section == .alwaysHidden && !includeAlwaysHidden ? nil : section
    }

    /// AX frames omit some padding included in the window frame.
    public static func samePosition(_ lhs: CGRect, _ rhs: CGRect) -> Bool {
        abs(lhs.midX - rhs.midX) < 3 && abs(lhs.midY - rhs.midY) < 3
    }

    /// Preserve distinct items owned by the same app. Suppress a host proxy only
    /// when the corresponding application actually reported an item there.
    public static func preferredIndices(_ candidates: [(id: String, rect: CGRect, isHost: Bool)]) -> [Int] {
        var seen = Set<String>()
        let unique = candidates.indices.filter { seen.insert(candidates[$0].id).inserted }
        let native = unique.filter { !candidates[$0].isHost }
        return unique.filter { index in
            let item = candidates[index]
            return !item.isHost || !native.contains { samePosition(candidates[$0].rect, item.rect) }
        }
    }
}
