@preconcurrency import Foundation

private nonisolated(unsafe) let _alertISOFormatter: ISO8601DateFormatter = {
    let f = ISO8601DateFormatter()
    f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    return f
}()

struct CentralAlert: Codable, Identifiable, Equatable, Hashable {
    let id: String
    let key: String?             // what alert actions take; differs from `id`
    let name: String
    let severity: AlertSeverity
    let description: String?      // API key "summary"
    let category: String?
    let deviceType: String?
    let priority: String?
    let status: String?          // "Active" / "Cleared" / "Deferred"
    let clearedReason: String?
    let deviceSerial: String?    // not present in list API; retained for compatibility
    let siteName: String?        // not present in list API; retained for compatibility
    let createdAt: Date
    let updatedAt: Date?
    var isCleared: Bool          // derived from `status == "Cleared"`
    var isDeferred: Bool { status?.caseInsensitiveCompare("Deferred") == .orderedSame }

    // Explicit init for tests and previews
    init(id: String, key: String? = nil, name: String, severity: AlertSeverity,
         description: String? = nil, deviceSerial: String? = nil,
         siteName: String? = nil, createdAt: Date = Date(), isCleared: Bool = false,
         category: String? = nil, deviceType: String? = nil, priority: String? = nil,
         status: String? = nil, clearedReason: String? = nil, updatedAt: Date? = nil) {
        self.id = id; self.key = key; self.name = name; self.severity = severity
        self.description = description; self.deviceSerial = deviceSerial
        self.siteName = siteName; self.createdAt = createdAt; self.isCleared = isCleared
        self.category = category; self.deviceType = deviceType; self.priority = priority
        self.status = status; self.clearedReason = clearedReason; self.updatedAt = updatedAt
    }

    private enum CodingKeys: String, CodingKey {
        case id, key, name, severity, category, deviceType, priority, status
        case description  = "summary"
        case clearedReason
        case deviceSerial = "device_serial"
        case siteName     = "site_name"
        case createdAt
        case updatedAt
    }

    nonisolated init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id            = try c.decode(String.self, forKey: .id)
        key           = try? c.decode(String.self, forKey: .key)
        name          = try c.decode(String.self, forKey: .name)
        severity      = (try? c.decode(String.self, forKey: .severity)).flatMap(AlertSeverity.init(central:)) ?? .info
        description   = try? c.decode(String.self, forKey: .description)
        category      = try? c.decode(String.self, forKey: .category)
        deviceType    = try? c.decode(String.self, forKey: .deviceType)
        priority      = try? c.decode(String.self, forKey: .priority)
        let stateStr  = try? c.decode(String.self, forKey: .status)
        status        = stateStr
        clearedReason = try? c.decode(String.self, forKey: .clearedReason)
        deviceSerial  = try? c.decode(String.self, forKey: .deviceSerial)
        siteName      = try? c.decode(String.self, forKey: .siteName)

        // createdAt is ISO 8601 e.g. "2025-12-10T07:04:33.352Z"; tolerate epoch seconds too.
        if let iso = try? c.decode(String.self, forKey: .createdAt),
           let date = _alertISOFormatter.date(from: iso) {
            createdAt = date
        } else {
            createdAt = (try? c.decode(Date.self, forKey: .createdAt)) ?? Date()
        }
        // updatedAt may be an empty string when the alert has never been updated.
        if let iso = try? c.decode(String.self, forKey: .updatedAt), !iso.isEmpty {
            updatedAt = _alertISOFormatter.date(from: iso)
        } else {
            updatedAt = nil
        }

        isCleared = (stateStr?.caseInsensitiveCompare("Cleared") == .orderedSame)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encodeIfPresent(key, forKey: .key)
        try c.encode(name, forKey: .name)
        try c.encode(severity, forKey: .severity)
        try c.encodeIfPresent(description, forKey: .description)
        try c.encodeIfPresent(category, forKey: .category)
        try c.encodeIfPresent(deviceType, forKey: .deviceType)
        try c.encodeIfPresent(priority, forKey: .priority)
        try c.encodeIfPresent(status, forKey: .status)
        try c.encodeIfPresent(clearedReason, forKey: .clearedReason)
        try c.encodeIfPresent(deviceSerial, forKey: .deviceSerial)
        try c.encodeIfPresent(siteName, forKey: .siteName)
        try c.encode(_alertISOFormatter.string(from: createdAt), forKey: .createdAt)
        if let updatedAt { try c.encode(_alertISOFormatter.string(from: updatedAt), forKey: .updatedAt) }
    }
}

extension CentralAlert {
    /// This alert after an action, without downloading the list again.
    func with(status: String, clearedReason: String? = nil) -> CentralAlert {
        CentralAlert(id: id, key: key, name: name, severity: severity, description: description,
                     deviceSerial: deviceSerial, siteName: siteName, createdAt: createdAt,
                     isCleared: status == "Cleared", category: category, deviceType: deviceType,
                     priority: priority, status: status, clearedReason: clearedReason, updatedAt: updatedAt)
    }
}

/// How long to set an alert aside.
enum AlertDeferral: String, CaseIterable, Identifiable {
    case hour = "For 1 Hour", tomorrow = "Until Tomorrow at 7 AM", week = "For 1 Week"

    var id: String { rawValue }

    func end(from now: Date = Date(), calendar: Calendar = .current) -> Date {
        switch self {
        case .hour: return now.addingTimeInterval(3_600)
        case .week: return now.addingTimeInterval(7 * 86_400)
        case .tomorrow:
            let nextDay = calendar.date(byAdding: .day, value: 1, to: now) ?? now.addingTimeInterval(86_400)
            return calendar.date(bySettingHour: 7, minute: 0, second: 0, of: nextDay) ?? nextDay
        }
    }
}

/// Reasons Central accepts when clearing an alert; raw values are the API's own strings.
/// "Other" is left out because it calls for notes, which the app doesn't collect.
enum AlertClearReason: String, CaseIterable, Identifiable, Encodable {
    case resolved         = "Problem was resolved"
    case falsePositive    = "False Positive"
    case notImportant     = "Alert is not important"
    case insufficientInfo = "Insufficient information for troubleshooting"

    var id: String { rawValue }
}
