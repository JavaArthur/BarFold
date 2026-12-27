import Foundation
import CoreGraphics
import BarFoldCore

var total = 0
var failures = 0
func check(_ name: String, _ body: () throws -> Bool) {
    total += 1
    do {
        if try body() { print("PASS \(name)") }
        else { failures += 1; print("FAIL \(name)") }
    } catch { failures += 1; print("FAIL \(name): \(error)") }
}
check("stale timer cannot collapse a newer expansion") {
    var state = FoldState(); let old = state.generation
    state.set(.collapsed); state.set(.expanded)
    return !state.mayAutoCollapse(ticket: old) && state.mayAutoCollapse(ticket: state.generation)
}
check("multiple windows hold independently") {
    var state = FoldState(); state.beginHold(); state.beginHold(); state.endHold()
    guard !state.mayAutoCollapse(ticket: state.generation) else { return false }
    state.endHold(); return state.mayAutoCollapse(ticket: state.generation)
}
check("closing a hold invalidates previously scheduled callbacks") {
    var state = FoldState(); let old = state.generation; state.beginHold(); state.endHold()
    return !state.mayAutoCollapse(ticket: old)
}
check("toggle from arrange collapses; next toggle keeps always-hidden section closed") {
    var state = FoldState(); state.set(.allVisible); state.toggle()
    guard state.mode == .collapsed else { return false }
    state.toggle(); return state.mode == .expanded
}
check("manual arrangement outlives all rehide timers, including after closing settings") {
    var state = FoldState()
    let previous = state.generation
    state.set(.manual)
    state.beginHold()
    state.endHold()
    return !state.mayAutoCollapse(ticket: previous) && !state.mayAutoCollapse(ticket: state.generation)
}
check("closing a temporary palette preserves only an explicit manual arrangement") {
    FoldMode.manual.afterClosingPalette == .manual && FoldMode.allVisible.afterClosingPalette == .expanded &&
        FoldMode.collapsed.afterClosingPalette == .collapsed && FoldMode.expanded.afterClosingPalette == .expanded
}
check("done folds both sections and the next expansion can rehide normally") {
    var state = FoldState()
    state.set(.manual)
    guard state.mode.showsAllSections else { return false }
    state.toggle()
    guard state.mode == .collapsed && !state.mode.showsAllSections else { return false }
    state.toggle()
    return state.mode == .expanded && !state.mode.showsAllSections && state.mayAutoCollapse(ticket: state.generation)
}
check("hover expands once after the configured dwell time") {
    var hover = HoverIntent()
    return !hover.sample(inside: true, blocked: false, now: 0, delay: 0.75) &&
        !hover.sample(inside: true, blocked: false, now: 0.74, delay: 0.75) &&
        hover.sample(inside: true, blocked: false, now: 0.75, delay: 0.75) &&
        !hover.sample(inside: true, blocked: false, now: 2, delay: 0.75)
}
check("only the first click immediately after hover opening is absorbed") {
    var hover = HoverIntent()
    return !hover.consumeOpeningClick(now: 0) &&
        !hover.sample(inside: true, blocked: false, now: 0.5, delay: 0.5) &&
        hover.sample(inside: true, blocked: false, now: 1, delay: 0.5) &&
        hover.consumeOpeningClick(now: 1.1) && !hover.consumeOpeningClick(now: 1.2)
}
check("a delayed click or a click after cancelling hover can still fold the bar") {
    var hover = HoverIntent()
    _ = hover.sample(inside: true, blocked: false, now: 0, delay: 0.5)
    guard hover.sample(inside: true, blocked: false, now: 0.5, delay: 0.5) else { return false }
    var cancelled = hover
    cancelled.cancel()
    var exited = hover
    _ = exited.sample(inside: false, blocked: false, now: 0.55, delay: 0.5)
    return !hover.consumeOpeningClick(now: 0.9) && !cancelled.consumeOpeningClick(now: 0.6) &&
        !exited.consumeOpeningClick(now: 0.6)
}
check("auto-collapse waits a full interval after the pointer leaves the menu bar") {
    var collapse = CollapseIntent()
    return !collapse.sample(blocked: true, now: 0, delay: 1) &&
        !collapse.sample(blocked: true, now: 8, delay: 1) &&
        !collapse.sample(blocked: false, now: 9, delay: 1) &&
        !collapse.sample(blocked: false, now: 9.99, delay: 1) &&
        collapse.sample(blocked: false, now: 10, delay: 1)
}
check("returning to the bar before timeout restarts the entire countdown on next exit") {
    var collapse = CollapseIntent()
    return !collapse.sample(blocked: false, now: 0, delay: 3) &&
        !collapse.sample(blocked: true, now: 2.9, delay: 3) &&
        !collapse.sample(blocked: false, now: 3, delay: 3) &&
        !collapse.sample(blocked: false, now: 5.99, delay: 3) &&
        collapse.sample(blocked: false, now: 6, delay: 3)
}
check("leaving or cancelling a partial hover discards elapsed time") {
    var hover = HoverIntent()
    _ = hover.sample(inside: true, blocked: false, now: 0, delay: 0.5)
    _ = hover.sample(inside: false, blocked: false, now: 0.3, delay: 0.5)
    guard !hover.sample(inside: true, blocked: false, now: 1, delay: 0.5) else { return false }
    hover.cancel()
    return !hover.sample(inside: true, blocked: false, now: 2, delay: 0.5) &&
        hover.sample(inside: true, blocked: false, now: 2.5, delay: 0.5)
}
check("manual fold and dragging both suppress hover until the pointer exits") {
    for dragging in [true, false] {
        var hover = HoverIntent()
        _ = hover.sample(inside: true, blocked: false, now: 0, delay: 0.5)
        if dragging {
            guard !hover.sample(inside: true, blocked: true, now: 1, delay: 0.5) else { return false }
        } else { hover.cancel(untilExit: true) }
        guard !hover.sample(inside: true, blocked: false, now: 2, delay: 0.5),
              !hover.sample(inside: true, blocked: false, now: 3, delay: 0.5),
              !hover.sample(inside: false, blocked: false, now: 4, delay: 0.5),
              !hover.sample(inside: true, blocked: false, now: 5, delay: 0.5),
              hover.sample(inside: true, blocked: false, now: 5.5, delay: 0.5) else { return false }
    }
    return true
}
check("blocker spans large multi-display desktops") { MenuGeometry.blockerLength(screenWidths: [6016, 3840]) > 9856 }
check("invalid screen dimensions do not poison layout") { MenuGeometry.blockerLength(screenWidths: [.nan, .infinity, -1, 1920]) == 5000 }
check("macOS 27 split blockers fit with padding and together occupy most of the display") {
    [1024.0, 1512, 1921, 3840, 6016].allSatisfy { width in
        let length = MenuGeometry.splitBlockerLength(screenWidth: width)
        return length + 24 < width / 2 && 2 * length > width * 0.93
    }
}
let divider = CGRect(x: 800, y: 0, width: 22, height: 24)
let permanent = CGRect(x: 500, y: 0, width: 22, height: 24)
let screen = CGRect(x: 0, y: 0, width: 1920, height: 1080)
check("a hosted pool drop targets the requested label even when the other spacer has split") {
    func slot(_ x: Int, _ width: Int) -> CGRect { CGRect(x: x, y: 0, width: width, height: 30) }
    let slots = [slot(1426,100), slot(1526,34), slot(1560,38), slot(1598,16),
                 slot(1794,76), slot(1870,16), slot(1886,44), slot(2285,72)]
    guard let layout = CatalogLayout(divider: slots[4], always: slots[0], requiresAlways: true,
                                     control: slots[7], pads: [slots[5], slots[3]]) else { return false }
    let display = CGRect(x: 0, y: 0, width: 2560, height: 1440)
    func drop(_ section: ItemSection, _ index: Int) -> CGPoint? {
        layout.hostedDropPoint(for: section, source: CGPoint(x: slots[index].midX, y: 15), slots: slots, screen: display)
    }
    return [1, 2, 6].allSatisfy { drop(.alwaysHidden, $0) == CGPoint(x: 1429, y: 15) } &&
        drop(.hidden, 6) == CGPoint(x: 1797, y: 15) && drop(.visible, 2) == CGPoint(x: 1883, y: 15) &&
        [0,3,4,5,7].allSatisfy { drop(.hidden, $0) == nil }
}
check("no pointer drag with a stale, overlapping, unverified or missing system slot") {
    let source = CGRect(x: 850, y: 0, width: 32, height: 24)
    let control = CGRect(x: 920, y: 0, width: 40, height: 24)
    guard let layout = CatalogLayout(divider: divider, always: nil, requiresAlways: false, control: control)
    else { return false }
    let cases = [[source], [divider], [divider, source, source.offsetBy(dx: 5, dy: 0)],
                 [divider, source.offsetBy(dx: 6, dy: 0)], [divider, divider, source]]
    let point = CGPoint(x: source.midX, y: source.midY)
    return cases.allSatisfy { layout.hostedDropPoint(for: .hidden, source: point, slots: $0, screen: screen) == nil } &&
        layout.hostedDropPoint(for: .alwaysHidden, source: point, slots: [source,divider], screen: screen) == nil
}
check("two icons dropped between the always label and its helper stay in the folded pool") {
    func slot(_ left: Int, _ right: Int) -> CGRect {
        CGRect(x: left, y: 0, width: right - left, height: 30)
    }
    // The visible label ends at 1526, the transparent helper starts at 1598.
    let primary = slot(1794, 1870), deep = slot(1426, 1526), control = slot(2285, 2357)
    let pads = [slot(1870, 1886), slot(1598, 1614)]
    guard let layout = CatalogLayout(divider: primary, always: deep, requiresAlways: true,
                                     control: control, pads: pads) else { return false }
    let icons = [slot(1390, 1426), slot(1526, 1560), slot(1560, 1598), slot(1614, 1648), slot(1886, 1930)]
    let result = (icons + pads + [primary, deep, control]).compactMap {
        CatalogPolicy.section(of: $0, divider: layout.divider, alwaysDivider: layout.always,
                              screen: CGRect(x: 0, y: 0, width: 2560, height: 1440),
                              includeAlwaysHidden: true, excluding: layout.excluding)
    }
    return result == [.alwaysHidden, .hidden, .hidden, .hidden, .visible]
}
check("icons inside a detached ordinary pair stay visible and pads remain excluded") {
    let pad = CGRect(x: 860, y: 0, width: 16, height: 24)
    let control = CGRect(x: 920, y: 0, width: 40, height: 24)
    guard let layout = CatalogLayout(divider: divider, always: nil, requiresAlways: false,
                                     control: control, pads: [pad]) else { return false }
    let icons = [CGRect(x: 822, y: 0, width: 38, height: 24), pad, control]
    return icons.compactMap {
        CatalogPolicy.section(of: $0, divider: layout.divider, alwaysDivider: layout.always,
                              screen: screen, includeAlwaysHidden: false, excluding: layout.excluding)
    } == [.visible]
}
check("a missing, reversed or cross-row marker never becomes an empty catalog") {
    let control = CGRect(x: 920, y: 0, width: 40, height: 24)
    return CatalogLayout(divider: nil, always: permanent, requiresAlways: true, control: control) == nil &&
        CatalogLayout(divider: divider, always: nil, requiresAlways: true, control: control) == nil &&
        CatalogLayout(divider: permanent, always: divider, requiresAlways: true, control: control) == nil &&
        CatalogLayout(divider: divider, always: permanent.offsetBy(dx: 0, dy: 30), requiresAlways: true, control: control) == nil &&
        CatalogLayout(divider: divider, always: nil, requiresAlways: false, control: permanent) == nil
}
check("three groups follow spatial boundaries") {
    MenuGeometry.section(item: CGRect(x: 900, y: 0, width: 24, height: 24), divider: divider, alwaysDivider: permanent) == .visible &&
    MenuGeometry.section(item: CGRect(x: 600, y: 0, width: 24, height: 24), divider: divider, alwaysDivider: permanent) == .hidden &&
    MenuGeometry.section(item: CGRect(x: 400, y: 0, width: 24, height: 24), divider: divider, alwaysDivider: permanent) == .alwaysHidden
}
check("collapsed separator uses its right edge, not oversized midpoint") {
    let wide = CGRect(x: -4200, y: 0, width: 5000, height: 24)
    return MenuGeometry.section(item: CGRect(x: -100, y: 0, width: 24, height: 24), divider: wide, alwaysDivider: nil) == .hidden
}
check("off-screen and oversized windows are not click targets") {
    return !MenuGeometry.validTarget(CGRect(x: -5000, y: 0, width: 24, height: 24), on: [screen]) &&
    !MenuGeometry.validTarget(CGRect(x: 0, y: 0, width: 5000, height: 24), on: [screen]) &&
    MenuGeometry.validTarget(CGRect(x: 1800, y: 0, width: 24, height: 24), on: [screen])
}
check("palette scopes keep always-hidden icons exclusive to arrangement") {
    func sections(_ scope: PaletteScope, arranging: Bool) -> [ItemSection] {
        ItemSection.allCases.filter { scope.includes($0, arranging: arranging) }
    }
    return sections(.all, arranging: false) == [.visible, .hidden] &&
        sections(.alwaysHidden, arranging: false).isEmpty &&
        sections(.all, arranging: true) == ItemSection.allCases &&
        sections(.alwaysHidden, arranging: true) == [.alwaysHidden] &&
        sections(.hidden, arranging: true) == [.hidden] &&
        sections(.visible, arranging: false) == [.visible]
}
check("multi-word search matches across application and title in any order") {
    func matches(_ query: String) -> Bool {
        PaletteScope.matches(query, title: "同步进度", appName: "Cloud Drive")
    }
    return matches("  drive\t同步  ") && matches("同步 CLOUD") && matches("  ") && !matches("drive 蓝牙")
}
check("catalog hides permanent items until arrangement and excludes occluded centers") {
    func section(_ rect: CGRect, arranging: Bool = false) -> ItemSection? {
        CatalogPolicy.section(of: rect, divider: divider, alwaysDivider: permanent,
                              screen: screen, includeAlwaysHidden: arranging)
    }
    let hidden = CGRect(x: 400, y: 0, width: 24, height: 24)
    return section(hidden) == nil && section(hidden, arranging: true) == .alwaysHidden &&
        section(hidden.offsetBy(dx: 200, dy: 0)) == .hidden && section(hidden.offsetBy(dx: 500, dy: 0)) == .visible &&
        section(divider, arranging: true) == nil && section(permanent, arranging: true) == nil
}
check("catalog rejects clipped icons, another menu bar and reversed dividers") {
    func section(_ x: CGFloat, y: CGFloat = 0, always: CGRect? = nil) -> ItemSection? {
        CatalogPolicy.section(of: CGRect(x: x, y: y, width: 24, height: 24), divider: divider,
                              alwaysDivider: always, screen: screen, includeAlwaysHidden: true)
    }
    return section(-2) == nil && section(1900) == nil && section(100, y: 48) == nil &&
        section(100, always: divider.offsetBy(dx: 100, dy: 0)) == nil && section(100) == .hidden
}
check("catalog keeps distinct native items and unmatched hosts while removing duplicates and matching proxies") {
    let icon = CGRect(x: 600, y: 0, width: 24, height: 24)
    let candidates: [(id: String, rect: CGRect, isHost: Bool)] = [
        ("host:1", icon.offsetBy(dx: 2, dy: 1), true),
        ("app:1", icon, false),
        ("app:1", icon, false),
        ("app:2", icon.offsetBy(dx: 24, dy: 0), false),
        ("host:2", icon.offsetBy(dx: 0, dy: 24), true)
    ]
    return CatalogPolicy.preferredIndices(candidates) == [1, 3, 4] &&
        CatalogPolicy.preferredIndices(Array(candidates.reversed())) == [0, 1, 2]
}
check("BarFold's hosted control is excluded while neighboring icons remain selectable") {
    let button = CGRect(x: 960, y: 0, width: 42, height: 26)
    func section(_ x: CGFloat) -> ItemSection? {
        CatalogPolicy.section(of: CGRect(x: x, y: 0, width: 24, height: 24),
                              divider: divider, alwaysDivider: permanent, screen: screen,
                              includeAlwaysHidden: true, excluding: [button])
    }
    return section(969) == nil && section(936) == .visible && section(1002) == .visible
}
check("overlapping host reports collapse once and a later native window wins") {
    let icon = CGRect(x: 960, y: 0, width: 26, height: 26)
    let hosts = [("host:1", icon, true), ("host:2", icon.insetBy(dx: 3, dy: 2), true),
                 ("host:3", icon.offsetBy(dx: 26, dy: 0), true)]
    return CatalogPolicy.preferredIndices(hosts) == [0, 2] &&
        CatalogPolicy.preferredIndices(hosts + [("window:1", icon, false)]) == [2, 3]
}
check("catalog removes a stale extra only when both the host and the AX hit disagree") {
    let item = CGRect(x: 650, y: 0, width: 24, height: 24)
    let oldPosition = item.offsetBy(dx: -36, dy: 0)
    let slots = [item.insetBy(dx: -6, dy: 0)]
    return !CatalogPolicy.shouldListExtra(oldPosition, hostedFrames: slots, requireHitWithoutHost: false, hit: false) &&
        CatalogPolicy.shouldListExtra(oldPosition, hostedFrames: slots, requireHitWithoutHost: false, hit: true) &&
        CatalogPolicy.shouldListExtra(item, hostedFrames: slots, requireHitWithoutHost: false, hit: false)
}
check("missing host preserves older discovery and hidden-section privacy behavior") {
    let icon = CGRect(x: 900, y: 0, width: 24, height: 24)
    return CatalogPolicy.shouldListExtra(icon, hostedFrames: [], requireHitWithoutHost: false, hit: false) &&
        !CatalogPolicy.shouldListExtra(icon, hostedFrames: [], requireHitWithoutHost: true, hit: false) &&
        CatalogPolicy.shouldListExtra(icon, hostedFrames: [], requireHitWithoutHost: true, hit: true)
}
check("drop points lie across the requested boundaries even for narrow or empty hidden sections") {
    func point(_ section: ItemSection, always: CGRect? = permanent) -> CGPoint? {
        MenuGeometry.dropPoint(for: section, divider: divider, alwaysDivider: always, screen: screen)
    }
    let adjacent = permanent.offsetBy(dx: divider.minX - permanent.maxX, dy: 0)
    return point(.visible) == CGPoint(x: 825, y: 12) && point(.alwaysHidden) == CGPoint(x: 497, y: 12) &&
        point(.hidden, always: nil) == CGPoint(x: 797, y: 12) &&
        point(.hidden, always: adjacent) == CGPoint(x: 800, y: 12) &&
        point(.hidden, always: adjacent.offsetBy(dx: -2, dy: 0)) == CGPoint(x: 799, y: 12)
}
check("drops reject missing, reversed or misaligned dividers and off-screen destinations") {
    func point(_ section: ItemSection, at line: CGRect = divider, always: CGRect? = nil) -> CGPoint? {
        MenuGeometry.dropPoint(for: section, divider: line, alwaysDivider: always, screen: screen)
    }
    return point(.alwaysHidden) == nil && point(.hidden, at: permanent, always: divider) == nil &&
        point(.hidden, always: permanent.offsetBy(dx: 0, dy: 8)) == nil &&
        point(.visible, at: divider.offsetBy(dx: 1098, dy: 0)) == nil &&
        point(.hidden, at: divider.offsetBy(dx: -800, dy: 0)) == nil &&
        point(.visible, at: divider.offsetBy(dx: -802, dy: 0)) == nil
}
let temp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
try FileManager.default.createDirectory(at: temp, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: temp) }
check("configuration round-trip preserves intended values") {
    let store = PreferencesStore(url: temp.appendingPathComponent("valid.json"))
    var preferences = Preferences(); preferences.alwaysHiddenEnabled = true; preferences.autoCollapseSeconds = 15
    try store.save(preferences); return try store.load() == preferences
}
check("damaged configuration is preserved and blocks overwrite") {
    let url = temp.appendingPathComponent("broken.json"); let bytes = Data("{broken".utf8); try bytes.write(to: url)
    let store = PreferencesStore(url: url)
    do { _ = try store.load(); return false } catch {}
    do { try store.save(Preferences()); return false } catch {}
    let preserved = try Data(contentsOf: url)
    return !store.isWritable && preserved == bytes
}
check("future configuration version is not silently downgraded") {
    let url = temp.appendingPathComponent("future.json")
    var preferences = Preferences(); preferences.version = 99
    let data = try JSONEncoder().encode(preferences); try data.write(to: url)
    let store = PreferencesStore(url: url)
    do { _ = try store.load(); return false } catch {}
    let preserved = try Data(contentsOf: url)
    return !store.isWritable && preserved == data
}
check("unsafe shortcut and invalid timeout rejected") {
    var preferences = Preferences(); preferences.shortcutModifiers = 0
    do { _ = try preferences.validated(); return false } catch {}
    preferences = Preferences(); preferences.autoCollapseSeconds = -3
    do { _ = try preferences.validated(); return false } catch { return true }
}
check("v0.1 configuration migrates without changing existing choices") {
    var old = Preferences(); old.autoCollapseSeconds = 15; old.alwaysHiddenEnabled = true; old.shortcutKeyCode = 46
    old.hoverToExpand = true
    var object = try JSONSerialization.jsonObject(with: JSONEncoder().encode(old)) as! [String: Any]
    for key in ["primaryAction", "palettePinned", "paletteAutoRefresh", "shortcutDisplayKey", "hoverDelay", "assistedPoolDrop"] {
        object.removeValue(forKey: key)
    }
    let migrated = try JSONDecoder().decode(Preferences.self, from: JSONSerialization.data(withJSONObject: object))
    return migrated == old && migrated.hoverDelay == 0.4 && !migrated.assistedPoolDrop &&
        migrated.primaryAction == .fold && migrated.paletteAutoRefresh && !migrated.palettePinned
}
check("assisted pool drops default to off and persist an explicit opt-in") {
    let url = temp.appendingPathComponent("assisted-drop.json")
    var preferences = Preferences()
    guard !preferences.assistedPoolDrop else { return false }
    preferences.assistedPoolDrop = true
    try PreferencesStore(url: url).save(preferences)
    return try PreferencesStore(url: url).load().assistedPoolDrop
}
check("new options and custom shortcut persist together") {
    var value = Preferences(); value.primaryAction = .palette; value.palettePinned = true; value.paletteAutoRefresh = false
    value.hoverToExpand = true; value.hoverDelay = 0.75
    value.shortcutKeyCode = 40; value.shortcutModifiers = 0x1200; value.shortcutDisplayKey = "K"
    let store = PreferencesStore(url: temp.appendingPathComponent("new.json")); try store.save(value)
    return try store.load() == value
}
check("hover delay accepts both endpoints and rejects unsafe or non-finite values") {
    var value = Preferences()
    for delay in [0.15, 2.0] {
        value.hoverDelay = delay
        _ = try value.validated()
    }
    for delay in [0.149, 2.01, .nan, .infinity] {
        value.hoverDelay = delay
        do { _ = try value.validated(); return false } catch ConfigurationError.invalidValues {}
    }
    return true
}
check("missing legacy fields still reject malformed configuration") {
    var object = try JSONSerialization.jsonObject(with: JSONEncoder().encode(Preferences())) as! [String: Any]
    object.removeValue(forKey: "alwaysHiddenEnabled")
    do { _ = try JSONDecoder().decode(Preferences.self, from: JSONSerialization.data(withJSONObject: object)); return false }
    catch { return true }
}
check("modifier-only and shift-only shortcuts are rejected") {
    !ShortcutPolicy.isValid(key: 56, modifiers: 0x900) && !ShortcutPolicy.isValid(key: 11, modifiers: 0x200) &&
    ShortcutPolicy.isValid(key: 40, modifiers: 0x1200)
}
check("custom shortcut display matches its actual modifiers") {
    ShortcutPolicy.label(key: 40, modifiers: 0x1200, displayKey: "K") == "⌃⇧K" &&
    ShortcutPolicy.label(key: 11, modifiers: 0x900, displayKey: nil) == "⌥⌘B"
}
check("hidden, occluded or busy palettes never refresh") {
    !PaletteRefreshPolicy.shouldRefresh(enabled: true, visible: false, occluded: false, operating: false, refreshing: false) &&
    !PaletteRefreshPolicy.shouldRefresh(enabled: true, visible: true, occluded: true, operating: false, refreshing: false) &&
    !PaletteRefreshPolicy.shouldRefresh(enabled: true, visible: true, occluded: false, operating: true, refreshing: false) &&
    !PaletteRefreshPolicy.shouldRefresh(enabled: true, visible: true, occluded: false, operating: false, refreshing: true)
}
check("visible idle palette refreshes only when enabled") {
    PaletteRefreshPolicy.shouldRefresh(enabled: true, visible: true, occluded: false, operating: false, refreshing: false) &&
    !PaletteRefreshPolicy.shouldRefresh(enabled: false, visible: true, occluded: false, operating: false, refreshing: false)
}
print("\(total - failures)/\(total) checks passed")
exit(failures == 0 ? 0 : 1)
