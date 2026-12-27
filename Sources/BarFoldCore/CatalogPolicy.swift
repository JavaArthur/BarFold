import CoreGraphics

public enum CatalogPolicy {
    public static func section(of rect: CGRect, divider: CGRect, alwaysDivider: CGRect?,
                               screen: CGRect, includeAlwaysHidden: Bool, excluding: [CGRect] = []) -> ItemSection? {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        guard MenuGeometry.validTarget(rect, on: [screen]), rect.minX >= screen.minX, rect.maxX <= screen.maxX,
              abs(rect.midY - divider.midY) < 12, !divider.contains(center),
              !excluding.contains(where: { $0.contains(center) }) else { return nil }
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

    /// AX can retain a previous frame after an icon moves. A live hosted slot
    /// or a direct hit suffices. Without a host, preserve the older visibility rule.
    public static func shouldListExtra(_ rect: CGRect, hostedFrames: [CGRect],
                                       requireHitWithoutHost: Bool, hit: @autoclosure () -> Bool) -> Bool {
        if hostedFrames.isEmpty { return !requireHitWithoutHost || hit() }
        return hostedFrames.contains { samePosition($0, rect) } || hit()
    }

    /// Prefer the owner over a matching host proxy. Two system processes can
    /// also report the same hosted button with distinct AX identifiers.
    public static func preferredIndices(_ candidates: [(id: String, rect: CGRect, isHost: Bool)]) -> [Int] {
        var seen = Set<String>()
        let unique = candidates.indices.filter { seen.insert(candidates[$0].id).inserted }
        let native = unique.filter { !candidates[$0].isHost }
        var hosts = [Int]()
        return unique.filter { index in
            let item = candidates[index]
            guard item.isHost else { return true }
            guard !native.contains(where: { samePosition(candidates[$0].rect, item.rect) }),
                  !hosts.contains(where: { samePosition(candidates[$0].rect, item.rect) }) else { return false }
            hosts.append(index)
            return true
        }
    }
}
