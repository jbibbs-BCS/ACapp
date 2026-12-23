import Foundation

/// Describes a reply from Central well enough to fix how it is read, without repeating what is in
/// it: field names, sizes, numbers and a few harmless words, but no names, serials or addresses.
enum ReplyShape {
    private static let safeWords: Set<String> = ["keys", "units", "metric", "switchRole", "errorCode", "timestamp", "ts", "interval"]

    static func describe(_ value: Any?, field: String = "", depth: Int = 0) -> String {
        if value == nil || value is NSNull { return "null" }
        if let object = value as? [String: Any] {
            guard depth < 7 else { return "{\u{2026}}" }
            let fields = object.keys.sorted().map { "\($0): \(describe(object[$0], field: $0, depth: depth + 1))" }
            return "{" + fields.joined(separator: ", ") + "}"
        }
        if let list = value as? [Any] {
            if safeWords.contains(field) { return "[" + list.map { "\($0)" }.joined(separator: " | ") + "]" }
            guard let first = list.first else { return "[]" }
            return "[\(list.count) of \(describe(first, field: field, depth: depth + 1))]"
        }
        if value is String { return safeWords.contains(field) ? "\(value ?? "")" : "text" }
        return "\(value ?? "")"
    }

    /// "1/1 x48, 2/1 x48" from a list of port readings.
    static func ports(_ items: [[String: Any]]) -> String {
        var counts: [String: Int] = [:]
        for item in items {
            let name = SwitchInterface.plainPort((item["interfaceId"] ?? item["name"]) as? String ?? "?")
            let prefix = name.split(separator: "/").dropLast().joined(separator: "/")
            counts[prefix.isEmpty ? "plain numbers" : prefix, default: 0] += 1
        }
        return counts.sorted { $0.key < $1.key }.map { "\($0.key) x\($0.value)" }.joined(separator: ", ")
    }
}
