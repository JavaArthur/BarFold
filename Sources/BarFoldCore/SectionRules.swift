import Foundation

public enum SectionRules {
    /// Use the complete, de-duplicated catalog before filtering by section or search.
    /// A nil key leaves an ambiguous item scoped to its current session.
    public static func keys(for items: [(bundle: String?, identifier: String?)]) -> [String?] {
        var counts = [String: Int]()
        let candidates = items.map { item -> String? in
            guard let bundle = item.bundle?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
                  !bundle.isEmpty, !bundle.contains(":") else { return nil }

            // An identified sibling also disqualifies the single-icon fallback.
            let appKey = "app:\(bundle)"
            counts[appKey, default: 0] += 1
            if let identifier = item.identifier?.trimmingCharacters(in: .whitespacesAndNewlines),
               !identifier.isEmpty {
                let key = "ax:\(bundle):\(identifier)"
                counts[key, default: 0] += 1
                return key
            }
            // System hosts can expose just one of their many extras in a scan.
            guard !["com.apple.controlcenter", "com.apple.systemuiserver",
                     "com.apple.menubaragent"].contains(bundle) else { return nil }
            return appKey
        }
        return candidates.map { key in
            guard let key, counts[key] == 1 else { return nil }
            return key
        }
    }
}
