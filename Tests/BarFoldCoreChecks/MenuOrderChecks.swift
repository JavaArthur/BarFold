import Foundation
import BarFoldCore

func checkMenuOrder() {
    let owner = "org.example.app"
    let source = "status:\(owner)::Item-0"
    let prefix = "status:cn.aichanning.BarFold::BarFold."
    let adhoc = "status:BarFold::BarFold."
    func layout(_ marker: String) -> [String: Double] {
        [source: 5, marker + "DividerPad": 20, marker + "Divider": 30,
         marker + "AlwaysPad": 50, marker + "Always": 60, "parked": 0]
    }
    let base = layout(prefix)
    func edit(_ weights: [String: Double], _ destination: ItemSection = .hidden,
              bundle: String = "org.example.app", id: String? = "Item-0", single: Bool = true,
              permanent: Bool = true) -> (key: String, weight: Double)? {
        MenuOrder.edit(weights: weights, bundle: bundle, identifier: id, single: single,
                       destination: destination, permanent: permanent)
    }

    check("menu order edits just the requested item in the nearest free interval for each section") {
        var weights = base
        weights["visible"] = 18
        weights["hidden"] = 36
        weights["deep"] = 70
        weights["insideDivider"] = 25
        weights["insideAlways"] = 55
        for (section, expected) in [(ItemSection.visible, 19.0), (.hidden, 33.0), (.alwaysHidden, 65.0)] {
            guard let answer = edit(weights, section), answer.key == source, answer.weight == expected,
                  !weights.values.contains(answer.weight) else { return false }
        }
        return true
    }
    check("menu order supports open ends, one divider and inactive zero-weight slots") {
        var weights = base
        guard edit(weights, .visible)?.weight == 10, edit(weights, .hidden)?.weight == 40,
              edit(weights, .alwaysHidden)?.weight == 70 else { return false }
        weights[prefix + "Always"] = nil
        weights[prefix + "AlwaysPad"] = nil
        return edit(weights, .alwaysHidden, permanent: false) == nil &&
            edit(weights, .hidden, permanent: false)?.weight == 40 && edit(weights) == nil
    }
    check("menu order needs exactly one complete marker family with correctly ordered pads") {
        var weights = layout(adhoc)
        guard edit(weights, .alwaysHidden)?.weight == 70 else { return false }
        weights[adhoc + "Always"] = nil
        weights[prefix + "Always"] = 60
        guard edit(weights) == nil else { return false }
        weights = layout(adhoc).merging(base) { current, _ in current }
        guard edit(weights) == nil else { return false }
        weights = base
        weights[prefix + "AlwaysPad"] = 29
        guard edit(weights) == nil else { return false }
        weights = base
        weights[prefix + "DividerPad"] = 30
        return edit(weights) == nil
    }
    check("status keys require the correct owner and exact item or an unambiguous singleton") {
        var weights = base
        weights["status:org.example.app2::Item-0"] = 11
        guard edit(weights, id: nil)?.key == source, edit(weights, id: "different")?.key == source,
              edit(weights, id: nil, single: false) == nil, edit(weights, bundle: "org.example") == nil
        else { return false }
        weights["status:\(owner)::Item-01"] = 13
        return edit(weights, single: false)?.key == source &&
            edit(weights, id: nil) == nil && edit(weights, id: "Item") == nil &&
            edit(weights, id: "item-0", single: false) == nil
    }
    check("only unambiguous matching system modules can be reordered") {
        var weights = base
        let host = "com.apple.controlcenter"
        let identifier = "com.apple.menuextra.wifi"
        weights["module:WiFi"] = 7
        guard edit(weights, bundle: host, id: identifier, single: false)?.key == "module:WiFi",
              edit(weights, bundle: "com.apple.MenuBarAgent", id: identifier, single: false)?.key == "module:WiFi",
              edit(weights, bundle: "com.apple.MenuBarAgent", id: "com.apple.menuextra.clock") == nil,
              edit(weights, bundle: host, id: "com.apple.menuextra.wi") == nil,
              edit(weights, bundle: host, id: nil) == nil,
              edit(weights, bundle: "org.example.unrelated", id: identifier) == nil else { return false }
        weights["module:wifi"] = 9
        return edit(weights, bundle: host, id: identifier) == nil
    }
    check("fixed modules, live activities and BarFold's own slots are protected") {
        var weights = base
        for name in ["Clock", "ControlCenter", "BentoBox-0", "Live Activity", "live-activity-pill-1"] {
            weights["module:" + name] = 9
            guard edit(weights, bundle: "com.apple.controlcenter", id: "com.apple.menuextra." + name) == nil,
                  edit(weights, id: name) == nil else { return false }
        }
        weights["status:org.example.special::live-activity-pill-1"] = 6
        return edit(weights, bundle: "org.example.special", id: nil) == nil &&
            edit(weights, bundle: "cn.aichanning.BarFold", id: "BarFold.Divider") == nil &&
            edit(layout(adhoc), bundle: "BarFold", id: "BarFold.Always") == nil
    }
    check("menu order rejects malformed weights and gaps with no representable midpoint") {
        var weights = base
        for value in [Double.nan, .infinity, -.infinity, -1.0] {
            weights["bad"] = value
            guard edit(weights) == nil else { return false }
        }
        weights = base
        weights["next"] = Double(30).nextUp
        weights["previous"] = Double(20).nextDown
        weights["deepNext"] = Double(60).nextUp
        guard ItemSection.allCases.allSatisfy({ edit(weights, $0) == nil }) else { return false }
        weights = base
        weights[prefix + "Always"] = .greatestFiniteMagnitude
        guard edit(weights, .alwaysHidden) == nil else { return false }
        weights = base
        weights[source] = 0
        return edit(weights) == nil
    }
}
