import XCTest
@testable import ArubaCentral

@MainActor
final class ClientFactsTests: XCTestCase {
    func testReadsCentralsDetailResponse() throws {
        let json = """
        {
            "macAddress": "aa:bb:cc:dd:ee:ff", "clientName": "jrivera-mbp", "ipv4": "10.20.10.77", "ipv6": "",
            "clientConnectionType": "Wireless", "status": "Connected", "wlanName": "Staff", "vlanId": "10",
            "vlanName": "Staff VLAN", "role": "staff", "userName": "jrivera", "hostName": null, "tunnelType": "None",
            "wirelessBand": "5GHZ", "wirelessChannel": "149", "wirelessSecurity": "WPA3-Enterprise",
            "bssid": "b8:3a:5a:47:29:41", "snr": 34, "clientManufacturer": "Apple", "clientVendor": "Apple",
            "airgroupServices": "AirPlay,AirPrint", "type": "x", "id": "y"
        }
        """.data(using: .utf8)!
        let record = try JSONDecoder().decode(ClientRecord.self, from: json)
        let groups = ClientFacts.groups(client: record.client, details: record.details)

        XCTAssertEqual(groups.map(\.title), ["Network", "Wi-Fi", "Sign-in", "Device"])
        XCTAssertEqual(value("VLAN", in: groups), "10, Staff VLAN")
        XCTAssertEqual(value("Band", in: groups), "5 GHz")
        XCTAssertEqual(value("Channel", in: groups), "149")
        XCTAssertEqual(value("User", in: groups), "jrivera")
        XCTAssertEqual(value("AirGroup", in: groups), "AirPlay, AirPrint")
        for missing in ["IPv6", "Tunnel", "Hostname", "Vendor"] {
            XCTAssertNil(value(missing, in: groups), "\(missing) is blank or repeats another field")
        }
    }

    func testWiredClientHasNoWiFiGroup() {
        let client = CentralClient(macAddress: "aa:bb:cc:dd:ee:ff", name: "Printer", ipAddress: nil, connectionType: .wired,
                                   associatedDeviceSerial: nil, site: nil, ssid: nil, vlan: 40, port: "1/1/14",
                                   signalStrength: nil, txDataRate: nil, rxDataRate: nil, connectedAt: nil)
        let groups = ClientFacts.groups(client: client, details: ClientDetails([.vlanName: "40"]))
        XCTAssertEqual(groups.map(\.title), ["Network"], "Empty groups are left out")
        XCTAssertEqual(value("VLAN", in: groups), "40")
        XCTAssertEqual(groups[0].facts.first { $0.label == "MAC" }?.isCopyable, true)
    }

    func testSignalQuality() {
        XCTAssertEqual([45, 34, 20, 8].map { SignalQuality(snr: $0) }, [.excellent, .good, .fair, .poor])
        XCTAssertEqual(SignalQuality(snr: 8).level, .critical)
    }

    private func value(_ label: String, in groups: [FactGroup]) -> String? {
        groups.flatMap(\.facts).first { $0.label == label }?.value
    }
}
