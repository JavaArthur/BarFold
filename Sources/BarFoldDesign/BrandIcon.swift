import AppKit

/// One vector mark for the app tile, settings header, and template status button.
public enum BrandIcon {
    public enum State { case folded, expanded, arranging }
    private static func mark(in rect: CGRect, state: State, color: NSColor) {
        let sx = rect.width / 20, sy = rect.height / 18
        func point(_ x: CGFloat, _ y: CGFloat) -> NSPoint { NSPoint(x: rect.minX + x * sx, y: rect.minY + y * sy) }
        let outline = NSBezierPath(roundedRect: NSRect(x: rect.minX + sx, y: rect.minY + 3.5 * sy, width: 18 * sx, height: 11 * sy), xRadius: 2.3 * sx, yRadius: 2.3 * sy)
        color.setStroke(); outline.lineWidth = 1.45 * sx; outline.stroke()
        let boundary = NSBezierPath(); boundary.lineWidth = 1.3 * sx; boundary.lineCapStyle = .round
        boundary.move(to: point(13.5, 6)); boundary.line(to: point(13.5, 12)); boundary.stroke()
        let arrow = NSBezierPath(); arrow.lineWidth = 1.65 * sx; arrow.lineCapStyle = .round; arrow.lineJoinStyle = .round
        switch state {
        case .folded:
            arrow.move(to: point(9.4, 6.5)); arrow.line(to: point(6.5, 9)); arrow.line(to: point(9.4, 11.5)); arrow.stroke()
        case .expanded:
            arrow.move(to: point(6.4, 6.5)); arrow.line(to: point(9.3, 9)); arrow.line(to: point(6.4, 11.5)); arrow.stroke()
        case .arranging:
            color.setFill()
            for x: CGFloat in [5, 8, 11] { NSBezierPath(ovalIn: CGRect(x: point(x, 8).x, y: point(x, 8).y, width: 1.4 * sx, height: 2 * sy)).fill() }
        }
    }
    public static func status(_ state: State) -> NSImage {
        let image = NSImage(size: NSSize(width: 20, height: 18), flipped: false) { rect in
            mark(in: rect, state: state, color: .black); return true
        }
        image.isTemplate = true
        return image
    }
    public static func appIcon(pixels: Int) -> NSImage {
        let image = NSImage(size: NSSize(width: pixels, height: pixels))
        image.lockFocus()
        drawTile(in: CGRect(x: 0, y: 0, width: pixels, height: pixels))
        image.unlockFocus()
        return image
    }
    public static func drawTile(in rect: CGRect) {
        let n = rect.width
        NSGraphicsContext.saveGraphicsState()
        let tile = NSBezierPath(roundedRect: rect.insetBy(dx: n * 0.05, dy: n * 0.05), xRadius: n * 0.205, yRadius: n * 0.205)
        let shadow = NSShadow(); shadow.shadowOffset = NSSize(width: 0, height: -n * 0.018); shadow.shadowBlurRadius = n * 0.025; shadow.shadowColor = NSColor.black.withAlphaComponent(0.18); shadow.set()
        NSColor(calibratedRed: 0.025, green: 0.20, blue: 0.24, alpha: 1).setFill(); tile.fill()
        NSGraphicsContext.restoreGraphicsState()
        NSGradient(starting: NSColor(calibratedRed: 0.035, green: 0.24, blue: 0.29, alpha: 1), ending: NSColor(calibratedRed: 0.08, green: 0.64, blue: 0.61, alpha: 1))!.draw(in: tile, angle: 55)
        NSColor.white.withAlphaComponent(0.16).setStroke(); tile.lineWidth = max(1, n * 0.009); tile.stroke()
        mark(in: CGRect(x: rect.minX + n * 0.16, y: rect.minY + n * 0.185, width: n * 0.68, height: n * 0.63), state: .folded, color: NSColor(calibratedWhite: 0.98, alpha: 1))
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
