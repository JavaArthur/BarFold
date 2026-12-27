import AppKit
import BarFoldCore
import BarFoldDesign

@MainActor final class NativeSmoke {
    let model: AppModel
    let reportURL: URL
    var fixtures: [NSStatusItem] = []
    var checks: [[String: Any]] = []
    init(model: AppModel, reportURL: URL) { self.model = model; self.reportURL = reportURL }
    static func seedPositions() {
        let names = ["Control", "DividerPad", "Divider", "Fixture", "AlwaysPad", "Always", "Deep"]
        for (index, name) in names.enumerated() {
            let controlPosition = ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 27 ? 1 : 0
            UserDefaults.standard.set(index == 0 ? controlPosition : index + 1000, forKey: "NSStatusItem Preferred Position BarFold.Smoke.Split.\(name)")
        }
    }

    func run() {
        Task { @MainActor in
            let item = NSStatusBar.system.statusItem(withLength: 60)
            item.autosaveName = "BarFold.Smoke.Split.Fixture"
            item.button?.title = "BF.TEST"
            fixtures.append(item)
            model.setMode(.allVisible)
            await settle()
            record("control has native window", model.layout.control.button?.window != nil)
            record("control stays on screen while expanded", controlVisible)
            let expanded = item.button?.window?.frame ?? .zero
            let dividerExpanded = model.layout.divider.button?.window?.frame ?? .zero
            record("expanded fixture is actually on screen", visible(item))
            record("control and divider are correctly ordered", (model.layout.dividerRect?.maxX ?? .infinity) <= (model.layout.control.button?.window?.frame.minX ?? 0))
            model.setMode(.collapsed)
            await settle()
            record("control stays on screen while collapsed", controlVisible)
            let collapsed = item.button?.window?.frame ?? .zero
            let dividerCollapsed = model.layout.divider.button?.window?.frame ?? .zero
            record("native divider window expands", dividerCollapsed.width > dividerExpanded.width + 100)
            record("native fixture is actually hidden", !visible(item))
            model.setMode(.expanded)
            await settle()
            let restored = item.button?.window?.frame ?? .zero
            let dividerRestored = model.layout.divider.button?.window?.frame ?? .zero
            // A clock or another live status item may change width during the test.
            record("native fixture returns to the same position relative to divider",
                   visible(item) && abs((restored.maxX - dividerRestored.minX) - (expanded.maxX - dividerExpanded.minX)) < 3)
            model.updatePreferences { $0.alwaysHiddenEnabled = true }
            model.setMode(.allVisible)
            let deep = NSStatusBar.system.statusItem(withLength: 38)
            deep.autosaveName = "BarFold.Smoke.Split.Deep"
            deep.button?.title = "BF.2"
            fixtures.append(deep)
            await settle()
            record("both fixtures visible while arranging", visible(deep) && visible(item))
            record("fixtures straddle the permanent divider",
                   (deep.button?.window?.frame.maxX ?? .infinity) <= (model.layout.permanentRect?.minX ?? 0) &&
                   (model.layout.permanentRect?.maxX ?? .infinity) <= (item.button?.window?.frame.minX ?? 0))
            model.setMode(.expanded); await settle()
            record("ordinary expansion shows only the regular fixture", visible(item) && !visible(deep))
            model.setMode(.collapsed); await settle()
            record("both sections fold without losing control", !visible(item) && !visible(deep) && controlVisible)
            model.setMode(.allVisible); await settle()
            let labelled = StatusLayout.usesHostedBar
            record("arrange reveals both sections", model.layout.divider.length == (labelled ? 60 : 22) &&
                   model.layout.permanent?.length == (labelled ? 84 : 22))
            if labelled {
                record("hosted menu bar marks both destinations", model.layout.divider.button?.title == "← 折叠" &&
                       model.layout.permanent?.button?.title == "← 始终隐藏")
            }
            record("arrange restores both native fixtures", visible(item) && visible(deep))
            model.updatePreferences { $0.alwaysHiddenEnabled = false }
            record("disabled permanent divider removed", model.layout.permanent == nil)
            model.updatePreferences {
                $0.hoverToExpand = true
                $0.autoCollapseSeconds = 1
                $0.launchCollapsed = true
            }
            model.setMode(.collapsed)
            model.showSettings(page: .general); await settle()
            record("settings pause hover and rehide", !model.hoverMonitorActive && !model.collapseTimerActive && model.mode == .collapsed)
            record("settings window opens", NSApp.windows.contains { $0.title == "BarFold · 设置" && $0.isVisible })
            let permissionBefore = ItemCatalog.accessibilityPermission
            model.showPalette(arrange: true); await settle()
            record("palette opens", NSApp.windows.contains { $0.title == "BarFold · 图标面板" && $0.isVisible })
            record("discovery does not request accessibility", permissionBefore == ItemCatalog.accessibilityPermission)
            record("shared status mark is a native template", model.layout.control.button?.image?.isTemplate == true)
            record("compact status button has a 24-point content width", model.layout.control.length == 24)
            record("palette refresh starts while visible", model.paletteRefreshActive)
            model.updatePreferences { $0.palettePinned = true }
            record("pin raises native palette level", NSApp.windows.contains { $0.title == "BarFold · 图标面板" && $0.level == .floating })
            let revision = model.refreshVersion
            try? await Task.sleep(nanoseconds: 5_500_000_000)
            record("automatic refresh performs a new visible discovery", model.refreshVersion > revision)
            model.updatePreferences { $0.palettePinned = false; $0.paletteAutoRefresh = false }
            record("disabled refresh removes timer", !model.paletteRefreshActive)
            model.updatePreferences { $0.paletteAutoRefresh = true }
            model.closePalette(); await settle()
            record("closing palette stops refresh and releases images", !model.paletteVisible && !model.paletteRefreshActive && model.items.isEmpty)
            model.setMode(.expanded)
            model.showPalette(arrange: true)
            model.finishSetup()
            record("finish setup folds even with arrangement open", !model.paletteVisible && model.mode == .collapsed)
            await settle()
            record("setup closes settings and arms hover", model.mode == .collapsed && model.hoverMonitorActive && model.preferences.setupCompleted)
            if let frame = model.layout.control.button?.window?.frame {
                let center = CGPoint(x: frame.midX, y: frame.midY)
                let outside = CGPoint(x: frame.minX - 10, y: frame.minY)
                model.sampleHover(at: outside, now: 0, dragging: false)
                model.sampleHover(at: center, now: 1, dragging: false)
                model.sampleHover(at: outside, now: 1.2, dragging: false)
                model.sampleHover(at: center, now: 2, dragging: false)
                record("a cancelled hover does not reopen", model.mode == .collapsed)
                model.sampleHover(at: center, now: 2.5, dragging: false)
                record("hover expands and arms real rehide timer", model.mode == .expanded && !model.hoverMonitorActive && model.collapseTimerActive)
                try? await Task.sleep(nanoseconds: 1_600_000_000)
                record("timer re-hides native icons and rearms hover", model.mode == .collapsed && !visible(item) && model.hoverMonitorActive)
            }
            model.updatePreferences { $0.primaryAction = .palette; $0.autoCollapseSeconds = 0 }
            model.setMode(.collapsed)
            model.performPrimaryAction(); await settle()
            record("primary palette action opens native panel", model.paletteVisible)
            record("temporary palette pauses both timers", model.mode == .expanded && !model.collapseTimerActive && !model.hoverMonitorActive)
            let panel = NSApp.windows.first { $0.title == "BarFold · 图标面板" }
            let editor = panel?.firstResponder as? NSTextView
            record("panel opens with the search field editor focused", editor?.isFieldEditor == true)
            model.toggleArrangement(); await settle()
            record("arrangement can be entered without closing the panel", model.isArranging && model.paletteVisible)
            model.items = [MenuItem(id: "smoke-always", pid: 0, title: "Test", appName: "Test", rect: .zero, section: .alwaysHidden, image: nil)]
            model.toggleArrangement()
            record("leaving arrangement immediately releases private entries", model.items.isEmpty)
            await settle()
            record("leaving arrangement keeps panel and hides permanent entries", model.mode == .expanded && model.paletteVisible && !model.items.contains { $0.section == .alwaysHidden })
            model.performPrimaryAction(); await settle()
            record("temporary viewing restores folded state with timers disabled", model.mode == .collapsed && !visible(item))
            record("second primary action closes unpinned panel", !model.paletteVisible && !model.paletteRefreshActive)
            model.updatePreferences { $0.primaryAction = .fold }
            model.setMode(.collapsed); model.layout.control.button?.performClick(nil); await settle()
            record("default primary action still expands icons", model.mode == .expanded)
            model.showPalette(arrange: true); await settle()
            let field = panel?.firstResponder as? NSTextView
            field?.doCommand(by: #selector(NSResponder.cancelOperation(_:)))
            await settle()
            record("Escape in search closes the palette", !model.paletteVisible)
            if model.paletteVisible { model.closePalette() }
            record("arrange from expanded restores expanded state", model.mode == .expanded && visible(item))
            model.setMode(.collapsed)
            model.showPalette()
            model.closePalette()
            await settle()
            record("immediate close cancels deferred discovery", !model.refreshInProgress && model.items.isEmpty && !model.paletteVisible && model.mode == .collapsed)
            model.updatePreferences { $0.hoverToExpand = false }
            record("turning off hover removes the monitor", !model.hoverMonitorActive)
            model.updatePreferences {
                $0.alwaysHiddenEnabled = true
                $0.autoCollapseSeconds = 1
                $0.hoverToExpand = true
                $0.primaryAction = .palette
            }
            model.beginManualArrangement(); await settle()
            record("manual arrangement exposes both sections without a timer",
                   model.mode == .manual && visible(item) && visible(deep) && !model.collapseTimerActive && !model.hoverMonitorActive)
            record("manual divider is labelled and the exit is visible", visible(model.layout.divider) && controlVisible &&
                   model.layout.divider.button?.image != nil && model.layout.divider.button?.title == "← 折叠" &&
                   model.layout.control.button?.title == "完成")
            model.layout.divider.button?.performClick(nil)
            record("clicking the solid marker keeps manual arrangement open", model.mode == .manual)
            model.layout.permanent?.button?.performClick(nil)
            record("clicking the dashed marker keeps manual arrangement open", model.mode == .manual)
            model.showPalette(); await settle()
            model.closePalette(); await settle()
            record("temporary palette returns to manual arrangement", model.mode == .manual && !model.collapseTimerActive)
            model.performPrimaryAction(); await settle()
            record("done overrides the palette preference and restores hover",
                   model.mode == .collapsed && model.hoverMonitorActive && !model.paletteVisible)
            do {
                let first = HotKey(), second = HotKey(), probe = HotKey()
                let a = first.register(key: 64, modifiers: 0x1b00, enabled: true)
                let b = second.register(key: 79, modifiers: 0x1b00, enabled: true)
                let rejected = !first.register(key: 79, modifiers: 0x1b00, enabled: true)
                let preserved = !probe.register(key: 64, modifiers: 0x1b00, enabled: true)
                record("Carbon conflict preserves prior hotkey registration", a && b && rejected && preserved)
            }
            record("normal layout transitions emit no warning", model.message.isEmpty)
            let payload: [String: Any] = ["checks": checks, "failed": checks.filter { !($0["passed"] as? Bool ?? false) }.count,
                "dividerExpanded": NSStringFromRect(dividerExpanded), "controlFrame": NSStringFromRect(model.layout.control.button?.window?.frame ?? .zero), "fixtureExpanded": NSStringFromRect(expanded), "fixtureCollapsed": NSStringFromRect(collapsed),
                "fixtureRestored": NSStringFromRect(restored), "screenRecordingGranted": ItemCatalog.screenPermission,
                "accessibilityGranted": ItemCatalog.accessibilityPermission, "macOS": ProcessInfo.processInfo.operatingSystemVersionString]
            do {
                let data = try JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted, .sortedKeys])
                try data.write(to: reportURL, options: .atomic)
                print(String(data: data, encoding: .utf8)!)
            } catch { fputs("Smoke report failed: \(error)\n", stderr) }
            NSApp.terminate(nil)
        }
    }
    private func visible(_ item: NSStatusItem) -> Bool {
        guard let window = item.button?.window, window.isVisible, window.occlusionState.contains(.visible) else { return false }
        return NSScreen.screens.contains { $0.frame.contains(CGPoint(x: window.frame.midX, y: window.frame.midY)) }
    }
    private var controlVisible: Bool {
        visible(model.layout.control)
    }
    private func settle() async { try? await Task.sleep(nanoseconds: 500_000_000) }
    private func record(_ name: String, _ result: Bool) { checks.append(["name": name, "passed": result]) }
    func cleanup() { for item in fixtures { NSStatusBar.system.removeStatusItem(item) }; fixtures.removeAll() }
}
