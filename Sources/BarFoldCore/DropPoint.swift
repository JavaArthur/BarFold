import CoreGraphics

extension CatalogLayout {
    /// Aim inside BarFold's own slot on the desired side. A drop in empty
    /// space beyond the last status item can remove it from the bar.
    public func hostedDropPoint(for section: ItemSection, source: CGPoint,
                                slots: [CGRect], screen: CGRect) -> CGPoint? {
        guard slots.filter({ $0.contains(source) }).count == 1,
              let origin = slots.first(where: { $0.contains(source) }),
              abs(origin.midX - source.x) < 3, abs(origin.midY - source.y) < 3,
              screen.contains(origin), MenuGeometry.validTarget(origin, on: [screen]),
              screen.contains(divider), abs(source.y - divider.midY) < 3,
              !divider.contains(source), always?.contains(source) != true,
              !excluding.contains(where: { $0.contains(source) }) else { return nil }
        func verified(_ marker: CGRect) -> Bool {
            screen.contains(marker) && MenuGeometry.validTarget(marker, on: [screen]) &&
                slots.filter { CatalogPolicy.samePosition($0, marker) && abs($0.width - marker.width) < 3 }.count == 1
        }
        guard verified(divider), always.map(verified) ?? true else { return nil }
        let anchor: CGRect
        switch section {
        case .alwaysHidden:
            guard let always else { return nil }
            anchor = always
        case .hidden:
            anchor = divider
        case .visible:
            // Prefer the right side of the zero-length helper when paired.
            anchor = excluding.dropFirst().first { abs($0.minX - divider.maxX) < 3 } ?? divider
        }
        guard verified(anchor), anchor.width >= 8 else { return nil }
        let point = CGPoint(x: section == .visible ? anchor.maxX - 3 : anchor.minX + 3, y: source.y)
        guard anchor.contains(point), slots.filter({ $0.contains(point) }).count == 1,
              abs(point.x - source.x) > 5 else { return nil }
        return point
    }
}

extension MenuGeometry {
    /// Drop just across the requested boundary. A wide clock or text item can span
    /// the entire empty section, so its width must not determine the drop point.
    public static func dropPoint(for section: ItemSection, divider: CGRect, alwaysDivider: CGRect?, screen: CGRect) -> CGPoint? {
        guard validTarget(divider, on: [screen]), screen.contains(divider) else { return nil }
        if let alwaysDivider {
            guard validTarget(alwaysDivider, on: [screen]), screen.contains(alwaysDivider),
                  alwaysDivider.maxX <= divider.minX,
                  abs(alwaysDivider.midY - divider.midY) < 3 else { return nil }
        }

        let x: CGFloat
        switch section {
        case .visible:
            x = divider.maxX + 3
        case .hidden:
            if let alwaysDivider {
                // Adjacent dividers have a shared insertion edge but no visible gap.
                x = max(divider.minX - 3, (alwaysDivider.maxX + divider.minX) / 2)
            } else {
                x = divider.minX - 3
            }
        case .alwaysHidden:
            guard let alwaysDivider else { return nil }
            x = alwaysDivider.minX - 3
        }
        let destination = CGPoint(x: x, y: divider.midY)
        return screen.contains(destination) ? destination : nil
    }
}
