import XCTest
@testable import ArubaCentral

final class ClientSearchMatcherTests: XCTestCase {

    private var clients: [CentralClient] {
        [
            Self.makeClient(macAddress: "aa:bb:cc:dd:ee:ff", name: "josh", ipAddress: "10.0.1.10", site: "HQ"),
            Self.makeClient(macAddress: "11:22:33:44:55:66", name: "Josh-iPhone", ipAddress: "10.0.1.11", site: "HQ"),
            Self.makeClient(macAddress: "22:33:44:55:66:77", name: "Lobby Printer", ipAddress: "10.0.1.25", site: "Branch"),
            Self.makeClient(macAddress: "33:44:55:66:77:88", name: "aabbccddeeff", ipAddress: "10.0.1.12", site: "Branch"),
            Self.makeClient(macAddress: "44:55:66:77:88:99", name: "10.0.1.25", ipAddress: "10.0.1.13", site: "HQ"),
        ]
    }

    func testNormalizeMACRemovesSupportedSeparators() {
        XCTAssertEqual(ClientSearchMatcher.normalizedMAC("AA-BB.CC:DD EE FF"), "aabbccddeeff")
    }

    func testCompleteMACRequiresExactlyTwelveHexCharacters() {
        XCTAssertTrue(ClientSearchMatcher.isCompleteMAC("aa-bb-cc-dd-ee-ff"))
        XCTAssertFalse(ClientSearchMatcher.isCompleteMAC("aa:bb:cc"))
        XCTAssertFalse(ClientSearchMatcher.isCompleteMAC("AP-CAFE-FACADE-1"))
    }

    func testMACSearchTermIgnoresNamesIPsAndShortNumbers() {
        XCTAssertEqual(ClientSearchMatcher.macSearchTerm(" AA-BB.cc "), "aabbcc")
        XCTAssertEqual(ClientSearchMatcher.macSearchTerm("112233445566"), "112233445566")
        ["AP-Lobby", "10.0.1.25", "1234", "", ":"].forEach {
            XCTAssertNil(ClientSearchMatcher.macSearchTerm($0), "Expected no MAC term for \($0)")
        }
    }

    func testExactMACRanksBeforeExactIPAndName() {
        let results = ClientSearchMatcher.rankedMatches(for: "aabbccddeeff", in: clients)

        XCTAssertEqual(results.first?.macAddress, "aa:bb:cc:dd:ee:ff")
    }

    func testNameAndIPv4MatchingAreCaseAndDiacriticInsensitive() {
        XCTAssertEqual(ClientSearchMatcher.rankedMatches(for: "JÓSH", in: clients).count, 2)
        XCTAssertEqual(ClientSearchMatcher.rankedMatches(for: "10.0.1.25", in: clients).first?.name, "Lobby Printer")
    }

    func testPartialIPv4TermsUseTextAndIPMatching() {
        ["10", "10.0", "10.0.1."].forEach { query in
            let results = ClientSearchMatcher.rankedMatches(for: query, in: clients)

            XCTAssertEqual(results.count, 5, "Expected IP matches for \(query)")
            XCTAssertTrue(
                results.allSatisfy { $0.ipAddress?.hasPrefix(query) ?? false },
                "Expected only matching IP addresses for \(query)"
            )
        }
    }

    func testCompleteAllDecimalMACUsesMACMatching() {
        let results = ClientSearchMatcher.rankedMatches(for: "112233445566", in: clients)

        XCTAssertEqual(results.map(\.macAddress), ["11:22:33:44:55:66"])
    }

    func testResultsDeduplicateAndCapAtFifty() {
        let results = ClientSearchMatcher.rankedMatches(for: "client", in: duplicateHeavyClients)

        XCTAssertEqual(results.count, 50)
        XCTAssertEqual(Set(results.map { ClientSearchMatcher.normalizedMAC($0.macAddress) }).count, 50)
    }

    private var duplicateHeavyClients: [CentralClient] {
        let uniqueClients = (0..<60).map { index in
            Self.makeClient(
                macAddress: String(format: "aa:bb:cc:dd:ee:%02x", index),
                name: String(format: "Client %02d", index),
                ipAddress: "10.0.2.\(index)",
                site: index.isMultiple(of: 2) ? "HQ" : "Branch"
            )
        }

        return uniqueClients + uniqueClients
    }

    private static func makeClient(
        macAddress: String,
        name: String,
        ipAddress: String,
        site: String
    ) -> CentralClient {
        CentralClient(
            macAddress: macAddress,
            name: name,
            ipAddress: ipAddress,
            connectionType: .wireless,
            associatedDeviceSerial: nil,
            site: site,
            ssid: nil,
            vlan: nil,
            port: nil,
            signalStrength: nil,
            txDataRate: nil,
            rxDataRate: nil,
            connectedAt: nil
        )
    }
}
