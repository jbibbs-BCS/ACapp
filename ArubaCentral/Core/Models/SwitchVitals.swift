import Foundation

/// How a switch is running: load, power, temperature, and why Central thinks it is unwell.
/// For a stack, load and temperature are the worst member's and power is the total.
struct SwitchVitals: Decodable, Equatable {
    var health: String?
    var reasons: [String] = []
    var switchType: String?
    var configStatus: String?
    var lastConfigChange: Date?
    var lastRestartReason: String?
    var partNumber: String?
    var cpu: Double?
    var memory: Double?
    var temperature: Double?
    var poeUsed: Double?
    var poeAvailable: Double?
    var uplinks: Set<String> = []

    var poePercent: Double? {
        guard let poeUsed, let poeAvailable, poeAvailable > 0 else { return nil }
        return min(100, poeUsed / poeAvailable * 100)
    }

    init() {}

    private enum CodingKeys: String, CodingKey {
        case health, healthReasons, switchType, configStatus, lastConfigChange, lastRestartReason, jNumber, switchTrends
    }

    private struct Reasons: Decodable {
        var all: [String] = []
        private enum CodingKeys: String, CodingKey { case poorReasons, fairReasons }
        init(from decoder: Decoder) throws {
            // An empty list can arrive as {} instead of [].
            let c = try decoder.container(keyedBy: CodingKeys.self)
            all = ((try? c.decode([String].self, forKey: .poorReasons)) ?? [])
                + ((try? c.decode([String].self, forKey: .fairReasons)) ?? [])
        }
    }

    /// Central sends some numbers as text.
    private struct Number: Decodable {
        let value: Double
        init(from decoder: Decoder) throws {
            let c = try decoder.singleValueContainer()
            if let number = try? c.decode(Double.self) {
                value = number
            } else if let number = Double(try c.decode(String.self)) {
                value = number
            } else {
                throw DecodingError.dataCorruptedError(in: c, debugDescription: "Not a number")
            }
        }
    }

    private struct Trend: Decodable {
        let cpuUtilization, memoryUtilization, systemTemperature, poeAvailable, poeConsumption: Number?
        let upLinkPorts: String?

        private enum CodingKeys: String, CodingKey {
            case cpuUtilization, memoryUtilization, systemTemperature, poeAvailable, poeConsumption, upLinkPorts
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            cpuUtilization    = try? c.decode(Number.self, forKey: .cpuUtilization)
            memoryUtilization = try? c.decode(Number.self, forKey: .memoryUtilization)
            systemTemperature = try? c.decode(Number.self, forKey: .systemTemperature)
            poeAvailable      = try? c.decode(Number.self, forKey: .poeAvailable)
            poeConsumption    = try? c.decode(Number.self, forKey: .poeConsumption)
            upLinkPorts       = try? c.decode(String.self, forKey: .upLinkPorts)
        }
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func text(_ key: CodingKeys) -> String? {
            (try? c.decode(String.self, forKey: key)).flatMap(ClientDetails.meaningful)
        }
        health = text(.health)
        reasons = (try? c.decode(Reasons.self, forKey: .healthReasons))?.all ?? []
        switchType = text(.switchType)
        configStatus = text(.configStatus)
        lastRestartReason = text(.lastRestartReason)
        partNumber = text(.jNumber)
        if let raw = (try? c.decode(Number.self, forKey: .lastConfigChange))?.value, raw > 0 {
            // Sent in milliseconds, though documented in seconds.
            lastConfigChange = Date(timeIntervalSince1970: raw > 100_000_000_000 ? raw / 1_000 : raw)
        }

        let trends = (try? c.decode([Trend].self, forKey: .switchTrends))
            ?? (try? c.decode(Trend.self, forKey: .switchTrends)).map { [$0] } ?? []
        cpu         = trends.compactMap(\.cpuUtilization?.value).max()
        memory      = trends.compactMap(\.memoryUtilization?.value).max()
        temperature = trends.compactMap(\.systemTemperature?.value).max()
        let used      = trends.compactMap(\.poeConsumption?.value)
        let available = trends.compactMap(\.poeAvailable?.value)
        poeUsed      = used.isEmpty ? nil : used.reduce(0, +)
        poeAvailable = available.isEmpty ? nil : available.reduce(0, +)
        uplinks = Set(trends.compactMap(\.upLinkPorts).flatMap(Self.ports))
    }

    /// Reads "1/8" and "['1/8','2/1']" alike.
    nonisolated static func ports(in text: String) -> [String] {
        text.components(separatedBy: CharacterSet(charactersIn: "[]'\", ")).filter { !$0.isEmpty }
    }

    /// "DEVICE_OFFLINE" as "Device offline".
    static func plain(_ reason: String) -> String {
        let words = reason.contains("_") || reason == reason.uppercased()
            ? reason.replacingOccurrences(of: "_", with: " ").lowercased() : reason
        return words.prefix(1).uppercased() + words.dropFirst()
    }
}
