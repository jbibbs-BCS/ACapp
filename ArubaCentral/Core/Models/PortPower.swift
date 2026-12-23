import Foundation

/// A number Central may send as text.
struct LooseNumber: Decodable {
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

/// What one port is supplying over PoE.
struct PortPower: Decodable, Equatable {
    let port: String
    let watts: Double
    /// How often the switch refused to power the device.
    let deniedCount: Int
    private let timestamp: Double

    init(port: String, watts: Double, deniedCount: Int = 0, timestamp: Double = 0) {
        self.port = port
        self.watts = watts
        self.deniedCount = deniedCount
        self.timestamp = timestamp
    }

    private enum CodingKeys: String, CodingKey { case name, interfaceId, powerDrawnInWatts, powerDeniedCount, timestamp }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        // Documented as "name"; sent as "interfaceId".
        let name = (try? c.decode(String.self, forKey: .interfaceId)) ?? (try? c.decode(String.self, forKey: .name))
        port = SwitchInterface.plainPort(name ?? "")
        watts = (try? c.decode(LooseNumber.self, forKey: .powerDrawnInWatts))?.value ?? 0
        deniedCount = Int((try? c.decode(LooseNumber.self, forKey: .powerDeniedCount))?.value ?? 0)
        timestamp = (try? c.decode(LooseNumber.self, forKey: .timestamp))?.value ?? 0
    }

    var text: String { "\(watts.formatted(.number.precision(.fractionLength(0...1)))) W" }

    /// The newest reading for each port, by lowercased port name.
    static func byPort(_ readings: [PortPower]) -> [String: PortPower] {
        Dictionary(readings.filter { !$0.port.isEmpty }.map { ($0.port.lowercased(), $0) }) { first, second in
            first.timestamp > second.timestamp ? first : second
        }
    }
}
