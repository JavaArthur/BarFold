import CoreGraphics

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
