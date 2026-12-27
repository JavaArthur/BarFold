import AppKit
import SwiftUI
import ServiceManagement
import BarFoldCore

@MainActor final class AppModel: NSObject, ObservableObject, NSMenuDelegate, NSWindowDelegate {
    @Published var preferences = Preferences()
    @Published var mode: FoldMode = .expanded
    @Published var items: [MenuItem] = []
    @Published var message = ""
    @Published var refreshInProgress = false
    @Published private(set) var layoutUnavailable = false
    @Published var accessibilityGranted = false
    @Published var postEventGranted = false
    @Published var screenGranted = false
    @Published private(set) var editorVisible = false
    @Published private(set) var settingsPage = SettingsView.Page.icons
    @Published private(set) var pendingItemID: String?
    @Published private(set) var dropNote: String?
    @Published private(set) var placement: PlacementGuide?
    private var placementWatch: Task<Void, Never>?
    @Published private(set) var permissionCheckedAt: Date?
    private var permissionWatch: Task<Void, Never>?
    private var beforeEditor: FoldMode?
    private var catalogVisible: Bool { editorVisible || paletteVisible }
    var canMoveItems: Bool { accessibilityGranted && postEventGranted }
    var canChooseDestination: Bool { accessibilityGranted && (postEventGranted || StatusLayout.usesHostedBar) }
    @Published var loginEnabled = false
    @Published var operationInProgress = false
    @Published var configurationLocked = false
    @Published private(set) var paletteVisible = false
    @Published private(set) var searchFocusRequest = 0
    private var paletteTimer: Timer?
    private var recordingShortcut = false
    var paletteRefreshActive: Bool { paletteTimer?.isValid == true }
    var shortcutLabel: String { ShortcutPolicy.label(key: preferences.shortcutKeyCode, modifiers: preferences.shortcutModifiers, displayKey: preferences.shortcutDisplayKey) }
    private(set) lazy var layout = StatusLayout(prefix: testMode ? "BarFold.Smoke.Split" : "BarFold")
    let store: PreferencesStore
    private var fold = FoldState()
    private lazy var hotKey = HotKey()
    private let catalog = ItemCatalog()
    private let interaction = ItemInteraction()
    private var timer: Timer?
    private var collapseIntent = CollapseIntent()
    private var captureTask: Task<Void, Never>?
    private(set) var refreshVersion = 0
    private var heldWindows = Set<ObjectIdentifier>()
    private var settingsWindow: NSWindow?
    private var paletteWindow: NSWindow?
    private var menu: NSMenu?
    private var menuHeld = false
    private var hoverTimer: Timer?
    private var hoverIntent = HoverIntent()
    private var layoutRevision = 0
    private var beforePalette: FoldMode?
    private var pendingRestore: FoldMode?
    private var refreshWork: DispatchWorkItem?
    var hoverMonitorActive: Bool { hoverTimer?.isValid == true }
    var collapseTimerActive: Bool { timer?.isValid == true }
    var isArranging: Bool { mode == .allVisible }
    private let testMode: Bool

    init(configURL: URL, testMode: Bool = false, offscreen: Bool = false, arrange: Bool = false) {
        self.testMode = testMode
        self.store = PreferencesStore(url: configURL)
        super.init()
        if offscreen { return }
        readPermissions()
        do {
            let firstRun = !FileManager.default.fileExists(atPath: configURL.path)
            preferences = try store.load()
            if firstRun && !testMode {
                preferences.hoverToExpand = true
                preferences.launchCollapsed = true
                preferences.autoCollapseSeconds = 1
            }
        }
        catch { configurationLocked = true; message = "配置文件无法读取，已保留原文件。当前以默认设置运行且不写入：\(error.localizedDescription)" }
        layout.enablePermanent(preferences.alwaysHiddenEnabled)
        layout.onPrimary = { [weak self] in
            guard let self else { return }
            if self.mode == .expanded, self.preferences.primaryAction == .fold,
               self.hoverIntent.consumeOpeningClick(now: ProcessInfo.processInfo.systemUptime) { return }
            self.performPrimaryAction()
        }
        layout.onPalette = { [weak self] in self?.showPalette() }
        layout.primaryAction = preferences.primaryAction
        layout.onArrange = { [weak self] in self?.toggleManualArrangement() }
        layout.onMenu = { [weak self] in self?.showMenu() }
        hotKey.action = { [weak self] in self?.performPrimaryAction() }
        if !testMode { applyShortcut() }
        loginEnabled = SMAppService.mainApp.status == .enabled
        let initial: FoldMode = preferences.setupCompleted && preferences.launchCollapsed ? .collapsed : .expanded
        setMode(arrange ? .manual : initial)
        NotificationCenter.default.addObserver(self, selector: #selector(screenChanged), name: NSApplication.didChangeScreenParametersNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(activated), name: NSApplication.didBecomeActiveNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(deactivated), name: NSApplication.didResignActiveNotification, object: nil)
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(screenChanged), name: NSWorkspace.didWakeNotification, object: nil)
    }
    func start() { if !preferences.setupCompleted && !testMode && mode != .manual { showSettings() } }
    func setMode(_ next: FoldMode) {
        if next != .allVisible { cancelPlacement() }
        pendingRestore = nil
        fold.set(next)
        mode = next
        layout.apply(next)
        checkLayout()
        scheduleCollapse()
        configureHover()
    }
    private func checkLayout() {
        layoutRevision += 1
        let revision = layoutRevision
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
            guard let self, self.layoutRevision == revision, !self.mode.showsAllSections,
                  let control = self.layout.control.button?.window else { return }
            let position = CGPoint(x: control.frame.midX, y: control.frame.midY)
            // On macOS 27 a just-resized spacer can report its old origin and new
            // width together. A visible control must never trigger a rescue unfold.
            let offScreen = !NSScreen.screens.contains(where: { $0.frame.contains(position) })
            let covered = !control.occlusionState.contains(.visible) &&
                (self.layout.dividerRect.map { $0.maxX > control.frame.minX + 2 } ?? false)
            if offScreen || covered {
                self.setMode(self.mode == .collapsed ? .expanded : .allVisible)
                self.timer?.invalidate()
                self.message = "入口位置异常，已临时展开。请按住 ⌘ 把入口移到分界线右侧。"
            }
        }
    }
    func toggle() {
        guard !operationInProgress else { return }
        if editorVisible { beforeEditor = .collapsed; settingsWindow?.close(); return }
        if mode == .manual { settingsWindow?.close() }
        let next: FoldMode = mode == .collapsed ? .expanded : .collapsed
        if paletteVisible {
            beforePalette = nil
            closePalette()
        }
        setMode(next)
    }
    func beginManualArrangement() {
        guard !operationInProgress else { return }
        if paletteVisible {
            beforePalette = nil
            closePalette()
        }
        // Go straight from the editor to manual mode. Restoring its original
        // folded state first makes all the icons disappear and reappear.
        beforeEditor = nil
        settingsWindow?.close()
        setMode(.manual)
    }
    func toggleManualArrangement() {
        if mode == .manual { toggle() }
        else { beginManualArrangement() }
    }
    func finishSetup() {
        guard !operationInProgress else { return }
        if editorVisible {
            if !preferences.setupCompleted && !configurationLocked { updatePreferences { $0.setupCompleted = true } }
            beforeEditor = .collapsed
            settingsWindow?.close()
            return
        }
        if preferences.setupCompleted || configurationLocked {
            settingsWindow?.close()
            return
        }
        updatePreferences { $0.setupCompleted = true }
        if preferences.setupCompleted {
            settingsWindow?.close()
            if preferences.launchCollapsed {
                if paletteVisible {
                    beforePalette = .collapsed
                    closePalette()
                } else { setMode(.collapsed) }
            }
        }
    }
    func performPrimaryAction() {
        if mode == .manual || preferences.primaryAction == .fold { toggle() }
        else if paletteVisible && !preferences.palettePinned { closePalette() }
        else { showPalette() }
    }
    func updatePreferences(_ mutate: (inout Preferences) -> Void) {
        guard !configurationLocked else { return }
        var next = preferences; mutate(&next)
        do {
            _ = try next.validated()
            let shortcutChanged = preferences.shortcutKeyCode != next.shortcutKeyCode ||
                preferences.shortcutModifiers != next.shortcutModifiers || preferences.shortcutEnabled != next.shortcutEnabled
            if shortcutChanged && !testMode && !recordingShortcut &&
                !hotKey.register(key: next.shortcutKeyCode, modifiers: next.shortcutModifiers, enabled: next.shortcutEnabled) {
                message = "这个快捷键已被占用，已保留原快捷键。"; return
            }
            try store.save(next)
            let old = preferences
            preferences = next
            layout.primaryAction = next.primaryAction
            layout.enablePermanent(next.alwaysHiddenEnabled)
            paletteWindow?.level = next.palettePinned ? .floating : .normal
            if old.alwaysHiddenEnabled != next.alwaysHiddenEnabled {
                cancelPlacement()
                checkLayout()
                if catalogVisible && !operationInProgress { reloadAfterLayout() }
            } else if old.thumbnailsEnabled != next.thumbnailsEnabled && catalogVisible {
                refresh()
            }
            scheduleCollapse()
            configureHover()
            configurePaletteRefresh()
        } catch {
            if !testMode { applyShortcut() }
            message = "设置未保存：\(error.localizedDescription)"
        }
    }
    func setRecordingShortcut(_ recording: Bool) {
        guard recording != recordingShortcut else { return }
        recordingShortcut = recording
        if !testMode {
            if recording { hotKey.register(key: 0, modifiers: 0, enabled: false) }
            else { applyShortcut() }
        }
    }
    private func applyShortcut() {
        if !hotKey.register(key: preferences.shortcutKeyCode, modifiers: preferences.shortcutModifiers, enabled: preferences.shortcutEnabled) {
            message = "快捷键已被其他应用占用，请在设置中更换。"
        }
    }
    private func scheduleCollapse() {
        timer?.invalidate()
        timer = nil
        collapseIntent = CollapseIntent()
        guard mode != .collapsed, fold.holdCount == 0, !operationInProgress,
              pendingRestore != nil || (mode == .expanded && preferences.autoCollapseSeconds > 0) else { return }
        let ticket = fold.generation
        let timeout = pendingRestore == nil ? preferences.autoCollapseSeconds : 1
        timer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] source in
            MainActor.assumeIsolated {
                guard let self, self.timer === source, self.fold.mayAutoCollapse(ticket: ticket) else {
                    source.invalidate(); return
                }
                let blocked = self.pointerInMenuBar || NSEvent.pressedMouseButtons != 0
                guard self.collapseIntent.sample(blocked: blocked, now: ProcessInfo.processInfo.systemUptime,
                                                 delay: timeout) else { return }
                if self.hasOpenSystemMenu { self.collapseIntent = CollapseIntent(); return }
                self.setMode(self.pendingRestore ?? .collapsed)
            }
        }
        timer?.tolerance = 0.02
    }
    private var pointerInMenuBar: Bool {
        let point = NSEvent.mouseLocation
        return NSScreen.screens.contains { $0.frame.insetBy(dx: 0, dy: -1).contains(point) && point.y >= $0.frame.maxY - max(32, NSStatusBar.system.thickness + 4) }
    }
    private var hasOpenSystemMenu: Bool {
        let windows = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as? [[String: Any]] ?? []
        return windows.contains { window in
            guard let layer = window[kCGWindowLayer as String] as? Int else { return false }
            return layer == Int(CGWindowLevelForKey(.popUpMenuWindow)) || layer == 102
        }
    }
    // A remotely hosted status button may never receive mouseEntered on macOS 27.
    // Sample only while folded and enabled. Never install a global event monitor.
    private func configureHover() {
        hoverTimer?.invalidate()
        hoverTimer = nil
        guard mode == .collapsed else { return }
        let inside = layout.control.button?.window?.frame.insetBy(dx: 0, dy: -1).contains(NSEvent.mouseLocation) == true
        hoverIntent.cancel(untilExit: inside)
        guard preferences.hoverToExpand, fold.holdCount == 0 else { return }
        hoverTimer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.sampleHover(at: NSEvent.mouseLocation, now: ProcessInfo.processInfo.systemUptime,
                                  dragging: NSEvent.pressedMouseButtons != 0)
            }
        }
        hoverTimer?.tolerance = 0.025
    }
    func sampleHover(at point: CGPoint, now: TimeInterval, dragging: Bool) {
        guard hoverMonitorActive, preferences.hoverToExpand, mode == .collapsed,
              let window = layout.control.button?.window else { return }
        if hoverIntent.sample(inside: window.frame.insetBy(dx: 0, dy: -1).contains(point),
                              blocked: dragging || fold.holdCount != 0 || operationInProgress,
                              now: now, delay: preferences.hoverDelay), !hasOpenSystemMenu {
            setMode(.expanded)
        }
    }
    @objc private func screenChanged() {
        layout.apply(mode)
        checkLayout()
        scheduleCollapse()
        configureHover()
        if catalogVisible && !operationInProgress { reloadAfterLayout(keepItems: true) }
    }
    @objc private func activated() {
        let changed = readPermissions()
        if catalogVisible && (changed || (editorVisible && !refreshInProgress)) { refresh() }
        loginEnabled = SMAppService.mainApp.status == .enabled
    }
    @objc private func deactivated() {
        if recordingShortcut { settingsWindow?.makeFirstResponder(nil) }
        setRecordingShortcut(false)
        if paletteVisible && !preferences.palettePinned && !operationInProgress { closePalette() }
    }
    @discardableResult private func readPermissions() -> Bool {
        let ax = ItemCatalog.accessibilityPermission
        let events = CGPreflightPostEventAccess()
        let screen = ItemCatalog.screenPermission
        guard ax != accessibilityGranted || events != postEventGranted || screen != screenGranted else { return false }
        accessibilityGranted = ax
        postEventGranted = events
        screenGranted = screen
        if !ax {
            cancelPlacement()
            items.removeAll()
            layoutUnavailable = false
        }
        return true
    }
    func recheckPermissions() {
        readPermissions()
        permissionCheckedAt = Date()
        if catalogVisible { refresh() }
    }
    // An AX prompt returns before the user makes their decision. Never prompt from a timer.
    private func watchPermissions() {
        permissionWatch?.cancel()
        permissionWatch = nil
        guard !testMode, settingsWindow?.isVisible == true || paletteVisible else { return }
        permissionWatch = Task { [weak self] in
            for _ in 0..<60 {
                do { try await Task.sleep(for: .seconds(1)) } catch { return }
                guard let self, self.settingsWindow?.isVisible == true || self.paletteVisible else { return }
                if self.readPermissions() {
                    self.permissionCheckedAt = Date()
                    if self.catalogVisible { self.refresh() }
                }
            }
        }
    }
    func requestAccessibility() {
        readPermissions()
        guard !canChooseDestination else { recheckPermissions(); return }
        if !accessibilityGranted { ItemCatalog.requestAccessibility() }
        else { _ = CGRequestPostEventAccess() }
        watchPermissions()
    }
    func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"),
           !NSWorkspace.shared.open(url) {
            message = "请打开系统设置 → 隐私与安全性 → 辅助功能。"
        }
        watchPermissions()
    }
    func requestScreenshots() {
        ItemCatalog.requestScreenRecording()
        recheckPermissions()
        if screenGranted { updatePreferences { $0.thumbnailsEnabled = true } }
        else { watchPermissions() }
    }
    func setLogin(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            loginEnabled = SMAppService.mainApp.status == .enabled
            if SMAppService.mainApp.status == .requiresApproval { message = "请在系统设置 → 通用 → 登录项中批准 BarFold。"; SMAppService.openSystemSettingsLoginItems() }
        } catch { message = "开机启动设置失败：\(error.localizedDescription)" }
    }
    func selectSettingsPage(_ page: SettingsView.Page) {
        guard !operationInProgress else { return }
        settingsPage = page
        if page == .icons {
            guard !editorVisible else { return }
            beforeEditor = beforePalette ?? pendingRestore ?? mode.afterClosingPalette
            if paletteVisible { beforePalette = nil; closePalette() }
            editorVisible = true
            setMode(.allVisible)
            reloadAfterLayout()
        } else {
            finishEditor()
        }
        if page == .icons || page == .permissions { watchPermissions() }
        else { permissionWatch?.cancel() }
    }
    private func finishEditor() {
        guard editorVisible else { return }
        cancelPlacement()
        editorVisible = false
        dropNote = nil
        cancelDiscovery()
        layoutUnavailable = false
        items.removeAll()
        let restore = beforeEditor
        beforeEditor = nil
        if let restore { setMode(restore) }
    }
    func showSettings(page: SettingsView.Page = .icons) {
        guard !operationInProgress else { return }
        if settingsWindow == nil {
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 780, height: 640), styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
            window.contentMinSize = NSSize(width: 580, height: 510)
            window.title = "BarFold · 设置"; window.isReleasedWhenClosed = false; window.delegate = self
            window.contentView = NSHostingView(rootView: SettingsView(model: self)); window.center(); settingsWindow = window
        }
        if let window = settingsWindow {
            hold(window)
            readPermissions()
            window.makeKeyAndOrderFront(nil)
            selectSettingsPage(page)
            NSApp.activate(ignoringOtherApps: true)
        }
    }
    func showPalette(arrange: Bool = false) {
        guard !operationInProgress else { return }
        if !paletteVisible { beforePalette = beforeEditor ?? pendingRestore ?? mode.afterClosingPalette }
        if editorVisible { beforeEditor = nil; settingsWindow?.close() }
        setMode(arrange ? .allVisible : .expanded)
        if paletteWindow == nil {
            let window = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 640, height: 490), styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
            window.hidesOnDeactivate = false
            window.title = "BarFold · 图标面板"; window.isReleasedWhenClosed = false; window.delegate = self
            window.minSize = NSSize(width: 560, height: 390)
            window.contentView = NSHostingView(rootView: PaletteView(model: self)); paletteWindow = window
        }
        if let window = paletteWindow {
            hold(window); paletteVisible = true
            window.level = preferences.palettePinned ? .floating : .normal
            let screen = layout.control.button?.window?.screen ?? NSScreen.main
            if let frame = screen?.visibleFrame { window.setFrameTopLeftPoint(NSPoint(x: max(frame.minX, frame.maxX - window.frame.width - 16), y: frame.maxY - 14)) }
            window.makeKeyAndOrderFront(nil); NSApp.activate(ignoringOtherApps: true)
        }
        configurePaletteRefresh()
        searchFocusRequest += 1
        reloadAfterLayout()
    }
    func closePalette() { if !operationInProgress { paletteWindow?.close() } }
    func toggleArrangement() {
        guard paletteVisible, !operationInProgress else { return }
        setMode(isArranging ? .expanded : .allVisible)
        if !isArranging { items.removeAll { $0.section == .alwaysHidden } }
        reloadAfterLayout(keepItems: true)
    }
    private func reloadAfterLayout(keepItems: Bool = false) {
        cancelDiscovery()
        if !keepItems {
            items.removeAll()
            layoutUnavailable = false
        }
        refreshInProgress = true
        let work = DispatchWorkItem { [weak self] in self?.refresh() }
        refreshWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: work)
    }
    private func configurePaletteRefresh() {
        paletteTimer?.invalidate(); paletteTimer = nil
        guard preferences.paletteAutoRefresh, paletteVisible else { return }
        paletteTimer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, PaletteRefreshPolicy.shouldRefresh(enabled: self.preferences.paletteAutoRefresh,
                    visible: self.paletteVisible, occluded: self.paletteWindow?.occlusionState.contains(.visible) != true,
                    operating: self.operationInProgress, refreshing: self.refreshInProgress) else { return }
                self.refresh()
            }
        }
    }
    private func cancelDiscovery() {
        refreshWork?.cancel()
        refreshWork = nil
        captureTask?.cancel()
        captureTask = nil
        refreshVersion += 1
        refreshInProgress = false
    }
    private func stopPaletteRefresh() {
        paletteTimer?.invalidate()
        paletteTimer = nil
        cancelDiscovery()
    }
    func refresh() {
        guard catalogVisible, !operationInProgress else { return }
        cancelDiscovery()
        let version = refreshVersion
        readPermissions()
        refreshInProgress = true
        let arranging = isArranging
        captureTask = Task { [weak self] in
            guard let self else { return }
            let result = await self.readCatalog(arranging: arranging)
            guard !Task.isCancelled, version == self.refreshVersion else { return }
            defer { if version == self.refreshVersion { self.refreshInProgress = false } }
            self.applyCatalog(result)
            guard let found = result, self.preferences.thumbnailsEnabled, self.screenGranted else { return }
            let images = await self.catalog.thumbnails(for: found)
            guard !Task.isCancelled, version == self.refreshVersion else { return }
            for index in self.items.indices {
                if let image = images[self.items[index].id] {
                    self.items[index].image = image
                    self.items[index].isScreenshot = true
                }
            }
        }
    }
    // A failed layout check is not an empty scan. Last known icons can be
    // displayed, but must not drive movement, activation or confirmation.
    func applyCatalog(_ result: [MenuItem]?) {
        layoutUnavailable = result == nil
        guard let found = result else { return }
        if editorVisible && !items.isEmpty {
            items = Self.editorOrder(found, previous: items)
        } else {
            items = found
        }
        if let guide = placement, guide.isConfirmed(in: found) { cancelPlacement() }
    }
    static func editorOrder(_ found: [MenuItem], previous: [MenuItem]) -> [MenuItem] {
        // Append arrivals to the destination so its existing tiles stay put.
        let order = Dictionary(uniqueKeysWithValues: previous.enumerated().map { ($1.id, ($0, $1.section)) })
        func rank(_ item: MenuItem) -> Int {
            guard let (index, section) = order[item.id], section == item.section else { return .max }
            return index
        }
        return found.sorted { rank($0) < rank($1) }
    }
    private func readCatalog(arranging: Bool) async -> [MenuItem]? {
        await ItemCatalog.stableRead(layout: { self.layout.catalogLayout }) { snapshot in
            await self.catalog.discover(snapshot, includeAlwaysHidden: arranging)
        }
    }
    func activateItem(_ item: MenuItem) {
        guard paletteVisible, !layoutUnavailable, !operationInProgress,
              items.contains(where: { $0.id == item.id }) else { return }
        cancelPlacement()
        readPermissions()
        guard accessibilityGranted else { message = "请在权限页重新检测辅助功能。"; return }
        operationInProgress = true
        stopPaletteRefresh()
        paletteVisible = false
        paletteWindow?.orderOut(nil)
        Task {
            do {
                try await Task.sleep(nanoseconds: 120_000_000)
                try await interaction.click(item, layout: layout)
                operationInProgress = false
                if !preferences.palettePinned {
                    finishPalette(afterActivation: true)
                    return
                }
                paletteWindow?.orderFront(nil)
            } catch InteractionFailure.unconfirmed {
                operationInProgress = false
                message = InteractionFailure.unconfirmed.localizedDescription
                finishPalette(afterActivation: true)
                return
            } catch {
                operationInProgress = false
                message = error.localizedDescription
                paletteWindow?.makeKeyAndOrderFront(nil)
            }
            paletteVisible = true
            configurePaletteRefresh()
            refresh()
        }
    }
    func cancelPlacement() {
        placementWatch?.cancel()
        placementWatch = nil
        placement = nil
    }

    // Only sample while the user is following a live placement hint. Do not
    // capture input, install event taps, or ask for event-posting permission.
    private func guidePlacement(_ item: MenuItem, to section: ItemSection) {
        placement = PlacementGuide(item, to: section)
        placementWatch = Task { [weak self] in
            var dragging = false
            while !Task.isCancelled {
                do { try await Task.sleep(for: .milliseconds(120)) } catch { return }
                guard let self, self.catalogVisible, self.isArranging, self.placement != nil else { return }
                if NSEvent.pressedMouseButtons & 1 != 0 {
                    if self.pointerInMenuBar { dragging = true }
                } else if dragging {
                    dragging = false
                    do { try await Task.sleep(for: .milliseconds(300)) } catch { return }
                    self.refresh()
                }
            }
        }
    }

    func dropInPool(_ item: MenuItem, section: ItemSection, event: NSEvent) {
        guard editorVisible, !testMode else { return }
        moveItem(item, section: section, drop: event)
    }

    func moveItem(_ item: MenuItem, section: ItemSection, drop: NSEvent? = nil) {
        guard isArranging, catalogVisible, !layoutUnavailable, !operationInProgress,
              let current = items.first(where: { $0.id == item.id && $0.pid == item.pid }),
              current.section != section else { return }
        readPermissions()
        guard canChooseDestination, NSApp.isActive else { return }
        cancelPlacement()
        let method: PlacementMethod
        do {
            method = try .resolve(drop: drop, assisted: preferences.assistedPoolDrop, canPost: canMoveItems) {
                try PoolRelease(editor: settingsWindow, event: $0)
            }
        } catch {
            dropNote = error.localizedDescription
            return
        }
        cancelDiscovery()
        operationInProgress = true
        pendingItemID = item.id
        dropNote = nil
        if !configurationLocked { message = "" }
        Task {
            defer {
                pendingItemID = nil
                operationInProgress = false
                refresh()
            }
            do {
                var candidate = current
                if section == .alwaysHidden && !preferences.alwaysHiddenEnabled {
                    guard !configurationLocked else { return }
                    updatePreferences { $0.alwaysHiddenEnabled = true }
                    guard preferences.alwaysHiddenEnabled else { return }
                    try await Task.sleep(for: .milliseconds(350))
                    guard let fresh = await readCatalog(arranging: true),
                          let match = fresh.first(where: { $0.id == current.id && $0.pid == current.pid })
                    else { throw InteractionFailure.stale }
                    candidate = match
                }
                guard catalogVisible, isArranging, NSApp.isActive else { throw InteractionFailure.stale }
                if candidate.section != section {
                    switch method {
                    case .guided:
                        guidePlacement(candidate, to: section)
                        return
                    case .direct:
                        try await interaction.move(candidate, to: section, layout: layout)
                    case .assisted(let release):
                        guard preferences.assistedPoolDrop else { throw InteractionFailure.interrupted }
                        do {
                            try await interaction.move(candidate, to: section, layout: layout, release: release)
                        } catch InteractionFailure.position {
                            // A reordering can invalidate the original AX handle.
                            // Only a fresh match can confirm it. Never retry input.
                            let expected = PlacementGuide(candidate, to: section)
                            guard let found = await readCatalog(arranging: true),
                                  expected.isConfirmed(in: found) else { throw InteractionFailure.position }
                        }
                    }
                }
                if case .assisted = method { dropNote = "已移到「\(section.label)」。" }
                if !editorVisible && !configurationLocked { message = "图标已移到「\(section.label)」。" }
            } catch {
                readPermissions()
                if editorVisible {
                    dropNote = error.localizedDescription
                } else if !configurationLocked { message = error.localizedDescription }
            }
        }
    }
    private func hold(_ window: NSWindow) {
        if heldWindows.insert(ObjectIdentifier(window)).inserted {
            fold.beginHold()
            scheduleCollapse()
            configureHover()
        }
    }
    private func release(_ window: NSWindow) {
        if heldWindows.remove(ObjectIdentifier(window)) != nil {
            fold.endHold()
            scheduleCollapse()
            configureHover()
        }
    }
    private func finishPalette(afterActivation: Bool) {
        cancelPlacement()
        paletteVisible = false
        stopPaletteRefresh()
        layoutUnavailable = false
        items.removeAll()
        let restore = beforePalette
        beforePalette = nil
        if let restore, restore != mode {
            // Do not move an icon out from underneath the menu it just opened.
            if afterActivation { pendingRestore = restore }
            else { setMode(restore) }
        }
        if let window = paletteWindow { release(window) }
    }
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        !operationInProgress || (sender !== paletteWindow && !editorVisible)
    }
    func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow else { return }
        if window === paletteWindow {
            finishPalette(afterActivation: false)
        } else {
            if window === settingsWindow {
                finishEditor()
                permissionWatch?.cancel()
                setRecordingShortcut(false)
                if !preferences.setupCompleted && !testMode { updatePreferences { $0.setupCompleted = true } }
            }
            release(window)
        }
    }
    func showMenu() {
        let menu = NSMenu(); menu.delegate = self
        func add(_ title: String, _ selector: Selector, key: String = "") {
            let item = NSMenuItem(title: title, action: selector, keyEquivalent: key); item.target = self; menu.addItem(item)
        }
        add("管理图标…", #selector(menuSettings), key: ",")
        if mode != .manual { add(mode == .collapsed ? "展开图标" : "折叠图标", #selector(menuToggle)) }
        add(mode == .manual ? "完成整理并折叠" : "在菜单栏整理…", #selector(menuManual))
        if !configurationLocked {
            add(preferences.alwaysHiddenEnabled ? "关闭始终隐藏（移除虚线）" : "显示虚线并整理", #selector(menuPermanent))
        }
        add("图标面板…", #selector(menuPalette))
        add("在面板整理全部…", #selector(menuArrange))
        menu.addItem(.separator())
        add("悬停自动展开", #selector(menuHover))
        menu.items.last?.state = preferences.hoverToExpand ? .on : .off
        menu.addItem(.separator()); add("菜单栏设置…", #selector(menuGeneral))
        add("退出 BarFold", #selector(menuQuit), key: "q")
        self.menu = menu; layout.popUp(menu)
    }
    func menuWillOpen(_ menu: NSMenu) { if !menuHeld { menuHeld = true; fold.beginHold(); scheduleCollapse(); configureHover() } }
    func menuDidClose(_ menu: NSMenu) { if menuHeld { menuHeld = false; fold.endHold(); scheduleCollapse(); configureHover() } }
    @objc private func menuHover() { updatePreferences { $0.hoverToExpand.toggle() } }
    @objc private func menuPermanent() {
        guard !operationInProgress else { return }
        updatePreferences { $0.alwaysHiddenEnabled.toggle() }
        if preferences.alwaysHiddenEnabled { beginManualArrangement() }
    }
    @objc private func menuManual() { toggleManualArrangement() }
    @objc private func menuToggle() { toggle() }
    @objc private func menuPalette() { showPalette() }
    @objc private func menuArrange() { showPalette(arrange: true) }
    @objc private func menuGeneral() { showSettings(page: .general) }
    @objc private func menuSettings() { showSettings() }
    @objc private func menuQuit() { NSApp.terminate(nil) }
    func cleanup() { cancelPlacement(); permissionWatch?.cancel(); timer?.invalidate(); hoverTimer?.invalidate(); stopPaletteRefresh(); layout.cleanup() }
}
