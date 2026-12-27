import AppKit
import BarFoldCore
import UniformTypeIdentifiers

enum MenuOrderError: LocalizedError {
    case wrongFile, noAccess, unsupported, ambiguous, changed, unconfirmed

    var errorDescription: String? {
        switch self {
        case .wrongFile: return "请选择菜单栏布局文件 com.apple.MenuBar.plist。"
        case .noAccess: return "请重新连接系统菜单栏。"
        case .unsupported: return "无法读取当前系统的图标顺序。"
        case .ambiguous: return "无法唯一确定系统位置，未改动菜单栏。"
        case .changed: return "菜单栏位置已变化，已取消同步。"
        case .unconfirmed: return "系统尚未确认新位置。"
        }
    }
}

/// A single shared layout key. The user grants the file, never the directory.
/// cfprefsd owns the file. Replacing the plist on disk would bypass its cache.
struct MenuOrderTable {
    let file: URL
    private static let field = "TrailingItemPreferredPositions" as CFString
    private var domain: CFString { file.deletingPathExtension().path as CFString }

    private func read() throws -> [String: Any] {
        guard (try? file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true,
              CFPreferencesSynchronize(domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost),
              let entries = CFPreferencesCopyValue(Self.field, domain, kCFPreferencesCurrentUser,
                                                    kCFPreferencesAnyHost) as? [String: Any],
              !entries.isEmpty else { throw MenuOrderError.noAccess }
        return entries
    }

    func weights() throws -> [String: Double] {
        let raw = try read()
        var weights = [String: Double]()
        for (key, value) in raw {
            guard let number = value as? NSNumber,
                  CFGetTypeID(number) != CFBooleanGetTypeID(), number.doubleValue.isFinite
            else { throw MenuOrderError.unsupported }
            weights[key] = number.doubleValue
        }
        return weights
    }

    func commit(_ edit: (key: String, weight: Double), matching expected: [String: Double]) throws {
        // An external rearrangement between planning and saving wins.
        var values = try read()
        guard edit.weight.isFinite, edit.weight > 0, values[edit.key] != nil,
              values.count == expected.count, values.allSatisfy({ key, value in
                  guard let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID()
                  else { return false }
                  return expected[key] == number.doubleValue
              }) else { throw MenuOrderError.changed }
        values[edit.key] = edit.weight
        CFPreferencesSetValue(Self.field, values as CFDictionary, domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        guard CFPreferencesSynchronize(domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost),
              try weights()[edit.key] == edit.weight else { throw MenuOrderError.unconfirmed }
    }
}

@MainActor final class MenuBarLayoutAccess {
    private static let target = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Group Containers/com.apple.MenuBar/Library/Preferences/com.apple.MenuBar.plist")
    private let bookmark: URL
    private var selectedFile: URL?

    init(configURL: URL) {
        bookmark = configURL.deletingLastPathComponent().appendingPathComponent("MenuBarLayout.bookmark")
    }

    func restore() -> Bool {
        guard StatusLayout.usesHostedBar, let data = try? Data(contentsOf: bookmark) else { return false }
        var stale = false
        guard let file = try? URL(resolvingBookmarkData: data, options: [.withSecurityScope, .withoutUI],
                                  relativeTo: nil, bookmarkDataIsStale: &stale),
              Self.valid(file) else { return false }
        selectedFile = file
        do {
            try withTable {
                _ = try $0.weights()
                if stale { try remember(file) }
            }
            return true
        } catch {
            selectedFile = nil
            return false
        }
    }

    private static func valid(_ file: URL) -> Bool {
        file.isFileURL && file.standardizedFileURL.path == target.standardizedFileURL.path &&
            file.resolvingSymlinksInPath().path == target.standardizedFileURL.path
    }

    func choose(in window: NSWindow) async throws -> Bool {
        let picker = NSOpenPanel()
        picker.title = "连接系统菜单栏"
        picker.message = "只选择 com.apple.MenuBar.plist。拖放或选择分区时，BarFold 只调整对应图标的排序。"
        picker.prompt = "连接"
        picker.canChooseFiles = true
        picker.canChooseDirectories = false
        picker.allowsMultipleSelection = false
        picker.canCreateDirectories = false
        picker.directoryURL = Self.target.deletingLastPathComponent()
        picker.nameFieldStringValue = Self.target.lastPathComponent
        picker.allowedContentTypes = [.propertyList]
        guard await picker.beginSheetModal(for: window) == .OK, let file = picker.url else { return false }
        guard Self.valid(file) else { throw MenuOrderError.wrongFile }
        let started = file.startAccessingSecurityScopedResource()
        defer { if started { file.stopAccessingSecurityScopedResource() } }
        _ = try MenuOrderTable(file: file).weights()
        try remember(file)
        selectedFile = file
        return true
    }

    private func remember(_ file: URL) throws {
        let data = try file.bookmarkData(options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil)
        try FileManager.default.createDirectory(at: bookmark.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: bookmark, options: .atomic)
    }

    func withTable<T>(_ action: (MenuOrderTable) throws -> T) throws -> T {
        guard let file = selectedFile, Self.valid(file) else { throw MenuOrderError.noAccess }
        let started = file.startAccessingSecurityScopedResource()
        defer { if started { file.stopAccessingSecurityScopedResource() } }
        return try action(MenuOrderTable(file: file))
    }
}
