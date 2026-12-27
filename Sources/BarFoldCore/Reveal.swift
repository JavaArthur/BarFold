import Foundation

/// macOS 27 drops a status item wider than half a display, including AppKit padding.
/// Two adjacent items below that limit push the items on the left out of the bar.
extension MenuGeometry {
    public static func splitBlockerLength(screenWidth: Double) -> Double {
        max(1, floor(screenWidth / 2) - 32)
    }
}

/// The pointer must leave the control before a manual fold can be undone by hover.
public struct HoverIntent {
    private var entered: TimeInterval?
    private var needsExit = false
    private var revealedAt: TimeInterval?

    public init() {}

    public mutating func cancel(untilExit: Bool = false) {
        entered = nil
        needsExit = untilExit
        revealedAt = nil
    }

    /// A click that lands just as hover opens the bar expresses the same
    /// intent. Only absorb that first release, never a later deliberate click.
    public mutating func consumeOpeningClick(now: TimeInterval) -> Bool {
        defer { revealedAt = nil }
        guard let revealedAt else { return false }
        return now >= revealedAt && now - revealedAt < 0.35
    }

    public mutating func sample(inside: Bool, blocked: Bool, now: TimeInterval, delay: TimeInterval) -> Bool {
        guard inside else { cancel(); return false }
        if blocked { cancel(untilExit: true) }
        guard !needsExit else { return false }
        guard let entered else { self.entered = now; return false }
        guard now - entered >= delay else { return false }
        cancel(untilExit: true)
        revealedAt = now
        return true
    }
}

/// Start the delay when the user leaves, rather than at expansion. Checking
/// only at the timer's expiry made a one-second setting feel instantaneous.
public struct CollapseIntent {
    private var outsideSince: TimeInterval?
    public init() {}
    public mutating func sample(blocked: Bool, now: TimeInterval, delay: TimeInterval) -> Bool {
        guard !blocked else { outsideSince = nil; return false }
        guard let outsideSince else { self.outsideSince = now; return false }
        return now - outsideSince >= delay
    }
}

public enum PaletteScope: String, CaseIterable {
    case all, hidden, visible, alwaysHidden

    public func includes(_ section: ItemSection, arranging: Bool) -> Bool {
        guard arranging || section != .alwaysHidden else { return false }
        switch self {
        case .all: return true
        case .hidden: return section == .hidden
        case .visible: return section == .visible
        case .alwaysHidden: return section == .alwaysHidden
        }
    }

    public static func matches(_ query: String, title: String, appName: String) -> Bool {
        let text = "\(title) \(appName)"
        return query.split(whereSeparator: \.isWhitespace).allSatisfy {
            text.localizedStandardContains(String($0))
        }
    }
}
