import Foundation
import BarFoldCore

func checkSectionRules() {
    check("section keys survive reordering and distinguish bundles and AX identifiers") {
        let items: [(bundle: String?, identifier: String?)] = [
            ("com.apple.controlcenter", "wifi"), ("com.apple.controlcenter", "sound"),
            ("org.example.other", "wifi"), ("org.example.single", nil)
        ]
        let keys = SectionRules.keys(for: items)
        return Set(keys.compactMap { $0 }).count == items.count &&
            SectionRules.keys(for: Array(items.reversed())) == Array(keys.reversed())
    }
    check("ambiguous identifiers and missing owners cannot share a persistent section") {
        let keys = SectionRules.keys(for: [
            ("org.example.app", "main"), ("org.example.App", "main"), ("org.example.app", nil),
            ("org.example.other", nil), ("org.example.other", "  "),
            ("com.apple.controlcenter", nil), ("com.apple.systemuiserver", "  "),
            ("com.apple.MenuBarAgent", nil),
            ("com.apple.controlcenter", "same"), ("com.apple.controlcenter", "same"),
            (nil, "main"), (" ", "main")
        ])
        return keys.count == 12 && keys.allSatisfy { $0 == nil }
    }
    check("a named sibling suppresses only the anonymous fallback") {
        let bundle = "org.example.helper"
        let keys = SectionRules.keys(for: [(bundle, nil), (bundle, "status")])
        return keys[0] == nil && keys[1] != nil &&
            keys[1] == SectionRules.keys(for: [(bundle, "status")])[0] &&
            keys[1] != SectionRules.keys(for: [(bundle, nil)])[0]
    }
    check("v1 assisted drag settings migrate without creating rules or retaining the old switch") {
        var old = Preferences()
        old.autoCollapseSeconds = 1
        old.hoverToExpand = true
        old.alwaysHiddenEnabled = true
        guard var json = try JSONSerialization.jsonObject(with: JSONEncoder().encode(old)) as? [String: Any]
        else { return false }
        json.removeValue(forKey: "sectionRules")
        json["assistedPoolDrop"] = true
        let data = try JSONSerialization.data(withJSONObject: json)
        var restored = try JSONDecoder().decode(Preferences.self, from: data)
        guard restored == old, restored.sectionRules.isEmpty else { return false }
        restored.sectionRules = ["ax:org.example.app:main": .alwaysHidden, "app:org.example.other": .hidden]
        let saved = try JSONEncoder().encode(restored)
        guard let encoded = try JSONSerialization.jsonObject(with: saved) as? [String: Any],
              encoded["assistedPoolDrop"] == nil else { return false }
        return try JSONDecoder().decode(Preferences.self, from: saved) == restored
    }
}
