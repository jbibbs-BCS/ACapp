import Foundation

/// A labelled value on a detail page.
struct Fact: Identifiable, Equatable {
    let label: String
    let value: String
    /// Addresses and names people paste elsewhere.
    var isCopyable = false

    var id: String { label }
}

struct FactGroup: Identifiable, Equatable {
    let title: String
    let facts: [Fact]

    var id: String { title }
}

/// Turns what Central knows about a client into groups, leaving out whatever is missing.
enum ClientFacts {
    static func groups(client: CentralClient, details: ClientDetails) -> [FactGroup] {
        var groups = [network(client, details)]
        if client.connectionType == .wireless { groups.append(wifi(client, details)) }
        groups.append(signIn(client, details))
        groups.append(device(client, details))
        return groups.filter { !$0.facts.isEmpty }
    }

    private static func network(_ client: CentralClient, _ details: ClientDetails) -> FactGroup {
        group("Network", [
            fact("IPv4", client.ipAddress, copy: true),
            fact("IPv6", details[.ipv6], copy: true),
            fact("Link-local", details[.ipv6LinkLocal], copy: true),
            fact("MAC", client.macAddress, copy: true),
            fact("VLAN", vlan(client, details)),
            fact("Role", client.role),
            fact("Tunnel", details[.tunnelType]),
            fact("Gateway", details[.gatewayName]),
            fact("Gateway role", details[.gatewayRole]),
        ])
    }

    private static func wifi(_ client: CentralClient, _ details: ClientDetails) -> FactGroup {
        let channel = client.wirelessChannel.map(String.init) ?? details[.wirelessChannel]
        return group("Wi-Fi", [
            fact("Network", client.ssid),
            fact("Band", client.wirelessBand.map(band)),
            fact("Channel", channel),
            fact("Standard", details[.phyType]),
            fact("Supports", details[.clientCapabilities]),
            fact("Multi-link", details[.mloOperMode]),
            fact("Send rate", client.txDataRate.map(rate)),
            fact("Receive rate", client.rxDataRate.map(rate)),
            fact("BSSID", details[.bssid], copy: true),
            fact("Radio", details[.radioMacAddress], copy: true),
        ])
    }

    private static func signIn(_ client: CentralClient, _ details: ClientDetails) -> FactGroup {
        let since = client.connectedAt?.formatted(date: .abbreviated, time: .shortened)
        return group("Sign-in", [
            fact("User", details[.userName], copy: true),
            fact("Method", details[.authenticationType]),
            fact("Security", details[.wirelessSecurity]),
            fact("Keys", details[.keyManagement]),
            fact("Since", since),
        ])
    }

    private static func device(_ client: CentralClient, _ details: ClientDetails) -> FactGroup {
        let vendor = client.clientVendor == client.clientManufacturer ? nil : client.clientVendor
        let services = details[.airgroupServices]?
            .split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.joined(separator: ", ")
        return group("Device", [
            fact("Hostname", details[.hostName], copy: true),
            fact("Maker", client.clientManufacturer),
            fact("Vendor", vendor),
            fact("Function", client.clientFunction),
            fact("Category", client.clientCategory),
            fact("System", client.clientOperatingSystem),
            fact("AirGroup", services),
            fact("Tags", client.clientTags),
        ])
    }

    /// "5GHZ" as Central sends it, "5 GHz" as people write it.
    nonisolated static func band(_ text: String) -> String {
        let number = text.prefix { $0.isNumber || $0 == "." }
        return number.isEmpty ? text : "\(number) GHz"
    }

    private static func vlan(_ client: CentralClient, _ details: ClientDetails) -> String? {
        let id = client.vlan.map(String.init) ?? details[.vlanId]
        guard let name = details[.vlanName], name != id else { return id }
        return [id, name].compactMap { $0 }.joined(separator: ", ")
    }

    private nonisolated static func rate(_ megabits: Double) -> String { "\(megabits.formatted(.number.precision(.fractionLength(0)))) Mbps" }

    private static func fact(_ label: String, _ value: String?, copy: Bool = false) -> Fact? {
        value.flatMap(ClientDetails.meaningful).map { Fact(label: label, value: $0, isCopyable: copy) }
    }

    private static func group(_ title: String, _ facts: [Fact?]) -> FactGroup {
        FactGroup(title: title, facts: facts.compactMap { $0 })
    }
}

/// How good a wireless signal is, from its signal-to-noise ratio in dB.
enum SignalQuality: String {
    case excellent = "Excellent signal", good = "Good signal", fair = "Fair signal", poor = "Poor signal"

    init(snr: Int) {
        switch snr {
        case 40...:   self = .excellent
        case 25..<40: self = .good
        case 15..<25: self = .fair
        default:      self = .poor
        }
    }

    var level: HealthLevel {
        switch self {
        case .excellent, .good: return .good
        case .fair:             return .warning
        case .poor:             return .critical
        }
    }
}
