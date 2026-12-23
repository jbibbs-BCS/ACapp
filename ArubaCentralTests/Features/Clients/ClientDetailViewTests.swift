import XCTest
@testable import ArubaCentral

@MainActor
final class ClientDetailViewTests: XCTestCase {

    var mockClient: MockCentralAPIClient!
    var sut: ClientDetailViewModel!

    let wirelessClient = CentralClient(
        macAddress: "aa:11:bb:22:cc:33", name: "MacBook-Josh",
        ipAddress: "10.0.1.100", connectionType: .wireless,
        associatedDeviceSerial: "AP-SN001", site: "HQ",
        ssid: "Corp-WiFi", vlan: nil, port: nil,
        signalStrength: -65, txDataRate: 120.0, rxDataRate: 45.0,
        connectedAt: Date(timeIntervalSince1970: 1_751_000_000)
    )

    let wiredClient = CentralClient(
        macAddress: "bb:22:cc:33:dd:44", name: "Printer-01",
        ipAddress: "10.0.1.200", connectionType: .wired,
        associatedDeviceSerial: "SW-SN001", site: "HQ",
        ssid: nil, vlan: 10, port: "1/1/1",
        signalStrength: nil, txDataRate: nil, rxDataRate: nil,
        connectedAt: nil
    )

    override func setUp() {
        super.setUp()
        mockClient = MockCentralAPIClient()
    }

    override func tearDown() { sut = nil; mockClient = nil; super.tearDown() }

    func testShowsWhatTheListKnewWhenDetailsFail() async {
        sut = ClientDetailViewModel(client: wirelessClient, apiClient: mockClient)
        await sut.load()
        XCTAssertEqual(sut.client, wirelessClient)
        XCTAssertEqual(sut.details, ClientDetails())
    }

    func testLoadBringsDetailsAndSite() async {
        mockClient.clientRecordResult = .success(ClientRecord(client: wiredClient, details: ClientDetails([.hostName: "prn-1"])))
        mockClient.sitesResult = .success([Site(id: "1", name: "HQ", healthPct: 90, deviceCount: 1, clientCount: 1)])
        sut = ClientDetailViewModel(client: wirelessClient, apiClient: mockClient)
        await sut.load()
        XCTAssertEqual(sut.client.macAddress, wiredClient.macAddress)
        XCTAssertEqual(sut.details[.hostName], "prn-1")
        XCTAssertEqual(sut.site?.id, "1")
    }

    func testLoadSetsConnectedNameForWirelessClient() async {
        let ap = AccessPoint(serial: "AP-SN001", name: "AP-Lobby", model: "AP-635",
                             status: .up, ipAddress: nil, macAddress: "",
                             firmware: nil, uptime: nil, site: "HQ", clientCount: nil)
        mockClient.apDetailResult = .success(ap)
        sut = ClientDetailViewModel(client: wirelessClient, apiClient: mockClient)
        await sut.load()
        XCTAssertEqual(sut.connectedDeviceName, "AP-Lobby")
    }

    func testLoadSetsConnectedNameForWiredClient() async {
        let sw = CentralSwitch(serial: "SW-SN001", name: "Core-Switch-01", model: "6300M",
                               status: .up, ipAddress: nil, macAddress: nil,
                               firmware: nil, uptime: nil, site: "HQ", stackId: nil)
        mockClient.switchDetailResult = .success(sw)
        sut = ClientDetailViewModel(client: wiredClient, apiClient: mockClient)
        await sut.load()
        XCTAssertEqual(sut.connectedDeviceName, "Core-Switch-01")
    }

    func testClientOnAStackMemberLinksToTheStacksConductor() async {
        let conductor = makeStackSwitch("SW-SN000", role: "Conductor")
        let member    = makeStackSwitch("SW-SN001", role: "Member")
        mockClient.switchesResult = .success(.of([conductor, member]))
        sut = ClientDetailViewModel(client: wiredClient, apiClient: mockClient)
        await sut.load()
        guard case .switch_(let sw) = sut.connectedDevice else { return XCTFail("Expected a switch") }
        XCTAssertEqual(sw.serial, "SW-SN000")
        XCTAssertEqual(sw.stackId, "STACK-1")
        XCTAssertNil(mockClient.lastSiteFilter, "The whole list is usually cached; one site's is not")
    }

    func testUnknownDeviceLeavesNoLink() async {
        sut = ClientDetailViewModel(client: wirelessClient, apiClient: mockClient)
        await sut.load()
        XCTAssertNil(sut.connectedDevice)
    }

    private func makeStackSwitch(_ serial: String, role: String) -> CentralSwitch {
        CentralSwitch(serial: serial, name: "Stack", model: "6300M", status: .up, ipAddress: nil,
                      macAddress: nil, firmware: nil, uptime: nil, site: "HQ",
                      stackId: "STACK-1", switchRole: role)
    }

    func testLoadDoesNothingWhenNoSerial() async {
        let clientWithNoSerial = CentralClient(
            macAddress: "cc:33", name: nil, ipAddress: nil,
            connectionType: .wired, associatedDeviceSerial: nil,
            site: nil, ssid: nil, vlan: nil, port: nil,
            signalStrength: nil, txDataRate: nil, rxDataRate: nil, connectedAt: nil
        )
        sut = ClientDetailViewModel(client: clientWithNoSerial, apiClient: mockClient)
        await sut.load()
        XCTAssertNil(sut.connectedDeviceName)
    }
}
