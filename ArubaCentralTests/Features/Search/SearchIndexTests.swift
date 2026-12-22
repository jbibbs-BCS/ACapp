import XCTest
@testable import ArubaCentral

@MainActor
final class SearchIndexTests: XCTestCase {
    private var sut: SearchIndex!

    override func setUp() {
        super.setUp()
        sut = SearchIndex()
        sut.setSites([Site(id: "s1", name: "Oakridge High", healthPct: 90, deviceCount: 10, clientCount: 50)])
        sut.setAccessPoints([ap("AP10", "OAK-AP-10", mac: "aa:bb:cc:dd:ee:ff"), ap("AP2", "OAK-AP-2", mac: "11:22:33:44:55:66")])
        sut.setSwitches([
            sw("SW1", "OAK-SW-MDF", stack: "STACK", role: "Conductor"),
            sw("SW2", "OAK-SW-MDF", stack: "STACK", role: "Member"),
            sw("SW3", "OAK-SW-IDF", stack: nil, role: nil),
        ])
        sut.setClients([client("jos\u{E9}-laptop", ip: "10.0.1.25", mac: "aa:bb:cc:00:00:01")])
    }

    func testOneQueryFindsEveryKind() {
        XCTAssertEqual(groups("oak"), [.sites, .accessPoints, .switches])
        XCTAssertEqual(groups("JOSE"), [.clients])
        XCTAssertEqual(groups("10.0.1"), [.clients])
    }

    func testMACMatchesInAnyFormat() {
        for query in ["aabbccddeeff", "AA-BB-CC-DD-EE-FF", "aabb.ccdd.eeff", "bccdd"] {
            XCTAssertEqual(ids(query), ["ap-AP10"], query)
        }
        XCTAssertEqual(groups("aa:bb:cc"), [.accessPoints, .clients])
        XCTAssertTrue(ids("a:b").isEmpty, "Too few digits to mean a MAC address")
    }

    func testStackIsOneResultFoundByAnyMember() {
        XCTAssertEqual(ids("SW2"), ["sw-SW1"])
        XCTAssertEqual(ids("OAK-SW-MDF"), ["sw-SW1"])
    }

    func testExactThenPrefixThenNaturalOrder() {
        XCTAssertEqual(ids("oak-ap"), ["ap-AP2", "ap-AP10"])
        XCTAssertEqual(ids("AP2").first, "ap-AP2")
    }

    func testLimitKeepsTheTotal() {
        sut.setClients((0..<80).map { client("Client \($0)", ip: nil, mac: "00:00:00:00:00:\($0)") })
        let clients = sut.matches(for: "client").first { $0.group == .clients }
        XCTAssertEqual(clients?.results.count, 50)
        XCTAssertEqual(clients?.total, 80)
    }

    func testBlankQueryMatchesNothing() {
        XCTAssertTrue(sut.matches(for: "   ").isEmpty)
    }

    private func groups(_ query: String) -> [SearchIndex.Group] { sut.matches(for: query).map(\.group) }
    private func ids(_ query: String) -> [String] { sut.matches(for: query).flatMap(\.results).map(\.id) }

    private func ap(_ serial: String, _ name: String, mac: String) -> AccessPoint {
        AccessPoint(serial: serial, name: name, model: "AP-635", status: .up, ipAddress: nil,
                    macAddress: mac, firmware: nil, uptime: nil, site: nil, clientCount: nil)
    }

    private func sw(_ serial: String, _ name: String, stack: String?, role: String?) -> CentralSwitch {
        CentralSwitch(serial: serial, name: name, model: "6300M", status: .up, ipAddress: nil, macAddress: nil,
                      firmware: nil, uptime: nil, site: nil, stackId: stack, switchRole: role)
    }

    private func client(_ name: String, ip: String?, mac: String) -> CentralClient {
        CentralClient(macAddress: mac, name: name, ipAddress: ip, connectionType: .wireless,
                      associatedDeviceSerial: nil, site: nil, ssid: nil, vlan: nil, port: nil,
                      signalStrength: nil, txDataRate: nil, rxDataRate: nil, connectedAt: nil)
    }
}
