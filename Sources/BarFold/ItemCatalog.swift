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
    let section: ItemSection
    var image: NSImage?
    var isScreenshot = false
    var axElement: AXUIElement?
    var window: StatusWindow?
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

    func currentRect(verifyPointer: Bool = false) -> CGRect? {
        guard let info = CGWindowListCopyWindowInfo(.optionIncludingWindow, id) as? [[String: Any]],
              let current = info.compactMap(StatusWindow.init).first(where: { $0.id == id && $0.pid == pid })
        else { return nil }
        if verifyPointer {
            let center = CGPoint(x: current.rect.midX, y: current.rect.midY)
            guard let above = CGWindowListCopyWindowInfo([.optionOnScreenAboveWindow, .excludeDesktopElements], id) as? [[String: Any]],
                  !above.contains(where: { value in
                      guard let bounds = value[kCGWindowBounds as String] as? NSDictionary,
                            let frame = CGRect(dictionaryRepresentation: bounds) else { return false }
                      return frame.contains(center)
                  }) else { return nil }
        }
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

    // Nonisolated async work keeps blocking AX messages off the AppKit run loop.
    func discover(divider: CGRect, always: CGRect?, includeAlwaysHidden: Bool) async -> [MenuItem] {
        let screens = await MainActor.run { NSScreen.screens.map { StatusLayout.quartzRect($0.frame) } }
        guard let screen = screens.first(where: { $0.contains(CGPoint(x: divider.maxX - 1, y: divider.midY)) }) else { return [] }

        func section(of rect: CGRect) -> ItemSection? {
            CatalogPolicy.section(of: rect, divider: divider, alwaysDivider: always, screen: screen,
                                  includeAlwaysHidden: includeAlwaysHidden)
        }

        var results: [MenuItem] = []
        var hosts = Set<pid_t>()
        if Self.accessibilityPermission {
            let own = ProcessInfo.processInfo.processIdentifier
            for app in NSWorkspace.shared.runningApplications {
                if Task.isCancelled { return [] }
                let pid = app.processIdentifier
                guard pid > 0, pid != own else { continue }
                if app.bundleIdentifier == "com.apple.controlcenter" { hosts.insert(pid) }
                let name = app.localizedName ?? "未知应用"
                for element in StatusAccessibility.extras(pid: pid) {
                    if Task.isCancelled { return [] }
                    guard StatusAccessibility.pid(of: element) == pid,
                          let rect = StatusAccessibility.rect(of: element),
                          let section = section(of: rect) else { continue }
                    // Hidden elements sometimes retain their last on-screen frame.
                    if !includeAlwaysHidden, always != nil, !StatusAccessibility.hit(element, at: rect) { continue }
                    let id = StatusAccessibility.identity(of: element, pid: pid)
                    results.append(MenuItem(id: id, pid: pid, title: StatusAccessibility.title(of: element) ?? name,
                                            appName: name, rect: rect, section: section, image: app.icon, axElement: element))
                }
            }
            let indices = CatalogPolicy.preferredIndices(results.map { ($0.id, $0.rect, hosts.contains($0.pid)) })
            results = indices.map { results[$0] }
        }

        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        for info in list {
            if Task.isCancelled { return [] }
            guard let window = StatusWindow(info), let section = section(of: window.rect) else { continue }
            let app = NSRunningApplication(processIdentifier: window.pid)
            if app?.bundleIdentifier == "com.apple.controlcenter" { hosts.insert(window.pid) }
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
                                    rect: window.rect, section: section, image: app?.icon, window: window))
        }

        results.sort { $0.rect.minX < $1.rect.minX }
        var unknown = 0
        for index in results.indices where hosts.contains(results[index].pid) && results[index].title == results[index].appName {
            unknown += 1
            results[index].title = "待识别图标 \(unknown)"
        }
        return results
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
