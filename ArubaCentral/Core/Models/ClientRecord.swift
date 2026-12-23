import Foundation

/// A client with the extra fields only its own page asks for. The full client list leaves them out,
/// since keeping them for thousands of clients would waste memory.
struct ClientRecord: Decodable {
    let client: CentralClient
    let details: ClientDetails

    init(client: CentralClient, details: ClientDetails) {
        self.client = client
        self.details = details
    }

    init(from decoder: Decoder) throws {
        client = try CentralClient(from: decoder)
        details = try ClientDetails(from: decoder)
    }
}

/// Text fields by Central's own names. Blank and placeholder values are dropped, so anything present
/// is worth showing.
struct ClientDetails: Decodable, Equatable {
    enum Field: String, CaseIterable {
        case status, hostName, userName, ipv6, ipv6LinkLocal, vlanName, vlanId, gatewayName, gatewayRole
        case apName, switchName, airgroupServices, tunnelType, keyManagement, authenticationType
        case clientCapabilities, wirelessSecurity, bssid, radioMacAddress, phyType, mloOperMode, wirelessChannel
    }

    private struct Key: CodingKey {
        let stringValue: String
        var intValue: Int? { nil }
        init(stringValue: String) { self.stringValue = stringValue }
        init?(intValue: Int) { nil }
    }

    private let values: [Field: String]

    init(_ values: [Field: String] = [:]) {
        self.values = values.compactMapValues(Self.meaningful)
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Key.self)
        var found: [Field: String] = [:]
        for field in Field.allCases {
            let key = Key(stringValue: field.rawValue)
            // Some numbers arrive as text and some as numbers.
            if let text = try? c.decode(String.self, forKey: key) {
                found[field] = text
            } else if let number = try? c.decode(Int.self, forKey: key) {
                found[field] = String(number)
            }
        }
        self.init(found)
    }

    subscript(_ field: Field) -> String? { values[field] }

    nonisolated static func meaningful(_ text: String) -> String? {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return ["", "-", "--", "null", "none", "n/a", "unknown"].contains(text.lowercased()) ? nil : text
    }
}
