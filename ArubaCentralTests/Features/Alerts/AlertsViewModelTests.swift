import XCTest
@testable import ArubaCentral

@MainActor
final class AlertsViewModelTests: XCTestCase {

    var mockClient: MockCentralAPIClient!
    var sut: AlertsViewModel!

    override func setUp() {
        super.setUp()
        mockClient = MockCentralAPIClient()
        sut = AlertsViewModel(apiClient: mockClient)
    }

    override func tearDown() { sut = nil; mockClient = nil; super.tearDown() }

    // MARK: - load

    func testLoadSetsLoadedState() async {
        mockClient.alertsResult = .success(.of([makeAlert("a1", cleared: false)]))
        await sut.load()
        guard case .loaded(let alerts) = sut.alertsState else { return XCTFail() }
        XCTAssertEqual(alerts.count, 1)
    }

    func testLoadSetsErrorOnFailure() async {
        mockClient.alertsResult = .failure(.networkError)
        await sut.load()
        guard case .error = sut.alertsState else { return XCTFail("Expected error") }
    }

    func testSiteListAsksForItsSite() async {
        let siteAlerts = AlertsViewModel(apiClient: mockClient, siteId: "s1")
        await siteAlerts.load()
        XCTAssertEqual(mockClient.lastAlertSiteId, "s1")
        await sut.load()
        XCTAssertNil(mockClient.lastAlertSiteId)
    }

    // MARK: - missingCount

    func testMissingCountNoticesAnEmptyList() async {
        XCTAssertEqual(sut.missingCount(expected: 4), 0, "nothing loaded yet")
        mockClient.alertsResult = .success(.of([]))
        await sut.load()
        XCTAssertEqual(sut.missingCount(expected: 4), 4)
        XCTAssertEqual(sut.missingCount(expected: 0), 0)
    }

    func testMissingCountAllowsForAlertsClearedHere() async {
        mockClient.alertsResult = .success(.of([makeAlert("a1", cleared: false)]))
        await sut.load()
        await sut.acknowledge(alertId: "a1", reason: .resolved)
        XCTAssertEqual(sut.missingCount(expected: 1), 0)
        XCTAssertEqual(sut.missingCount(expected: 2), 1)
    }

    // MARK: - postpone

    func testPostponeMarksTheAlertDeferredAndKeepsItOpen() async {
        mockClient.alertsResult = .success(.of([makeAlert("a1", cleared: false)]))
        await sut.load()
        await sut.postpone(alertId: "a1", until: Date())
        XCTAssertEqual(mockClient.deferredKeys, ["key-a1"])
        XCTAssertEqual(sut.alertsState.value?.first?.isDeferred, true)
        XCTAssertEqual(sut.unacknowledgedCount, 1)
    }

    // MARK: - unacknowledgedCount

    func testUnacknowledgedCountExcludesCleared() async {
        mockClient.alertsResult = .success(.of([
            makeAlert("a1", cleared: false),
            makeAlert("a2", cleared: true),
            makeAlert("a3", cleared: false),
        ]))
        await sut.load()
        XCTAssertEqual(sut.unacknowledgedCount, 2)
    }

    func testUnacknowledgedCountZeroWhenAllCleared() async {
        mockClient.alertsResult = .success(.of([
            makeAlert("a1", cleared: true),
            makeAlert("a2", cleared: true),
        ]))
        await sut.load()
        XCTAssertEqual(sut.unacknowledgedCount, 0)
    }

    // MARK: - acknowledge

    func testAcknowledgeCallsClearAlert() async {
        mockClient.alertsResult = .success(.of([makeAlert("a1", cleared: false)]))
        await sut.load()
        await sut.acknowledge(alertId: "a1", reason: .resolved)
        XCTAssertEqual(mockClient.clearAlertCallCount, 1)
        XCTAssertEqual(mockClient.lastClearedAlertKey, "key-a1", "Central takes the key, not the id")
        XCTAssertEqual(mockClient.lastClearReason, .resolved)
    }

    func testAcknowledgeRefusesWhenAnotherActiveAlertSharesTheKey() async {
        mockClient.alertsResult = .success(.of([
            makeAlert("a1", cleared: false, key: "shared"),
            makeAlert("a2", cleared: false, key: "shared"),
        ]))
        await sut.load()
        await sut.acknowledge(alertId: "a1", reason: .resolved)
        XCTAssertEqual(mockClient.clearAlertCallCount, 0)
        XCTAssertNotNil(sut.actionError)
        XCTAssertEqual(sut.unacknowledgedCount, 2)
    }

    func testAcknowledgeMarksAlertClearedLocally() async {
        mockClient.alertsResult = .success(.of([makeAlert("a1", cleared: false)]))
        await sut.load()
        await sut.acknowledge(alertId: "a1", reason: .resolved)
        guard case .loaded(let alerts) = sut.alertsState else { return XCTFail() }
        XCTAssertTrue(alerts.first(where: { $0.id == "a1" })?.isCleared ?? false)
    }

    func testAcknowledgeDecrementsUnacknowledgedCount() async {
        mockClient.alertsResult = .success(.of([
            makeAlert("a1", cleared: false),
            makeAlert("a2", cleared: false),
        ]))
        await sut.load()
        XCTAssertEqual(sut.unacknowledgedCount, 2)
        await sut.acknowledge(alertId: "a1", reason: .resolved)
        XCTAssertEqual(sut.unacknowledgedCount, 1)
    }

    func testAcknowledgeSetsErrorOnAPIFailure() async {
        mockClient.alertsResult  = .success(.of([makeAlert("a1", cleared: false)]))
        mockClient.clearAlertError = .serverError(500)
        await sut.load()
        await sut.acknowledge(alertId: "a1", reason: .resolved)
        XCTAssertNotNil(sut.actionError)
    }

    func testCurrentAlertReflectsAcknowledge() async {
        let alert = makeAlert("a1", cleared: false)
        mockClient.alertsResult = .success(.of([alert]))
        await sut.load()
        await sut.acknowledge(alertId: "a1", reason: .resolved)
        XCTAssertTrue(sut.current(alert).isCleared)
    }

    func testCurrentAlertFallsBackWhenNotLoaded() {
        let alert = makeAlert("a1", cleared: false)
        XCTAssertEqual(sut.current(alert), alert)
    }

    // MARK: - Pagination

    func testLoadNextPageAppendsAlerts() async {
        let firstPage  = (0..<100).map { makeAlert("a\($0)", cleared: false) }
        let secondPage = (100..<120).map { makeAlert("b\($0)", cleared: false) }

        mockClient.alertsResult = .success(PaginatedResponse(items: firstPage, total: 120, next: "page2"))
        await sut.load()

        mockClient.alertsResult = .success(PaginatedResponse(items: secondPage, total: 120, next: nil))
        await sut.loadNextPage()

        guard case .loaded(let alerts) = sut.alertsState else { return XCTFail() }
        XCTAssertEqual(alerts.count, 120)
    }

    func testLoadNextPageDoesNothingWhenNoMore() async {
        mockClient.alertsResult = .success(.of([makeAlert("a1", cleared: false)]))
        await sut.load()
        let callsBefore = mockClient.fetchAlertsCallCount
        await sut.loadNextPage()
        XCTAssertEqual(mockClient.fetchAlertsCallCount, callsBefore)
    }

    func testFailedNextPageStopsAsking() async {
        mockClient.alertsResult = .success(PaginatedResponse(items: [makeAlert("a1", cleared: false)], total: 2, next: "2"))
        await sut.load()
        XCTAssertTrue(sut.canLoadMore)
        mockClient.alertsResult = .failure(.rateLimited)
        await sut.loadNextPage()
        XCTAssertFalse(sut.canLoadMore)
        XCTAssertEqual(sut.unacknowledgedCount, 1)
    }

    // MARK: - Helpers

    private func makeAlert(_ id: String, cleared: Bool, key: String? = nil) -> CentralAlert {
        CentralAlert(id: id, key: key ?? "key-\(id)", name: "AP Down", severity: .critical,
                     description: "AP unreachable", deviceSerial: "SN001",
                     siteName: "HQ", createdAt: Date(), isCleared: cleared)
    }
}
