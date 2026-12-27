import AppKit
import BarFoldCore

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate {
    var model: AppModel?
    var smoke: NativeSmoke?
    private var previewWindow: NSWindow?
    func applicationDidFinishLaunching(_ notification: Notification) {
        let arguments = CommandLine.arguments
        if arguments.contains("--offscreen-smoke") {
            NSApp.setActivationPolicy(.prohibited)
            guard let index = arguments.firstIndex(of: "--report"), arguments.indices.contains(index + 1) else { exit(2) }
            Task {
                do {
                    try await OffscreenSmoke.run(directory: URL(fileURLWithPath: arguments[index + 1]))
                    exit(0)
                } catch {
                    fputs("Offscreen checks failed: \(error)\n", stderr)
                    exit(1)
                }
            }
            return
        }
        if Bundle.main.bundleIdentifier == "cn.aichanning.BarFold.PoolPreview" {
            if arguments.contains("--verify-pool-drag") {
                NSApp.setActivationPolicy(.prohibited)
                do {
                    try PoolDragSmoke.run(windowDispatch: true)
                    exit(0)
                } catch {
                    fputs("Pool drag failed: \(error.localizedDescription)\n", stderr)
                    exit(1)
                }
            }
            let window = PoolPreview.makeWindow()
            previewWindow = window
            if arguments.contains("--check-preview") {
                print("previewOnly=\(model == nil) visible=\(window.isVisible) key=\(window.isKeyWindow)")
                exit(model == nil && !window.isVisible && !window.isKeyWindow ? 0 : 1)
            }
            if arguments.contains("--background-preview") {
                window.orderBack(nil)
            } else {
                window.makeKeyAndOrderFront(nil)
                NSApp.activate(ignoringOtherApps: true)
            }
            return
        }
        let isSmoke = arguments.contains("--native-smoke")
        if !isSmoke, let id = Bundle.main.bundleIdentifier,
           NSRunningApplication.runningApplications(withBundleIdentifier: id).contains(where: { $0.processIdentifier != ProcessInfo.processInfo.processIdentifier }) {
            NSApp.terminate(nil); return
        }
        let config: URL
        if let index = arguments.firstIndex(of: "--config"), arguments.indices.contains(index + 1) {
            config = URL(fileURLWithPath: arguments[index + 1])
        } else {
            let bundleID = Bundle.main.bundleIdentifier ?? "cn.aichanning.BarFold"
            if isSmoke || bundleID == "cn.aichanning.BarFold.Smoke" || bundleID == "cn.aichanning.BarFold.Review" {
                // Reopening a QA bundle without arguments must never load the production configuration.
                config = FileManager.default.temporaryDirectory.appendingPathComponent("BarFold-QA/\(bundleID)/config.json")
            } else {
                config = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("BarFold/config.json")
            }
        }
        let appMenu = NSMenu()
        let rootItem = NSMenuItem(); appMenu.addItem(rootItem)
        let actions = NSMenu(); rootItem.submenu = actions
        let quit = NSMenuItem(title: "退出 BarFold", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        quit.target = NSApp; actions.addItem(quit); NSApp.mainMenu = appMenu
        if isSmoke { NativeSmoke.seedPositions() }
        let model = AppModel(configURL: config, testMode: isSmoke, arrange: arguments.contains("--arrange")); self.model = model
        if isSmoke {
            let report: String
            if let i = arguments.firstIndex(of: "--report"), arguments.indices.contains(i + 1) { report = arguments[i + 1] }
            else { report = "/tmp/BarFold-smoke.json" }
            let smoke = NativeSmoke(model: model, reportURL: URL(fileURLWithPath: report)); self.smoke = smoke
            smoke.run()
        } else {
            model.start()
            if arguments.contains("--settings") { model.showSettings() }
            if arguments.contains("--diagnose-layout") {
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                    // Only inspect our own buttons. No desktop capture or accessibility access.
                    print("mode=\(model.mode.rawValue) rehideTimer=\(model.collapseTimerActive) hoverMonitor=\(model.hoverMonitorActive)")
                    print("accessibility=\(model.accessibilityGranted) layoutConnected=\(model.layoutAccessGranted) thumbnailsAllowed=\(model.screenGranted)")
                    for item in [model.layout.control, model.layout.divider, model.layout.permanent].compactMap({ $0 }) {
                        guard let button = item.button, let window = button.window else {
                            print("missing status button")
                            continue
                        }
                        let frame = window.frame
                        let visible = window.isVisible && window.occlusionState.contains(.visible) &&
                            NSScreen.screens.contains { $0.frame.contains(CGPoint(x: frame.midX, y: frame.midY)) }
                        let image = button.cell?.imageRect(forBounds: button.bounds) ?? .zero
                        print("\(item.autosaveName ?? "?") visible=\(visible) frame=\(frame) title=\(button.title) image=\(image)")
                    }
                    print("pairedBoundary=\(model.layout.dividerRect != nil)")
                    if let divider = model.layout.dividerRect, model.preferences.alwaysHiddenEnabled && model.mode.showsAllSections {
                        print("pairedPermanentOnLeft=\(model.layout.permanentRect.map { $0.maxX <= divider.minX } ?? false)")
                    }
                    fflush(stdout)
                    if arguments.contains("--diagnose-items"), model.mode.showsAllSections {
                        // Same read-only lookup as the editor. Never print titles, IDs, or thumbnails.
                        Task { @MainActor in
                            guard let found = await ItemCatalog.stableRead(layout: { model.layout.catalogLayout },
                                scan: { await ItemCatalog().discover($0, includeAlwaysHidden: true) })
                            else { print("catalogLayout=unavailable"); fflush(stdout); return }
                            print("catalogCount=\(found.count) unique=\(Set(found.map(\.id)).count)")
                            print("visible=\(found.filter { $0.section == .visible }.count) hidden=\(found.filter { $0.section == .hidden }.count) alwaysHidden=\(found.filter { $0.section == .alwaysHidden }.count)")
                            fflush(stdout)
                        }
                    }
                }
            }
        }
    }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if let previewWindow { previewWindow.makeKeyAndOrderFront(nil) }
        else { model?.showSettings() }
        return true
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        previewWindow != nil
    }
    func applicationWillTerminate(_ notification: Notification) { smoke?.cleanup(); model?.cleanup() }
}
MainActor.assumeIsolated {
    let application = NSApplication.shared
    application.setActivationPolicy(.accessory)
    let delegate = AppDelegate()
    application.delegate = delegate
    withExtendedLifetime(delegate) { application.run() }
}
