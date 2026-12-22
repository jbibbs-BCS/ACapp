import Foundation

struct StackMember: Codable, Identifiable, Equatable {
    let serial: String
    let model: String?
    let status: DeviceStatus
    let role: String?

    var id: String { serial }

    // NCA stack-member response schema is not fully documented; try every plausible key name.
    private struct AnyKey: CodingKey {
        var stringValue: String
        var intValue: Int? { nil }
        init(stringValue: String) { self.stringValue = stringValue }
        init?(intValue: Int) { nil }
    }

    nonisolated init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: AnyKey.self)

        func str(_ candidates: String...) -> String? {
            candidates.lazy.compactMap {
                try? c.decode(String.self, forKey: AnyKey(stringValue: $0))
            }.first
        }

        func formatHexIdentifier(_ raw: String) -> String {
            let hex = raw.lowercased().filter(\.isHexDigit)
            guard hex.count == 12 || hex.count == 16 else { return raw }
            var result = ""
            for (i, ch) in hex.enumerated() {
                if i > 0 && i % 2 == 0 { result += ":" }
                result.append(ch)
            }
            return result
        }

        let rawSerial = str("serial", "serialNumber", "memberSerial", "name", "deviceName",
                            "mac", "macAddress", "memberMac", "id")
        serial = rawSerial.map { formatHexIdentifier($0) } ?? "Unknown"
        model  = str("model", "memberModel", "productName")
        role   = str("role", "memberRole", "memberType", "type", "memberGroupType")

        // DeviceStatus handles "Up"/"Online"/"Down"/"Offline" itself.
        status = ["status", "operStatus", "memberStatus", "state"].lazy.compactMap {
            try? c.decode(DeviceStatus.self, forKey: AnyKey(stringValue: $0))
        }.first ?? .unknown
    }

    init(serial: String, model: String?, status: DeviceStatus, role: String?) {
        self.serial = serial
        self.model  = model
        self.status = status
        self.role   = role
    }
}
