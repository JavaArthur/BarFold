import Foundation

/// In the trailing menu bar larger weights sort farther to the left.
public enum MenuOrder {
    private static let owners = ["cn.aichanning.BarFold", "BarFold"]

    /// Resolve one unambiguous source and return only its new weight.
    public static func edit(weights: [String: Double], bundle: String, identifier: String?,
                            single: Bool, destination: ItemSection, permanent: Bool)
        -> (key: String, weight: Double)? {
        // An ad-hoc installation may be registered by process name. Never
        // splice markers from different owners or choose between two sets.
        let required = permanent ? ["DividerPad", "Divider", "AlwaysPad", "Always"] : ["DividerPad", "Divider"]
        let markers = owners.map { "status:\($0)::BarFold." }.filter { prefix in
            required.allSatisfy { weights[prefix + $0] != nil }
        }
        guard markers.count == 1, let marker = markers.first,
              weights.values.allSatisfy({ $0.isFinite && $0 >= 0 }),
              let key = sourceKey(in: weights, bundle: bundle, identifier: identifier, single: single),
              let original = weights[key], original > 0,
              let pad = weights[marker + "DividerPad"], let divider = weights[marker + "Divider"],
              0 < pad, pad < divider else { return nil }
        let deepPad = weights[marker + "AlwaysPad"]
        let deep = weights[marker + "Always"]
        if permanent {
            guard let deepPad, let deep, divider < deepPad, deepPad < deep else { return nil }
        }

        // Ignore the old position of the one item being moved. Respect every
        // other occupied slot, including items between a marker and its pad.
        let occupied = weights.filter { $0.key != key }.values
        func left(of label: Double, pad: Double) -> Double? {
            if let next = occupied.filter({ $0 > label }).min() {
                return midpoint(label, next)
            }
            // At the left edge extend the scale by one marker/pad interval.
            let weight = label + (label - pad)
            return weight.isFinite && weight > label ? weight : nil
        }
        let weight: Double?
        switch destination {
        case .visible:
            weight = midpoint(occupied.filter { $0 < pad }.max() ?? 0, pad)
        case .hidden:
            // When enabled, AlwaysPad is itself an occupied upper bound.
            weight = left(of: divider, pad: pad)
        case .alwaysHidden:
            guard permanent, let deep, let deepPad else { return nil }
            weight = left(of: deep, pad: deepPad)
        }
        guard let weight, !occupied.contains(weight) else { return nil }
        return (key, weight)
    }

    private static func midpoint(_ lower: Double, _ upper: Double) -> Double? {
        let result = lower + (upper - lower) / 2
        return lower < result && result < upper ? result : nil
    }

    private static func sourceKey(in weights: [String: Double], bundle: String,
                                  identifier: String?, single: Bool) -> String? {
        guard !bundle.isEmpty, !bundle.contains(":"),
              bundle.rangeOfCharacter(from: .whitespacesAndNewlines) == nil,
              !owners.contains(where: { $0.lowercased() == bundle.lowercased() }) else { return nil }
        let prefix = "status:\(bundle)::"
        let id = identifier ?? ""
        if ["com.apple.controlcenter", "com.apple.systemuiserver", "com.apple.menubaragent"].contains(bundle.lowercased()) {
            let extra = "com.apple.menuextra."
            guard id.hasPrefix(extra), weights[prefix + id] == nil else { return nil }
            let module = String(id.dropFirst(extra.count))
            guard movable(module) else { return nil }
            // AX sometimes reports wifi while the layout calls it WiFi.
            let name = "module:" + module.lowercased()
            let matches = weights.keys.filter { $0.lowercased() == name }
            return matches.count == 1 ? matches.first : nil
        }
        guard id.isEmpty || movable(id) else { return nil }
        if !id.isEmpty, weights[prefix + id] != nil { return prefix + id }
        // A third-party app may expose a different AX identifier and autosave
        // name. Only a single live item AND a single matching key are enough.
        guard single, !bundle.lowercased().hasPrefix("com.apple.") else { return nil }
        let matches = weights.keys.filter { $0.hasPrefix(prefix) }
        guard matches.count == 1, let key = matches.first,
              movable(String(key.dropFirst(prefix.count))) else { return nil }
        return key
    }

    private static func movable(_ name: String) -> Bool {
        let prefix = "com.apple.menuextra."
        let lower = name.lowercased()
        let token = lower.hasPrefix(prefix) ? String(lower.dropFirst(prefix.count)) : lower
        let normalized = token.filter { $0.isLetter || $0.isNumber }
        return !normalized.isEmpty && !normalized.hasPrefix("liveactivity") &&
            !normalized.hasPrefix("bentobox") && normalized != "clock" && normalized != "controlcenter"
    }
}
