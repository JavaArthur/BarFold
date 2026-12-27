import AppKit
import ScreenCaptureKit
import ApplicationServices
import BarFoldCore

struct MenuItem: Identifiable {
    let id: String
    let pid: pid_t
    var title: String
    let appName: String
    let rect: CGRect
    var section: ItemSection
    var image: NSImage?
    var isScreenshot = false
    var axElement: AXUIElement?
    var window: StatusWindow?
    var bundleID: String?
    var identifier: String?
    var ruleKey: String?
    var systemSection: ItemSection?
    var physicalSection: ItemSection { systemSection ?? section }
    var localOnly: Bool { section != physicalSection }
}

// Control Center can host another application's icon. Keep its window identity
// separate from the PID of the AX element that owns the action.
struct StatusWindow {
    let id: CGWindowID
    let pid: pid_t
    let rect: CGRect
    let title: String

    init?(_ info: [String: Any]) {
        guard info[kCGWindowLayer as String] as? Int == Int(CGWindowLevelForKey(.statusWindow)),
              info[kCGWindowIsOnscreen as String] as? Bool == true,
              let id = info[kCGWindowNumber as String] as? CGWindowID,
              let pid = info[kCGWindowOwnerPID as String] as? pid_t, pid > 0,
              pid != ProcessInfo.processInfo.processIdentifier,
              let bounds = info[kCGWindowBounds as String] as? NSDictionary,
              let rect = CGRect(dictionaryRepresentation: bounds) else { return nil }
        let title = info[kCGWindowName as String] as? String ?? ""
        guard !title.contains("StatusItemClone"), !title.contains("Status Item Clone") else { return nil }
        self.id = id
        self.pid = pid
        self.rect = rect
        self.title = title
    }

    func currentRect() -> CGRect? {
        guard let info = CGWindowListCopyWindowInfo(.optionIncludingWindow, id) as? [[String: Any]],
              let current = info.compactMap(StatusWindow.init).first(where: { $0.id == id && $0.pid == pid })
        else { return nil }
        return current.rect
    }
}

final class ItemCatalog {
    static var screenPermission: Bool { CGPreflightScreenCaptureAccess() }
    static var accessibilityPermission: Bool { AXIsProcessTrusted() }
    static func requestAccessibility() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
    }
    static func requestScreenRecording() { _ = CGRequestScreenCaptureAccess() }

    // A hosted drag may publish the label, pad and control positions on
    // different frames. Retry only the read, never a gesture or AX action.
    @MainActor static func stableRead(layout: () -> CatalogLayout?,
                                     scan: (CatalogLayout) async -> [MenuItem]) async -> [MenuItem]? {
        for delay in [0, 150, 300] {
            if delay > 0 {
                do { try await Task.sleep(for: .milliseconds(delay)) } catch { return nil }
            }
            guard !Task.isCancelled else { return nil }
            guard let before = layout() else { continue }
            let found = await scan(before)
            guard !Task.isCancelled else { return nil }
            if layout() == before { return found }
        }
        return nil
    }

    func discover(_ layout: CatalogLayout, includeAlwaysHidden: Bool) async -> [MenuItem] {
        await discover(divider: layout.divider, always: layout.always,
                       includeAlwaysHidden: includeAlwaysHidden, excluding: layout.excluding)
    }

    // Nonisolated async work keeps blocking AX messages off the AppKit run loop.
    func discover(divider: CGRect, always: CGRect?, includeAlwaysHidden: Bool, excluding: [CGRect] = []) async -> [MenuItem] {
        let screens = await MainActor.run { NSScreen.screens.map { StatusLayout.quartzRect($0.frame) } }
        guard let screen = screens.first(where: { $0.contains(CGPoint(x: divider.maxX - 1, y: divider.midY)) }) else { return [] }

        @Sendable func section(of rect: CGRect) -> ItemSection? {
            CatalogPolicy.section(of: rect, divider: divider, alwaysDivider: always, screen: screen,
                                  includeAlwaysHidden: includeAlwaysHidden, excluding: excluding)
        }

        let systemHosts = ["com.apple.controlcenter", "com.apple.systemuiserver", "com.apple.MenuBarAgent"]
        var hosts = Set<pid_t>()
        func distinct(_ items: [MenuItem]) -> [MenuItem] {
            let indices = CatalogPolicy.preferredIndices(items.map { ($0.id, $0.rect, hosts.contains($0.pid)) })
            return indices.map { items[$0] }
        }
        var results: [MenuItem] = []
        if Self.accessibilityPermission {
            let own = ProcessInfo.processInfo.processIdentifier
            let apps = NSWorkspace.shared.runningApplications
            let hostedFrames = StatusAccessibility.hostedBarFrames(screen: screen, divider: divider)
            hosts = Set(apps.filter { systemHosts.contains($0.bundleIdentifier ?? "") }.map(\.processIdentifier))
            let pids = apps.map(\.processIdentifier).filter { $0 > 0 && $0 != own }
            let hostPIDs = hosts
            @Sendable func readExtras(_ pid: pid_t) -> [MenuItem] {
                guard !Task.isCancelled else { return [] }
                var items: [MenuItem] = []
                for element in StatusAccessibility.extras(pid: pid) {
                    if Task.isCancelled { return [] }
                    // A system host may expose a child whose AX owner is a different process.
                    guard let owner = StatusAccessibility.pid(of: element), owner > 0, owner != own,
                          owner == pid || hostPIDs.contains(pid),
                          let snapshot = StatusAccessibility.snapshot(of: element, pid: owner),
                          let section = section(of: snapshot.rect) else { continue }
                    guard CatalogPolicy.shouldListExtra(snapshot.rect, hostedFrames: hostedFrames,
                                                        requireHitWithoutHost: !includeAlwaysHidden && always != nil,
                                                        hit: StatusAccessibility.hit(element, at: snapshot.rect)) else { continue }
                    let app = NSRunningApplication(processIdentifier: owner)
                    let name = app?.localizedName ?? "未知应用"
                    // A Control Center proxy may omit the identifier present
                    // on its hit-tested child (clock, Wi-Fi, etc).
                    let identifier = hostPIDs.contains(owner)
                        ? StatusAccessibility.identifier(at: snapshot.rect, for: element) ?? snapshot.identifier
                        : snapshot.identifier
                    items.append(MenuItem(id: snapshot.id, pid: owner, title: snapshot.title ?? name,
                                          appName: name, rect: snapshot.rect, section: section,
                                          image: app?.icon, axElement: element,
                                          bundleID: app?.bundleIdentifier, identifier: identifier))
                }
                return items
            }

            // Bound concurrent blocking requests. A stalled process should not
            // serialize every app behind its AX timeout or exhaust the thread pool.
            results = await withTaskGroup(of: [MenuItem].self) { group in
                var remaining = pids.makeIterator()
                var items: [MenuItem] = []
                for _ in 0..<min(4, pids.count) {
                    if let pid = remaining.next() { group.addTask { readExtras(pid) } }
                }
                for await batch in group {
                    if Task.isCancelled { group.cancelAll(); return [] }
                    items.append(contentsOf: batch)
                    if let pid = remaining.next() { group.addTask { readExtras(pid) } }
                }
                return items
            }
            if Task.isCancelled { return [] }
            // Merge duplicate AX owners before pairing windows. A proxy would
            // otherwise consume the window belonging to the actual owner.
            results.sort { $0.id < $1.id }
            results = distinct(results)
        }

        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        for info in list {
            if Task.isCancelled { return [] }
            guard let window = StatusWindow(info), let section = section(of: window.rect) else { continue }
            let app = NSRunningApplication(processIdentifier: window.pid)
            if systemHosts.contains(app?.bundleIdentifier ?? "") { hosts.insert(window.pid) }
            let matches = results.indices.filter { CatalogPolicy.samePosition(results[$0].rect, window.rect) }
            if let index = matches.first(where: { results[$0].pid == window.pid }) {
                results[index].window = window
                continue
            }
            if hosts.contains(window.pid), matches.count == 1, let index = matches.first {
                if results[index].window == nil { results[index].window = window }
                continue
            }
            let name = app?.localizedName ?? info[kCGWindowOwnerName as String] as? String ?? "未知应用"
            results.append(MenuItem(id: "window:\(window.pid):\(window.id)", pid: window.pid,
                                    title: window.title.isEmpty ? name : window.title, appName: name,
                                    rect: window.rect, section: section, image: app?.icon, window: window,
                                    bundleID: app?.bundleIdentifier))
        }

        // Native windows discovered after a host AX proxy also take precedence.
        results = distinct(results).sorted { $0.rect.minX < $1.rect.minX }
        let keys = SectionRules.keys(for: results.map { ($0.bundleID, $0.identifier) })
        for i in results.indices {
            results[i].ruleKey = keys[i]
            if results[i].bundleID == "com.apple.TextInputMenuAgent" {
                results[i].image = NSImage(systemSymbolName: "keyboard", accessibilityDescription: "输入法")
                if results[i].title == results[i].appName { results[i].title = "输入法" }
            }
        }
        var unknown = 0
        for index in results.indices where hosts.contains(results[index].pid) {
            let module = results[index].identifier?.lowercased()
            let moduleLabels = ["com.apple.menuextra.wifi": "Wi-Fi", "com.apple.menuextra.clock": "时钟",
                                "com.apple.menuextra.controlcenter": "控制中心"]
            if let module, let label = moduleLabels[module] {
                results[index].title = label
                if let name = Self.systemSymbol(for: label) {
                    results[index].image = NSImage(systemSymbolName: name, accessibilityDescription: label)
                }
            } else if results[index].title == results[index].appName {
                unknown += 1
                results[index].title = "待识别图标 \(unknown)"
            } else if let name = Self.systemSymbol(for: results[index].title),
                      let image = NSImage(systemSymbolName: name, accessibilityDescription: results[index].title) {
                results[index].image = image
            }
        }
        return results
    }

    // A single Control Center process can return the same application icon
    // for several distinct extras. Use neutral glyphs, never an inferred status.
    static func systemSymbol(for title: String) -> String? {
        let normalized = title.lowercased().replacingOccurrences(of: "‑", with: "-")
        let names = [
            ("clock", ["时钟", "clock"]),
            ("wifi", ["wi-fi", "wifi", "无线局域网"]),
            ("speaker.wave.2", ["声音", "音量", "sound", "volume"]),
            ("bolt", ["电池", "battery"]),
            ("switch.2", ["控制中心", "control center"]),
            ("display", ["显示器", "display"]),
            ("moon", ["专注模式", "focus"]),
            ("magnifyingglass", ["聚焦", "spotlight"]),
            ("rectangle.on.rectangle", ["屏幕镜像", "screen mirroring"]),
            ("keyboard", ["输入法", "输入菜单", "input menu"]),
            ("clock", ["时钟", "clock"])
        ]
        return names.first { $0.1.contains(where: normalized.hasPrefix) }?.0
    }

    func thumbnails(for items: [MenuItem]) async -> [String: NSImage] {
        guard items.contains(where: { $0.window != nil }), Self.screenPermission, !Task.isCancelled else { return [:] }
        do {
            let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true)
            var images: [String: NSImage] = [:]
            for window in content.windows {
                if Task.isCancelled { return [:] }
                guard let item = items.first(where: { $0.window?.id == window.windowID }),
                      let source = item.window, window.owningApplication?.processID == source.pid,
                      window.windowLayer == Int(CGWindowLevelForKey(.statusWindow)), window.isOnScreen,
                      window.frame == source.rect, source.currentRect() == source.rect else { continue }
                let filter = SCContentFilter(desktopIndependentWindow: window)
                let config = SCStreamConfiguration()
                config.width = Int(window.frame.width * 2)
                config.height = Int(window.frame.height * 2)
                config.showsCursor = false
                config.ignoreShadowsSingleWindow = true
                if let cgImage = try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config) {
                    images[item.id] = NSImage(cgImage: cgImage, size: window.frame.size)
                }
            }
            return images
        } catch { return [:] }
    }
}
