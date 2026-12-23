import Foundation

/// A test Central can run from an access point or switch.
enum DeviceTestKind: String, Identifiable {
    case ping, traceroute, speedTest = "speedtest", cable = "cableTest"

    /// Also the last part of the test's API path.
    var id: String { rawValue }

    var title: String {
        switch self {
        case .ping:       return "Ping"
        case .traceroute: return "Traceroute"
        case .speedTest:  return "Speed Test"
        case .cable:      return "Cable Test"
        }
    }

    /// Seconds between checks. HPE's own samples took 5 seconds for a ping, about 30 for a cable
    /// test and over two minutes for a traceroute through hops that don't answer.
    var checkDelays: [UInt64] {
        switch self {
        case .ping:       return [4, 3, 4, 5, 8, 10]
        case .cable:      return [6, 8, 8, 10, 12, 15]
        case .speedTest:  return [12, 5, 6, 8, 10, 15]
        case .traceroute: return [4, 5, 8, 10, 15, 20, 25, 30, 40]
        }
    }
}

/// Where a test runs.
struct DeviceTestTarget: Equatable {
    let platformPath: String
    let deviceId: String
    let name: String

    init(_ ap: AccessPoint) {
        platformPath = "aps"
        deviceId = ap.serial
        name = ap.name
    }

    init(_ target: PortBounceTarget) {
        platformPath = target.platform.rawValue
        deviceId = target.deviceId
        name = target.switchName
    }
}

struct DeviceTestResult: Equatable {
    enum Verdict { case good, bad, neutral }

    let headline: String
    let verdict: Verdict
    let facts: [Fact]
    let note: String?

    init(headline: String, verdict: Verdict, facts: [Fact], note: String? = nil) {
        self.headline = headline
        self.verdict = verdict
        self.facts = facts
        self.note = note
    }

    /// Reads the finished job Central returns. Numbers arrive as text, and "null" may be text too.
    init(kind: DeviceTestKind, output: [String: Any]) {
        switch kind {
        case .ping:       self = Self.ping(output)
        case .traceroute: self = Self.traceroute(output)
        case .speedTest:  self = Self.speedTest(output)
        case .cable:      self = Self.cable(output)
        }
    }

    private static func ping(_ output: [String: Any]) -> DeviceTestResult {
        let received = number(output["receivedPacketsCount"])
        let sent = number(output["transmittedPacketsCount"])
        var facts: [Fact] = []
        add("Address", text(output["resolvedIp"]) ?? text(output["destination"]), to: &facts)
        if let received, let sent { add("Replies", "\(Int(received)) of \(Int(sent))", to: &facts) }
        add("Average", milliseconds(output["averageRoundTripTimeMilliseconds"]), to: &facts)
        add("Fastest", milliseconds(output["minimumRoundTripTimeMilliseconds"]), to: &facts)
        add("Slowest", milliseconds(output["maximumRoundTripTimeMilliseconds"]), to: &facts)
        guard let received, let sent else {
            return .init(headline: "Finished, but without a reply count", verdict: .neutral, facts: facts)
        }
        if received == 0 { return .init(headline: "No reply", verdict: .bad, facts: facts) }
        if received < sent { return .init(headline: "Some replies were lost", verdict: .bad, facts: facts) }
        return .init(headline: "Replying", verdict: .good, facts: facts)
    }

    private static func traceroute(_ output: [String: Any]) -> DeviceTestResult {
        var facts: [Fact] = []
        var answered = 0
        var lastAddress: String?
        let hops = output["hops"] as? [[String: Any]] ?? []
        for (index, hop) in hops.enumerated() {
            let probes = hop["probes"] as? [[String: Any]] ?? []
            var address: String?
            var fastest: Double?
            for probe in probes {
                if address == nil { address = text(probe["ipAddress"]) ?? text(probe["reverseDnsResolution"]) }
                // "33.799 ms"
                if let time = text(probe["responseTimeMilliseconds"])?.split(separator: " ").first.flatMap({ Double(String($0)) }) {
                    fastest = min(fastest ?? time, time)
                }
            }
            let name = "Hop \(text(hop["hop"]) ?? String(index + 1))"
            guard let address else {
                add(name, "No answer", to: &facts)
                continue
            }
            add(name, [address, fastest.map { format($0) }].compactMap { $0 }.joined(separator: ", "), to: &facts)
            answered = facts.count
            lastAddress = address
        }
        let hasSilentTail = facts.count > answered
        facts = Array(facts.prefix(answered))
        if let goal = text(output["resolvedIp"]) ?? text(output["destination"]), goal == lastAddress {
            return .init(headline: "Reached \(goal)", verdict: .good, facts: facts)
        }
        let note = "Later hops didn\u{2019}t answer. Many routers and firewalls ignore traceroute, so this may not be a fault."
        return .init(headline: facts.isEmpty ? "Nothing answered" : "Last answer came from hop \(answered)",
                     verdict: .neutral, facts: facts, note: hasSilentTail ? note : nil)
    }

    private static func speedTest(_ output: [String: Any]) -> DeviceTestResult {
        func speed(_ key: String) -> String? {
            number(output[key]).map { "\($0.formatted(.number.precision(.fractionLength(0...1)))) Mbps" }
        }
        var facts: [Fact] = []
        add("To server", speed("upstreamBandwidthInMbps"), to: &facts)
        add("From server", speed("downstreamBandwidthInMbps"), to: &facts)
        add("Resent", text(output["upstreamRetries"]), to: &facts)
        add("Server", text(output["iperfServerAddress"]), to: &facts)
        return .init(headline: "Speed test finished", verdict: .neutral, facts: facts)
    }

    private static func cable(_ output: [String: Any]) -> DeviceTestResult {
        let row = (output["results"] as? [[String: Any]])?.first
        let pairs = row?["cablePairDiagnostics"] as? [[String: Any]] ?? []
        guard !pairs.isEmpty else {
            return .init(headline: "No cable result", verdict: .neutral, facts: [],
                         note: "The switch finished without measuring this port. It only works on copper ports.")
        }
        var facts: [Fact] = []
        var statuses: [String] = []
        for (index, pair) in pairs.enumerated() {
            let status = text(pair["status"]) ?? "Unknown"
            statuses.append(status.lowercased())
            var value = status
            if let length = number(pair["length"]), length > 0 { value += ", length \(Int(length))" }
            add("Pair \(text(pair["pairName"]) ?? String(index + 1))", value, to: &facts)
        }
        if statuses.allSatisfy({ ["good", "ok", "normal"].contains($0) }) {
            return .init(headline: "All pairs are good", verdict: .good, facts: facts)
        }
        if statuses.allSatisfy({ $0 == "open" }) {
            return .init(headline: "Nothing connected, or a cut cable", verdict: .neutral, facts: facts)
        }
        return .init(headline: "Check this cable", verdict: .bad, facts: facts)
    }

    private static func text(_ value: Any?) -> String? {
        let text: String
        if let string = value as? String {
            text = string.trimmingCharacters(in: .whitespacesAndNewlines)
        } else if let number = value as? NSNumber {
            text = number.stringValue
        } else {
            return nil
        }
        return text.isEmpty || text == "null" || text == "*" ? nil : text
    }

    private static func number(_ value: Any?) -> Double? { text(value).flatMap { Double($0) } }

    private static func milliseconds(_ value: Any?) -> String? { number(value).map { format($0) } }

    private static func format(_ milliseconds: Double) -> String {
        "\(milliseconds.formatted(.number.precision(.fractionLength(0...1)))) ms"
    }

    private static func add(_ label: String, _ value: String?, to facts: inout [Fact]) {
        if let value { facts.append(Fact(label: label, value: value)) }
    }
}

/// A host name or address that is safe to hand to a device as a test destination.
enum TestDestination {
    static func clean(_ text: String) -> String? {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.range(of: #"^[A-Za-z0-9][A-Za-z0-9.:-]{0,252}$"#, options: .regularExpression) != nil else { return nil }
        return text
    }
}
