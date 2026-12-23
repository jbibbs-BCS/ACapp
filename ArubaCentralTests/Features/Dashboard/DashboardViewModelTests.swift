import XCTest
@testable import ArubaCentral

@MainActor
final class DashboardViewModelTests: XCTestCase {

    var mockClient: MockCentralAPIClient!
    var sut: DashboardViewModel!

    override func setUp() {
        super.setUp()
        mockClient = MockCentralAPIClient()
        sut = DashboardViewModel(apiClient: mockClient)
    }

    override func tearDown() {
        sut = nil
        mockClient = nil
        super.tearDown()
    }

    // MARK: - Initial state

    func testInitialStateIsIdle() {
        if case .idle = sut.sitesState { } else {
            XCTFail("Expected idle, got \(sut.sitesState)")
        }
    }

    // MARK: - load()

    func testLoadSetsLoadingThenLoaded() async {
        let sites = [makeSite(id: "s1", name: "HQ", score: 90)]
        mockClient.sitesResult = .success(sites)

        await sut.load()

        guard case .loaded(let result) = sut.sitesState else {
            return XCTFail("Expected loaded")
        }
        XCTAssertEqual(result.count, 1)
        XCTAssertEqual(result[0].name, "HQ")
    }

    func testLoadCallsFetchSiteHealthOnce() async {
        mockClient.sitesResult = .success([])
        await sut.load()
        XCTAssertEqual(mockClient.fetchSitesCallCount, 1)
    }

    func testLoadSetsErrorStateOnFailure() async {
        mockClient.sitesResult = .failure(.networkError)
        await sut.load()

        guard case .error(let error) = sut.sitesState else {
            return XCTFail("Expected error")
        }
        XCTAssertEqual(error, .networkError)
    }

    func testLoadSetsErrorForbidden() async {
        mockClient.sitesResult = .failure(.forbidden)
        await sut.load()

        guard case .error(let error) = sut.sitesState else {
            return XCTFail("Expected error")
        }
        XCTAssertEqual(error, .forbidden)
    }

    func testReturningKeepsSitesThroughAPassingFailure() async {
        mockClient.sitesResult = .success([makeSite(id: "s1", name: "HQ", score: 90)])
        await sut.load()
        mockClient.sitesResult = .failure(.networkError)
        await sut.load()
        XCTAssertEqual(sut.sitesState.value?.map(\.name), ["HQ"])
        XCTAssertEqual(mockClient.fetchSitesCallCount, 2, "It should still have tried")
    }

    func testReturningShowsRejectedCredentials() async {
        mockClient.sitesResult = .success([makeSite(id: "s1", name: "HQ", score: 90)])
        await sut.load()
        mockClient.sitesResult = .failure(.unauthorized)
        await sut.load()
        XCTAssertEqual(sut.sitesState.error, .unauthorized)
    }

    func testPullToRefreshShowsTheFailure() async {
        mockClient.sitesResult = .success([makeSite(id: "s1", name: "HQ", score: 90)])
        await sut.load()
        mockClient.sitesResult = .failure(.networkError)
        await sut.refresh()
        XCTAssertEqual(sut.sitesState.error, .networkError)
    }

    func testMissingCredentialsAskForSettings() async {
        mockClient.sitesResult = .failure(.unauthorized)
        await sut.load()
        XCTAssertTrue(sut.needsCredentials)

        mockClient.sitesResult = .failure(.networkError)
        await sut.load()
        XCTAssertFalse(sut.needsCredentials)
    }

    // MARK: - refresh()

    func testRefreshReloadsFromScratch() async {
        let firstBatch  = [makeSite(id: "s1", name: "Old", score: 50)]
        let secondBatch = [makeSite(id: "s1", name: "New", score: 90)]
        mockClient.sitesResult = .success(firstBatch)
        await sut.load()

        mockClient.sitesResult = .success(secondBatch)
        await sut.refresh()

        guard case .loaded(let result) = sut.sitesState else {
            return XCTFail("Expected loaded")
        }
        XCTAssertEqual(result[0].name, "New")
        XCTAssertEqual(mockClient.fetchSitesCallCount, 2)
    }

    // MARK: - Devices down

    func testDownCountComesFromDevicesNotHealthScores() async {
        mockClient.sitesResult = .success([makeSite(id: "s1", name: "HQ", score: 20)])
        mockClient.apsResult = .success(.of([
            makeAP("AP1", .down, site: "HQ"), makeAP("AP2", .up, site: "HQ"), makeAP("AP3", .unknown, site: "HQ"),
            makeAP("AP4", .down, site: "Test Equipment"),
        ]))
        await sut.load()
        XCTAssertEqual(sut.summary.down, 1, "Unknown devices and hidden sites don't count")
    }

    func testSnapshotForTheWidgetNeedsEveryNumberFresh() async {
        mockClient.sitesResult = .success([makeSite(id: "s1", name: "HQ", score: 40)])
        mockClient.apsResult = .failure(.rateLimited)
        await sut.load()
        XCTAssertNil(sut.snapshot)

        mockClient.apsResult = .success(.of([makeAP("AP1", .down, site: "HQ")]))
        mockClient.savedCopyDate = Date()
        await sut.load()
        XCTAssertNil(sut.snapshot, "Saved copies are not news")

        mockClient.savedCopyDate = nil
        await sut.load()
        XCTAssertEqual(sut.snapshot?.down, 1)
        XCTAssertEqual(sut.snapshot?.accessPoints, StatusSnapshot.Tally(up: 0, down: 1, total: 1))
        XCTAssertEqual(sut.snapshot?.worst.map(\.name), ["HQ"])
    }

    func testDownCountIsUnknownWhenDevicesFail() async {
        mockClient.sitesResult = .success([makeSite(id: "s1", name: "HQ", score: 90)])
        mockClient.apsResult = .failure(.rateLimited)
        await sut.load()
        XCTAssertNil(sut.summary.down)
        XCTAssertEqual(sut.sitesState.value?.count, 1)
    }

    func testCriticalAlertsAreCountedOrLeftUnknown() async {
        mockClient.sitesResult = .success([makeSite(id: "s1", name: "HQ", score: 90)])
        mockClient.criticalAlertsResult = .success(3)
        await sut.load()
        XCTAssertEqual(sut.summary.criticalAlerts, 3)
        mockClient.criticalAlertsResult = .failure(.networkError)
        await sut.refresh()
        XCTAssertNil(sut.summary.criticalAlerts)
    }

    private func makeAP(_ serial: String, _ status: DeviceStatus, site: String) -> AccessPoint {
        AccessPoint(serial: serial, name: serial, model: "AP-635", status: status, ipAddress: nil, macAddress: "",
                    firmware: nil, uptime: nil, site: site, clientCount: nil)
    }

    // MARK: - Hidden sites

    func testTestEquipmentSiteIsHidden() async {
        let sites = [
            makeSite(id: "s1", name: "HQ", score: 90),
            makeSite(id: "s2", name: "Test Equipment", score: 90),
            makeSite(id: "s3", name: "test equipment", score: 50),   // case-insensitive
        ]
        mockClient.sitesResult = .success(sites)
        await sut.load()

        guard case .loaded(let result) = sut.sitesState else {
            return XCTFail("Expected loaded")
        }
        XCTAssertEqual(result.map(\.name), ["HQ"])
    }

    // MARK: - Helpers

    private func makeSite(id: String, name: String, score: Int) -> Site {
        Site(id: id, name: name, healthPct: score, deviceCount: 2, clientCount: 1)
    }
}
