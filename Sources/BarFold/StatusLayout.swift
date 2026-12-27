import AppKit
import BarFoldCore
import BarFoldDesign

final class StatusLayout {
    let bar = NSStatusBar.system
    let control: NSStatusItem
    let divider: NSStatusItem
    private(set) var permanent: NSStatusItem?
    private var dividerPad: NSStatusItem?
    private var permanentPad: NSStatusItem?
    private var mode: FoldMode = .expanded
    var onPrimary: (() -> Void)?
    var onPalette: (() -> Void)?
    var onMenu: (() -> Void)?
    var onArrange: (() -> Void)?
    private let dividerActions = StatusActions()
    private let actions = StatusActions()
    private let prefix: String
    static let usesHostedBar = ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 27
    private let split = StatusLayout.usesHostedBar

    init(prefix: String = "BarFold", defaults: UserDefaults = .standard) {
        self.prefix = prefix
        // Keep the control near the right edge even on a crowded menu bar. High
        // divider indices initially leave the user's existing icons unfolded.
        // Keep saved positions unless these are the untouched pre-27 startup hints.
        let positions = split ? ["Control", "DividerPad", "Divider", "AlwaysPad", "Always"] : ["Control", "Divider", "Always"]
        let key = { (name: String) in "NSStatusItem Preferred Position \(prefix).\(name)" }
        let migrate = split && defaults.object(forKey: key("DividerPad")) == nil
            && defaults.integer(forKey: key("Control")) == 0 && defaults.integer(forKey: key("Divider")) == 1
        for (index, name) in positions.enumerated() where migrate || defaults.object(forKey: key(name)) == nil {
            let controlPosition = split ? 1 : 0
            defaults.set(name == "Control" ? controlPosition : 1000 + index, forKey: key(name))
        }

        control = bar.statusItem(withLength: 24)
        control.autosaveName = "\(prefix).Control"
        control.isVisible = true
        if split { dividerPad = Self.makePad("\(prefix).DividerPad") }
        divider = bar.statusItem(withLength: 22)
        divider.autosaveName = "\(prefix).Divider"
        control.button?.target = actions
        control.button?.action = #selector(StatusActions.clicked(_:))
        control.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        actions.action = { [weak self] in
            guard let self else { return }
            let flags = NSApp.currentEvent?.modifierFlags ?? NSEvent.modifierFlags
            if NSApp.currentEvent?.type == .rightMouseUp || flags.contains(.control) { self.onMenu?() }
            else if flags.contains(.option) { self.onPalette?() }
            else if flags.contains(.shift) { self.onArrange?() }
            else { self.onPrimary?() }
        }
        dividerActions.action = { [weak self] in self?.onArrange?() }
        configureDivider(divider)
        apply(.expanded)
    }

    private static func makePad(_ name: String) -> NSStatusItem {
        let pad = NSStatusBar.system.statusItem(withLength: 0)
        pad.autosaveName = name
        pad.button?.setAccessibilityElement(false)
        return pad
    }

    private func configureDivider(_ item: NSStatusItem) {
        item.button?.target = dividerActions
        item.button?.font = NSFont.systemFont(ofSize: 12, weight: .semibold)
        item.button?.imageScaling = .scaleNone
    }

    func enablePermanent(_ enabled: Bool) {
        guard enabled != (permanent != nil) else { return }
        if enabled {
            if split { permanentPad = Self.makePad("\(prefix).AlwaysPad") }
            let item = bar.statusItem(withLength: 22)
            item.autosaveName = "\(prefix).Always"
            configureDivider(item)
            permanent = item
        } else {
            if let permanent { bar.removeStatusItem(permanent) }
            if let permanentPad { bar.removeStatusItem(permanentPad) }
            permanent = nil
            permanentPad = nil
        }
        apply(mode)
    }

    func apply(_ mode: FoldMode) {
        // Commit the two halves and the icon in the same AppKit transaction.
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0
            context.allowsImplicitAnimation = false
            updateItems(mode)
        }
    }

    private func updateItems(_ mode: FoldMode) {
        self.mode = mode
        let screen = control.button?.window?.screen ?? NSScreen.main
        let width = split
            ? MenuGeometry.splitBlockerLength(screenWidth: Double(screen?.frame.width ?? 1440))
            : MenuGeometry.blockerLength(screenWidths: NSScreen.screens.map { $0.frame.width })
        func resize(_ item: NSStatusItem?, _ length: CGFloat) {
            if let item, item.length != length { item.length = length }
        }
        let manual = mode == .manual
        let showTargets = manual || (split && mode == .allVisible)
        func display(_ item: NSStatusItem?, hidden: Bool, deep: Bool) {
            guard let item, let button = item.button else { return }
            let destination = permanent == nil ? "「← 折叠」左边" : "两条线之间"
            let help = deep ? "按住 ⌘ 拖到「始终隐藏」左边，以后只在整理时显示" :
                showTargets ? "按住 ⌘ 拖到\(destination)，日常展开时可见" : "点击开始整理，按住 ⌘ 拖动图标"
            button.toolTip = hidden ? nil : help
            button.setAccessibilityLabel(help)
            // In manual mode these are drop landmarks. An exploratory click must not end the session.
            button.action = showTargets || hidden ? nil : #selector(StatusActions.clicked(_:))
            button.isEnabled = !hidden
            button.title = showTargets ? (deep ? "← 始终隐藏" : "← 折叠") : ""
            button.imagePosition = showTargets ? .imageTrailing : .imageOnly
            if hidden { button.image = nil }
            else if button.image?.size.width != (showTargets ? 7 : 20) {
                button.image = BrandIcon.separator(permanent: deep, compact: showTargets)
            }
            resize(item, hidden ? width : showTargets ? (deep ? 84 : 60) : 22)
        }
        // When opening both sections, remove the leftmost obstruction first.
        // When closing, cover the regular section before resizing the deep one.
        if mode.showsAllSections {
            display(permanent, hidden: false, deep: true)
            resize(permanentPad, 0)
        }
        display(divider, hidden: mode == .collapsed, deep: false)
        resize(dividerPad, mode == .collapsed ? width : 0)
        if !mode.showsAllSections {
            display(permanent, hidden: true, deep: true)
            resize(permanentPad, width)
        }
        resize(control, manual ? 56 : 24)
        control.button?.image = BrandIcon.status(manual ? .done : mode == .collapsed ? .folded : mode == .allVisible ? .arranging : .expanded)
        control.button?.imagePosition = manual ? .imageLeading : .imageOnly
        control.button?.imageScaling = .scaleNone
        control.button?.title = manual ? "完成" : ""
        updateActionLabel()
    }

    var primaryAction: PrimaryAction = .fold { didSet { updateActionLabel() } }
    private func updateActionLabel() {
        if mode == .manual {
            control.button?.toolTip = permanent == nil ? "按住 ⌘ 把图标拖到实线左边，点此完成" : "按住 ⌘ 把图标拖到两条线之间，点此完成"
            control.button?.setAccessibilityLabel("BarFold，完成整理并折叠")
            return
        }
        let action = primaryAction == .palette ? "打开图标面板" : mode == .collapsed ? "展开图标" : "折叠图标"
        let state = mode == .collapsed ? "已折叠" : mode == .allVisible ? "整理全部" : "已展开"
        control.button?.toolTip = "BarFold · \(state)\n点击\(action) · ⌥ 点击打开面板 · ⇧ 点击整理 · 右键菜单"
        control.button?.setAccessibilityLabel("BarFold，\(state)，\(action)")
    }
    func popUp(_ menu: NSMenu) {
        control.menu = menu
        control.button?.performClick(nil)
        control.menu = nil
    }
    func cleanup() {
        for item in [permanent, permanentPad, divider, dividerPad, control].compactMap({ $0 }) { bar.removeStatusItem(item) }
        permanent = nil
        permanentPad = nil
        dividerPad = nil
    }

    // Read each slot separately. Unioning separated slots would exclude the
    // user's icons between them. Only synthetic drops need an adjacent pair.
    var catalogLayout: CatalogLayout? {
        func frame(_ item: NSStatusItem?) -> CGRect? {
            item?.button?.window.map { Self.quartzRect($0.frame) }
        }
        guard mode != .collapsed else { return nil }
        let pads = [dividerPad, permanentPad].compactMap { $0 }
        let frames = pads.compactMap(frame)
        guard frames.count == pads.count else { return nil }
        return CatalogLayout(divider: frame(divider),
                             always: mode.showsAllSections ? frame(permanent) : permanentRect,
                             requiresAlways: permanent != nil, control: frame(control), pads: frames)
    }

    // A parked divider can retain its previous origin. Its right-hand pad is the
    // boundary that still abuts the visible icons when the divider is occluded.
    private func boundary(_ item: NSStatusItem?, pad: NSStatusItem?, blocked: Bool) -> CGRect? {
        guard let rect = item?.button?.window?.frame else { return nil }
        guard let pad else { return Self.quartzRect(rect) }
        guard let edge = pad.button?.window?.frame else { return nil }
        if blocked { return Self.quartzRect(edge) }
        guard abs(edge.minX - rect.maxX) < 3 else { return nil }
        return Self.quartzRect(rect.union(edge))
    }
    var dividerRect: CGRect? { boundary(divider, pad: dividerPad, blocked: mode == .collapsed) }
    var permanentRect: CGRect? { boundary(permanent, pad: permanentPad, blocked: !mode.showsAllSections) }
    var pairedForMove: Bool {
        mode.showsAllSections && dividerRect != nil && (permanent == nil || permanentRect != nil)
    }
    static func quartzRect(_ rect: CGRect) -> CGRect {
        let top = NSScreen.screens.first?.frame.maxY ?? 0
        return CGRect(x: rect.minX, y: top - rect.maxY, width: rect.width, height: rect.height)
    }
}
private final class StatusActions: NSObject {
    var action: (() -> Void)?
    @objc func clicked(_ sender: Any?) { action?() }
}
