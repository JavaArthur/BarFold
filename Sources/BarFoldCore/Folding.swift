import Foundation
import CoreGraphics

public enum FoldMode: String, Codable {
    case collapsed, expanded, allVisible, manual
    public var showsAllSections: Bool { self == .allVisible || self == .manual }
    public var afterClosingPalette: Self { self == .allVisible ? .expanded : self }
}
public enum PrimaryAction: String, Codable, CaseIterable { case fold, palette }
public enum ItemSection: String, Codable, CaseIterable { case visible, hidden, alwaysHidden }

public struct FoldState: Equatable {
    public private(set) var mode: FoldMode = .expanded
    public private(set) var generation: UInt = 0
    public private(set) var holdCount = 0
    public init() {}
    public mutating func set(_ mode: FoldMode) { self.mode = mode; generation &+= 1 }
    public mutating func toggle() { set(mode == .collapsed ? .expanded : .collapsed) }
    public mutating func beginHold() { holdCount += 1; generation &+= 1 }
    public mutating func endHold() { holdCount = max(0, holdCount - 1); generation &+= 1 }
    public func mayAutoCollapse(ticket: UInt) -> Bool {
        ticket == generation && mode != .collapsed && mode != .manual && holdCount == 0
    }
}

public enum MenuGeometry {
    public static func blockerLength(screenWidths: [Double]) -> Double {
        max(5000, screenWidths.filter { $0.isFinite && $0 > 0 }.reduce(0, +) + 1000)
    }
    public static func section(item: CGRect, divider: CGRect, alwaysDivider: CGRect?) -> ItemSection {
        if let alwaysDivider, item.midX < alwaysDivider.maxX { return .alwaysHidden }
        return item.midX < divider.maxX ? .hidden : .visible
    }
    public static func validTarget(_ rect: CGRect, on screens: [CGRect]) -> Bool {
        guard rect.width >= 4, rect.width <= 200, rect.height >= 8, rect.height <= 80,
              [rect.minX, rect.minY, rect.width, rect.height].allSatisfy({ $0.isFinite }) else { return false }
        return screens.contains { $0.contains(CGPoint(x: rect.midX, y: rect.midY)) }
    }
}

public struct Preferences: Codable, Equatable {
    public var version = 1
    public var autoCollapseSeconds: Double = 8
    public var launchCollapsed = false
    public var alwaysHiddenEnabled = false
    public var hoverToExpand = false
    public var hoverDelay: Double = 0.4
    public var thumbnailsEnabled = false
    public var shortcutEnabled = true
    public var shortcutKeyCode: UInt32 = 11 // B
    public var shortcutModifiers: UInt32 = 0x900 // option + command (Carbon)
    public var setupCompleted = false
    public var primaryAction: PrimaryAction = .fold
    public var palettePinned = false
    public var paletteAutoRefresh = true
    public var sectionRules: [String: ItemSection] = [:]
    public var shortcutDisplayKey: String? = nil
    public init() {}
    private enum CodingKeys: String, CodingKey {
        case version, autoCollapseSeconds, launchCollapsed, alwaysHiddenEnabled, hoverToExpand, thumbnailsEnabled
        case shortcutEnabled, shortcutKeyCode, shortcutModifiers, setupCompleted
        case hoverDelay, primaryAction, palettePinned, paletteAutoRefresh, shortcutDisplayKey, sectionRules
    }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = try c.decode(Int.self, forKey: .version)
        autoCollapseSeconds = try c.decode(Double.self, forKey: .autoCollapseSeconds)
        launchCollapsed = try c.decode(Bool.self, forKey: .launchCollapsed)
        alwaysHiddenEnabled = try c.decode(Bool.self, forKey: .alwaysHiddenEnabled)
        hoverToExpand = try c.decode(Bool.self, forKey: .hoverToExpand)
        thumbnailsEnabled = try c.decode(Bool.self, forKey: .thumbnailsEnabled)
        shortcutEnabled = try c.decode(Bool.self, forKey: .shortcutEnabled)
        shortcutKeyCode = try c.decode(UInt32.self, forKey: .shortcutKeyCode)
        shortcutModifiers = try c.decode(UInt32.self, forKey: .shortcutModifiers)
        setupCompleted = try c.decode(Bool.self, forKey: .setupCompleted)
        // Additive v1 migration: preserve old behavior and default only newly introduced fields.
        hoverDelay = try c.decodeIfPresent(Double.self, forKey: .hoverDelay) ?? 0.4
        primaryAction = try c.decodeIfPresent(PrimaryAction.self, forKey: .primaryAction) ?? .fold
        palettePinned = try c.decodeIfPresent(Bool.self, forKey: .palettePinned) ?? false
        paletteAutoRefresh = try c.decodeIfPresent(Bool.self, forKey: .paletteAutoRefresh) ?? true
        sectionRules = try c.decodeIfPresent([String: ItemSection].self, forKey: .sectionRules) ?? [:]
        shortcutDisplayKey = try c.decodeIfPresent(String.self, forKey: .shortcutDisplayKey)
    }
    public func validated() throws -> Preferences {
        guard version == 1 else { throw ConfigurationError.unsupportedVersion }
        guard autoCollapseSeconds.isFinite, (0...300).contains(autoCollapseSeconds),
              (0.15...2).contains(hoverDelay), shortcutKeyCode <= 127,
              (shortcutDisplayKey?.count ?? 0) <= 16,
              !shortcutEnabled || ShortcutPolicy.isValid(key: shortcutKeyCode, modifiers: shortcutModifiers) else {
            throw ConfigurationError.invalidValues
        }
        return self
    }
}
public enum ConfigurationError: Error { case unsupportedVersion, invalidValues }

public final class PreferencesStore {
    public let url: URL
    public private(set) var isWritable = true
    public init(url: URL) { self.url = url }
    public func load() throws -> Preferences {
        guard FileManager.default.fileExists(atPath: url.path) else { return Preferences() }
        do { return try JSONDecoder().decode(Preferences.self, from: Data(contentsOf: url)).validated() }
        catch { isWritable = false; throw error }
    }
    public func save(_ preferences: Preferences) throws {
        guard isWritable else { throw ConfigurationError.invalidValues }
        _ = try preferences.validated()
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder(); encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(preferences).write(to: url, options: .atomic)
    }
}

public enum ShortcutPolicy {
    public static func isValid(key: UInt32, modifiers: UInt32) -> Bool {
        key <= 127 && !(54...63).contains(key) && modifiers & ~UInt32(0x1b00) == 0 && modifiers & 0x1900 != 0
    }
    public static func label(key: UInt32, modifiers: UInt32, displayKey: String?) -> String {
        let prefix = [(UInt32(0x1000), "⌃"), (0x800, "⌥"), (0x200, "⇧"), (0x100, "⌘")]
            .filter { modifiers & $0.0 != 0 }.map { $0.1 }.joined()
        let known: [UInt32: String] = [11: "B", 49: "空格", 46: "M", 36: "↩", 48: "⇥", 51: "⌫", 53: "⎋", 123: "←", 124: "→", 125: "↓", 126: "↑"]
        return prefix + (displayKey ?? known[key] ?? "快捷键")
    }
}
public enum PaletteRefreshPolicy {
    public static func shouldRefresh(enabled: Bool, visible: Bool, occluded: Bool, operating: Bool, refreshing: Bool) -> Bool {
        enabled && visible && !occluded && !operating && !refreshing
    }
}
