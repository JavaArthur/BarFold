import SwiftUI
import BarFoldCore

/// Static at rest. Dragging over a pool raises the waterline once.
struct PoolWater: View {
    let section: ItemSection
    let accent: Color
    let dark: Bool
    let active: Bool

    var body: some View {
        let highlight = section == .visible ? Color.mint : section == .hidden ? Color.cyan : Color.purple
        ZStack {
            dark ? Color(red: 0.10, green: 0.12, blue: 0.16) : Color.white
            LinearGradient(colors: [accent.opacity(dark ? 0.08 : 0.025), highlight.opacity(active ? 0.36 : dark ? 0.13 : 0.16)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
            ForEach(0..<3, id: \.self) { layer in
                let wave = Current(layer: CGFloat(layer), lift: active ? 1 : 0, inverted: section == .hidden)
                wave.fill(LinearGradient(colors: [accent.opacity(dark ? 0.08 : 0.09), highlight.opacity(0.05)],
                                         startPoint: .topTrailing, endPoint: .bottomLeading))
                wave.stroke(.white.opacity(dark ? 0.12 : 0.68), lineWidth: 1.1)
            }
        }
        .allowsHitTesting(false)
    }

    private struct Current: Shape {
        let layer: CGFloat
        var lift: CGFloat
        let inverted: Bool
        var animatableData: CGFloat {
            get { lift }
            set { lift = newValue }
        }
        func path(in rect: CGRect) -> Path {
            func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
                CGPoint(x: (inverted ? 1 - x : x) * rect.width, y: y * rect.height)
            }
            let crest = 0.60 + layer * 0.115 - lift * 0.22
            let drift = layer * 0.09 + lift * 0.13
            var path = Path()
            path.move(to: point(-0.05, 1.04 - drift * 0.9))
            let middle = 0.95 - drift * 0.25
            path.addCurve(to: point(0.48, middle),
                          control1: point(0.13, 0.62 + drift), control2: point(0.30, middle + 0.035))
            path.addCurve(to: point(1.05, crest), control1: point(0.66, middle - 0.035),
                          control2: point(0.84, 0.45 + drift - lift * 0.25))
            path.addLine(to: point(1.05, 1.2))
            path.addLine(to: point(-0.05, 1.2))
            path.closeSubpath()
            return path
        }
    }
}
