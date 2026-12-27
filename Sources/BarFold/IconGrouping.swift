import AppKit
import BarFoldCore

/// Stored choices and current system positions are deliberately separate.
/// Only the latter can verify a system move, never an optimistic tile update.
struct IconGrouping {
    private var transient: [String: ItemSection] = [:]

    mutating func save(_ item: MenuItem, to section: ItemSection, preferences: Preferences,
                       store: PreferencesStore) throws -> Preferences {
        var next = preferences
        if section == .alwaysHidden { next.alwaysHiddenEnabled = true }
        if let key = item.ruleKey { next.sectionRules[key] = section }
        if next != preferences { try store.save(next) }
        if item.ruleKey == nil { transient[item.id] = section }
        return next
    }

    func apply(_ original: [MenuItem], preferences: Preferences, arranging: Bool) -> [MenuItem] {
        original.compactMap { item in
            var grouped = item
            grouped.systemSection = item.physicalSection
            let choice = item.ruleKey.flatMap { preferences.sectionRules[$0] } ?? transient[item.id]
            grouped.section = choice ?? item.physicalSection
            if grouped.section == .alwaysHidden {
                if !preferences.alwaysHiddenEnabled { grouped.section = .hidden }
                else if !arranging { return nil }
            }
            return grouped
        }
    }
}
