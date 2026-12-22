import XCTest
@testable import ArubaCentral

@MainActor
final class SearchViewModelTests: XCTestCase {
    private var mockClient: MockCentralAPIClient!
    private var now = Date(timeIntervalSince1970: 1_000)
    private var sut: SearchViewModel!

    override func setUp() {
        super.setUp()
        now = Date(timeIntervalSince1970: 1_000)
        mockClient = MockCentralAPIClient()
        mockClient.apsResult = .success(.of([
            AccessPoint(serial: "AP1", name: "Lobby AP", model: "AP-635", status: .up, ipAddress: nil,
                        macAddress: "11:22:33:44:55:66", firmware: nil, uptime: nil, site: nil, clientCount: nil),
        ]))
        mockClient.clientsResult = .success(.of([client]))
        sut = SearchViewModel(apiClient: mockClient, now: { [unowned self] in self.now })
    }

    func testTypingFiltersWithoutDownloadingAgain() async {
        await sut.refresh()
        sut.query = "lobby"
        await wait { self.ids == ["ap-AP1", "cl-aa:bb:cc:dd:ee:ff"] }
        sut.query = "lobby ap"
        await wait { self.ids == ["ap-AP1"] }
        XCTAssertEqual(mockClient.fetchAllClientsCallCount, 1)
    }

    func testListsAreKeptForFiveMinutes() async {
        await sut.refresh()
        now.addTimeInterval(299)
        sut.prepare()
        XCTAssertFalse(sut.isLoading)
        now.addTimeInterval(2)
        sut.prepare()
        await wait { self.mockClient.fetchAllClientsCallCount == 2 }
    }

    func testDevicesAreSearchableWhileClientsLoad() async {
        let (gate, open) = AsyncStream<Void>.makeStream()
        mockClient.allClientsGate = { for await _ in gate { break } }
        sut.query = "lobby"
        sut.prepare()
        await wait { self.ids == ["ap-AP1"] && self.sut.isLoadingClients }
        open.yield()
        await wait { self.ids.count == 2 && !self.sut.isLoading }
    }

    func testClientFailureKeepsDevicesAndIsRetried() async {
        mockClient.clientsResult = .failure(.rateLimited)
        sut.query = "lobby"
        await sut.refresh()
        await wait { self.ids == ["ap-AP1"] }
        XCTAssertEqual(sut.clientsError, .rateLimited)

        mockClient.clientsResult = .success(.of([client]))
        sut.prepare()
        await wait { self.ids.count == 2 }
        XCTAssertNil(sut.clientsError)
    }

    func testFullMACIsLookedUpDirectlyWhenTheListIsMissing() async {
        mockClient.clientsResult = .failure(.rateLimited)
        mockClient.clientDetailResult = .success(client)
        await sut.refresh()
        sut.query = "aabbccddeeff"
        await wait { self.ids == ["cl-aa:bb:cc:dd:ee:ff"] }
    }

    func testDeviceFailureIsReported() async {
        mockClient.apsResult = .failure(.unauthorized)
        await sut.refresh()
        XCTAssertEqual(sut.error, .unauthorized)
        XCTAssertFalse(sut.isLoading)
    }

    func testShortQueryShowsNothing() async {
        await sut.refresh()
        sut.query = "l"
        try? await Task.sleep(for: .milliseconds(350))
        XCTAssertTrue(sut.matches.isEmpty)
    }

    private var ids: [String] { sut.matches.flatMap(\.results).map(\.id) }

    private var client: CentralClient {
        CentralClient(macAddress: "aa:bb:cc:dd:ee:ff", name: "Lobby Printer", ipAddress: "10.0.0.5",
                      connectionType: .wired, associatedDeviceSerial: nil, site: nil, ssid: nil, vlan: nil,
                      port: nil, signalStrength: nil, txDataRate: nil, rxDataRate: nil, connectedAt: nil)
    }

    private func wait(_ condition: () -> Bool, file: StaticString = #filePath, line: UInt = #line) async {
        let deadline = Date().addingTimeInterval(2)
        while Date() < deadline {
            if condition() { return }
            try? await Task.sleep(for: .milliseconds(20))
        }
        XCTFail("Timed out; results were \(ids)", file: file, line: line)
    }
}
