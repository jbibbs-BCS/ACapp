import Foundation

/// One reason behind a site's health score, such as CLIENT_HEALTH_POOR with a count.
struct SiteHealthReason: Codable, Equatable, Hashable {
    enum Subject { case clients, devices, alerts, other }

    let level: HealthLevel
    let code: String
    let count: Int?

    init(level: HealthLevel, code: String, count: Int?) {
        self.level = level
        self.code = code
        self.count = count
    }

    private enum CodingKeys: String, CodingKey { case health, reason, data }
    private struct Payload: Codable { let count: Int? }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        code = try c.decode(String.self, forKey: .reason)
        count = (try? c.decode(Payload.self, forKey: .data))?.count
        switch (try? c.decode(String.self, forKey: .health))?.lowercased() {
        case "poor": level = .critical
        case "fair": level = .warning
        default:     level = .good
        }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(code, forKey: .reason)
        try c.encode(level == .critical ? "Poor" : level == .warning ? "Fair" : "Good", forKey: .health)
        try c.encode(Payload(count: count), forKey: .data)
    }

    var isProblem: Bool { level != .good && count != 0 }

    var subject: Subject {
        let code = code.uppercased()
        if code.contains("CLIENT") { return .clients }
        if code.contains("DEVICE") { return .devices }
        if code.contains("ALERT")  { return .alerts }
        return .other
    }

    var title: String {
        let quality = level == .critical ? "poor" : "fair"
        switch (subject, count) {
        case (.clients, let count?): return count == 1 ? "1 client with a \(quality) connection" : "\(count) clients with \(quality) connections"
        case (.clients, nil):        return "Clients with \(quality) connections"
        case (.devices, let count?): return count == 1 ? "1 device in \(quality) health" : "\(count) devices in \(quality) health"
        case (.devices, nil):        return "Devices in \(quality) health"
        case (.alerts, let count?):  return count == 1 ? "1 alert affecting health" : "\(count) alerts affecting health"
        case (.alerts, nil):         return "Alerts affecting health"
        case (.other, let count):
            // Central's full list of codes isn't published, so an unfamiliar one is shown in plain words.
            let words = code.replacingOccurrences(of: "_", with: " ").lowercased()
            return words.prefix(1).uppercased() + words.dropFirst() + (count.map { " (\($0))" } ?? "")
        }
    }
}
