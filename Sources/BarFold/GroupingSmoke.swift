import AppKit
import BarFoldCore

@MainActor enum GroupingSmoke {
    static func run(directory: URL) throws {
        let store = PreferencesStore(url: directory.appendingPathComponent("rules.json"))
        var group = IconGrouping()
        var item = IconPoolFixtures.make()[0]
        item.ruleKey = "app:com.example.demo"
        var choices = try group.save(item, to: .alwaysHidden, preferences: Preferences(), store: store)
        let restarted = IconGrouping()
        let loaded = try store.load()
        let edit = restarted.apply([item], preferences: loaded, arranging: true)
        guard loaded == choices, choices.alwaysHiddenEnabled, edit.first?.section == .alwaysHidden,
              edit.first?.physicalSection == .visible, edit.first?.localOnly == true,
              restarted.apply([item], preferences: loaded, arranging: false).isEmpty else { throw failure("hidden rule") }
        choices = try group.save(item, to: .hidden, preferences: choices, store: store)
        guard restarted.apply([item], preferences: choices, arranging: false).first?.section == .hidden
        else { throw failure("folded lookup") }
        var other = IconPoolFixtures.make()[1]
        other.ruleKey = nil
        choices = try group.save(other, to: .alwaysHidden, preferences: choices, store: store)
        guard group.apply([other], preferences: choices, arranging: false).isEmpty,
              restarted.apply([other], preferences: choices, arranging: false).first?.section == .visible
        else { throw failure("ambiguous item persisted") }
        print("PASS persistent grouping, local vs physical sections, search privacy and session-only identities")

        // Exercise the production preferences adapter on a disposable, unrelated
        // domain. No reference to the real layout or its bookmark in this test.
        let url = directory.appendingPathComponent("order-\(UUID().uuidString).plist")
        let target = "status:com.example.demo::Item-0"
        let prefix = "status:BarFold::BarFold."
        let original: [String: Double] = [target: 80, prefix+"Divider": 240, prefix+"DividerPad": 220,
                                          prefix+"Always": 520, prefix+"AlwaysPad": 480, "module:WiFi": 670]
        let key = "TrailingItemPreferredPositions"
        let fixture: [String: Any] = [key: original, "Unrelated": ["unchanged"]]
        try PropertyListSerialization.data(fromPropertyList: fixture, format: .binary, options: 0).write(to: url)
        let table = MenuOrderTable(file: url)
        let before = try table.weights()
        guard before == original, let editPlan = MenuOrder.edit(weights: before, bundle: "com.example.demo",
                identifier: nil, single: true, destination: .alwaysHidden, permanent: true)
        else { throw failure("read fixture") }
        try table.commit(editPlan, matching: before)
        var expected = original
        expected[target] = editPlan.weight
        guard editPlan.weight > 520, editPlan.weight < 670, try table.weights() == expected,
              let disk = try PropertyListSerialization.propertyList(from: Data(contentsOf: url), format: nil) as? [String: Any],
              disk[key] as? [String: Double] == expected,
              disk["Unrelated"] as? [String] == ["unchanged"] else { throw failure("single-key write") }
        do {
            try table.commit((target, 1), matching: before)
            throw failure("stale snapshot accepted")
        } catch MenuOrderError.changed {}
        guard try table.weights() == expected else { throw failure("stale snapshot changed table") }
        print("PASS file-backed CFPreferences isolation, one position changed, stale writes rejected")
    }

    private static func failure(_ note: String) -> NSError {
        NSError(domain: "GroupingSmoke", code: 1, userInfo: [NSLocalizedDescriptionKey: note])
    }
}
