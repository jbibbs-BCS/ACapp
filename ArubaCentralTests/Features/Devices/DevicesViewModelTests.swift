import XCTest
@testable import ArubaCentral

@MainActor
final class DevicesViewModelTests: XCTestCase {

    var mockClient: MockCentralAPIClient!
    var sut: DevicesViewModel!

    override func setUp() {
        super.setUp()
        mockClient = MockCentralAPIClient()
        sut = DevicesViewModel(apiClient: mockClient)
    }

    override func tearDown() {
        sut = nil
        mockClient = nil
        super.tearDown()
    }

    // MARK: - Initial state

    func testInitialStateIsIdle() {
        if case .idle = sut.devicesState { } else { XCTFail("Expected idle") }
    }

    // MARK: - load

    func testLoadFetchesBothAPsAndSwitches() async {
        mockClient.apsResult      = .success(.of([makeAP("AP1")]))
        mockClient.switchesResult = .success(.of([makeSW("SW1")]))
        await sut.load()
        guard case .loaded(let items) = sut.devicesState else { return XCTFail() }
        XCTAssertEqual(items.count, 2)
    }

    func testLoadSetsErrorWhenAPsFail() async {
        mockClient.apsResult      = .failure(.serverError(500))
        mockClient.switchesResult = .success(.empty())
        await sut.load()
        guard case .error = sut.devicesState else { return XCTFail("Expected error") }
    }

    func testReturningUpdatesTheListAndKeepsItOnFailure() async {
        mockClient.apsResult = .success(.of([makeAP("AP1")]))
        await sut.load()
        mockClient.apsResult = .success(.of([makeAP("AP1"), makeAP("AP2")]))
        await sut.load()
        XCTAssertEqual(sut.devicesState.value?.count, 2)

        mockClient.apsResult = .failure(.rateLimited)
        await sut.load()
        XCTAssertEqual(sut.devicesState.value?.count, 2)
    }

    func testLoadReadsEveryPageOfAPs() async {
        mockClient.queuedAPsResults = [
            .success(PaginatedResponse(items: [makeAP("AP1")], total: 2, next: "2")),
            .success(.of([makeAP("AP2")])),
        ]
        await sut.load()
        XCTAssertEqual(sut.devicesState.value?.map(\.serial), ["AP1", "AP2"])
    }

    // MARK: - Filtering

    func testFiltersCombine() async {
        await loadTwoSites()
        let all = sut.devicesState.value ?? []
        func names(_ filter: DeviceFilter) -> [String] { all.filter(filter.includes).map(\.name) }

        XCTAssertEqual(names(DeviceFilter()), ["AP1", "AP2", "AP3", "SW1", "SW2"])
        XCTAssertEqual(names(DeviceFilter(site: "Oak")), ["AP1", "AP2", "SW1"])
        XCTAssertEqual(names(DeviceFilter(type: .switch_)), ["SW1", "SW2"])
        XCTAssertEqual(names(DeviceFilter(onlyDown: true)), ["AP2", "SW2"])
        XCTAssertEqual(names(DeviceFilter(site: "Oak", type: .ap, onlyDown: true)), ["AP2"])
    }

    func testSiteOptionsCountDevicesAndFollowTheType() async {
        await loadTwoSites()
        XCTAssertEqual(sut.siteOptions(type: .all), [
            SiteOption(name: "Elm", count: 2, down: 1), SiteOption(name: "Oak", count: 3, down: 1),
        ])
        XCTAssertEqual(sut.siteOptions(type: .ap), [
            SiteOption(name: "Elm", count: 1, down: 0), SiteOption(name: "Oak", count: 2, down: 1),
        ])
    }

    func testStackCountsEachMemberThatIsDown() async {
        mockClient.switchesResult = .success(.of([
            makeSW("M1", .down, stack: "S"), makeSW("M2", .down, stack: "S"), makeSW("M3", .up, stack: "S"),
        ]))
        await sut.load()
        let items = sut.devicesState.value ?? []
        XCTAssertEqual(items.count, 1)
        XCTAssertEqual(items.downCount, 2)
        XCTAssertEqual(items.deviceCount, 3)
        XCTAssertTrue(DeviceFilter(onlyDown: true).includes(items[0]))
    }

    func testGroupsPutProblemsFirst() async {
        mockClient.apsResult = .success(.of([makeAP("AP1"), makeAP("AP2", .unknown), makeAP("AP3", .down)]))
        await sut.load()
        XCTAssertEqual((sut.devicesState.value ?? []).groupedByStatus.map(\.status), [.down, .unknown, .up])
    }

    private func loadTwoSites() async {
        mockClient.apsResult = .success(.of([
            makeAP("AP3", site: "Elm"), makeAP("AP1", site: "Oak"), makeAP("AP2", .down, site: "Oak"),
        ]))
        mockClient.switchesResult = .success(.of([makeSW("SW1", site: "Oak"), makeSW("SW2", .down, site: "Elm")]))
        await sut.load()
    }

    // MARK: - Helpers

    private func makeAP(_ serial: String, _ status: DeviceStatus = .up, site: String? = nil) -> AccessPoint {
        AccessPoint(serial: serial, name: serial, model: "AP-635", status: status,
                    ipAddress: nil, macAddress: "", firmware: nil, uptime: nil,
                    site: site, clientCount: nil)
    }

    private func makeSW(_ serial: String, _ status: DeviceStatus = .up, site: String? = nil,
                        stack: String? = nil) -> CentralSwitch {
        CentralSwitch(serial: serial, name: serial, model: "6300M", status: status,
                      ipAddress: nil, macAddress: nil, firmware: nil, uptime: nil,
                      site: site, stackId: stack)
    }
}
