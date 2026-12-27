import AppKit

/// The same fold and fixed edge at menu-bar and application-icon scales.
public enum BrandIcon {
    public enum State { case folded, expanded, arranging, done }

    private static func template(width: CGFloat = 20, draw: @escaping (NSRect) -> Void) -> NSImage {
        let image = NSImage(size: NSSize(width: width, height: 18), flipped: false) { rect in
            NSColor.black.set()
            draw(rect)
            return true
        }
        image.isTemplate = true
        return image
    }

    private static func line(_ points: [CGPoint], width: CGFloat) {
        let path = NSBezierPath()
        path.move(to: points[0])
        for point in points.dropFirst() { path.line(to: point) }
        path.lineCapStyle = .round
        path.lineJoinStyle = .round
        path.lineWidth = width
        path.stroke()
    }

    public static func status(_ state: State) -> NSImage {
        template { _ in
            switch state {
            case .folded, .expanded:
                let outside: CGFloat = state == .folded ? 10 : 4
                let tip: CGFloat = state == .folded ? 4 : 10
                line([CGPoint(x: outside, y: 14.5), CGPoint(x: tip, y: 9), CGPoint(x: outside, y: 3.5)], width: 2.6)
                line([CGPoint(x: 16, y: 3.5), CGPoint(x: 16, y: 14.5)], width: 2.4)
            case .arranging:
                for x in [3, 10, 17] {
                    NSBezierPath(ovalIn: CGRect(x: CGFloat(x) - 1.9, y: 7.1, width: 3.8, height: 3.8)).fill()
                }
            case .done:
                line([CGPoint(x: 3.5, y: 9), CGPoint(x: 8, y: 4.5), CGPoint(x: 16.5, y: 14)], width: 2.4)
            }
        }
    }

    public static func separator(permanent: Bool, compact: Bool = false) -> NSImage {
        template(width: compact ? 7 : 20) { rect in
            if !compact {
                line([CGPoint(x: 7, y: 13), CGPoint(x: 3, y: 9), CGPoint(x: 7, y: 5)], width: 1.9)
                line([CGPoint(x: 3.5, y: 9), CGPoint(x: 12, y: 9)], width: 1.9)
            }
            let x = rect.maxX - 3.5
            if permanent {
                for y: CGFloat in [3, 9, 15] {
                    line([CGPoint(x: x, y: y - 1.1), CGPoint(x: x, y: y + 1.1)], width: 2.5)
                }
            } else {
                line([CGPoint(x: x, y: 1.8), CGPoint(x: x, y: 16.2)], width: 2.6)
            }
        }
    }

    public static func appIcon(pixels: Int) -> NSImage {
        NSImage(size: NSSize(width: pixels, height: pixels), flipped: false) { rect in
            drawTile(in: rect)
            return true
        }
    }

    public static func drawTile(in rect: CGRect) {
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        let scale = rect.width / 100
        let transform = NSAffineTransform()
        transform.translateX(by: rect.minX, yBy: rect.minY)
        transform.scale(by: scale)
        transform.concat()
        func color(_ rgb: Int, _ alpha: CGFloat = 1) -> NSColor {
            NSColor(srgbRed: CGFloat(rgb >> 16) / 255, green: CGFloat(rgb >> 8 & 255) / 255,
                    blue: CGFloat(rgb & 255) / 255, alpha: alpha)
        }
        func fill(_ shape: NSBezierPath, _ colors: [Int], angle: CGFloat) {
            NSGradient(colors: colors.map { color($0) })?.draw(in: shape, angle: angle)
        }
        func shadow(_ shape: NSBezierPath, blur: CGFloat, offset: CGFloat, alpha: CGFloat) {
            NSGraphicsContext.saveGraphicsState()
            let shadow = NSShadow()
            shadow.shadowOffset = NSSize(width: 0, height: -offset * scale)
            shadow.shadowBlurRadius = blur * scale
            shadow.shadowColor = color(0x001c28, alpha)
            shadow.set()
            color(0x06282f).setFill()
            shape.fill()
            NSGraphicsContext.restoreGraphicsState()
        }
        let tile = NSBezierPath(roundedRect: NSRect(x: 5, y: 5, width: 90, height: 90), xRadius: 21, yRadius: 21)
        shadow(tile, blur: 3, offset: 1.8, alpha: 0.26)
        fill(tile, [0x09263b, 0x064857, 0x0e8f90], angle: 118)
        tile.addClip()
        NSGradient(starting: color(0x71fff0, 0.48), ending: color(0x15b5ae, 0))?
            .draw(fromCenter: NSPoint(x: 23, y: 99), radius: 0, toCenter: NSPoint(x: 23, y: 99), radius: 68, options: [])
        tile.lineWidth = 1.5
        color(0xffffff, 0.23).setStroke()
        tile.stroke()

        // Two continuous faces meet at a single crease. Coordinates are in a 100-point tile.
        let lower = NSBezierPath()
        lower.move(to: CGPoint(x: 21, y: 50))
        lower.curve(to: CGPoint(x: 24, y: 43), controlPoint1: CGPoint(x: 21, y: 47), controlPoint2: CGPoint(x: 22, y: 45))
        lower.line(to: CGPoint(x: 44, y: 24))
        lower.curve(to: CGPoint(x: 51, y: 21), controlPoint1: CGPoint(x: 46, y: 22), controlPoint2: CGPoint(x: 48, y: 21))
        lower.line(to: CGPoint(x: 61, y: 21))
        lower.curve(to: CGPoint(x: 64, y: 28), controlPoint1: CGPoint(x: 66, y: 21), controlPoint2: CGPoint(x: 67, y: 25))
        lower.line(to: CGPoint(x: 41, y: 50))
        lower.line(to: CGPoint(x: 31, y: 59))
        lower.close()
        let upper = NSBezierPath()
        upper.move(to: CGPoint(x: 24, y: 43))
        upper.curve(to: CGPoint(x: 24, y: 57), controlPoint1: CGPoint(x: 20, y: 47), controlPoint2: CGPoint(x: 20, y: 53))
        upper.line(to: CGPoint(x: 44, y: 76))
        upper.curve(to: CGPoint(x: 51, y: 79), controlPoint1: CGPoint(x: 46, y: 78), controlPoint2: CGPoint(x: 48, y: 79))
        upper.line(to: CGPoint(x: 61, y: 79))
        upper.curve(to: CGPoint(x: 64, y: 72), controlPoint1: CGPoint(x: 66, y: 79), controlPoint2: CGPoint(x: 67, y: 75))
        upper.line(to: CGPoint(x: 41, y: 50))
        upper.curve(to: CGPoint(x: 24, y: 43), controlPoint1: CGPoint(x: 35, y: 44), controlPoint2: CGPoint(x: 29, y: 40))
        upper.close()
        let edge = NSBezierPath(roundedRect: CGRect(x: 70, y: 27, width: 9, height: 46), xRadius: 4.5, yRadius: 4.5)
        for shape in [lower, upper, edge] { shadow(shape, blur: 4, offset: 2, alpha: 0.30) }
        fill(lower, [0x71ffdd, 0x24d8c8, 0x086575], angle: 115)
        fill(upper, [0x8ef0e5, 0xe2fffc, 0xffffff], angle: 60)
        fill(edge, [0x5bdccf, 0xeefffc], angle: 95)
    }
    public static func png(pixels: Int) -> Data? {
        // Explicit pixel backing makes iconutil inputs deterministic on Retina and non-Retina hosts.
        guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
              let context = NSGraphicsContext(bitmapImageRep: bitmap) else { return nil }
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = context
        drawTile(in: CGRect(x: 0, y: 0, width: pixels, height: pixels))
        context.flushGraphics(); NSGraphicsContext.restoreGraphicsState()
        return bitmap.representation(using: .png, properties: [:])
    }
}
