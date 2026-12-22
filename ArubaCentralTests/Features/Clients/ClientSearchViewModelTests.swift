import XCTest
@testable import ArubaCentral

@MainActor
final class ClientSearchViewModelTests: XCTestCase {
    private var mockClient: MockCentralAPIClient!
    private var now: Date!
    private var sut: ClientSearchViewModel!

    override func setUp() {
        super.setUp()
        now = Date(timeIntervalSince1970: 1_000)
        mockClient = MockCentralAPIClient()
        sut = ClientSearchViewModel(apiClient: mockClient, now: { [unowned self] in self.now })
    }

    override func tearDown() {
        sut = nil
        mockClient = nil
        now = nil
        super.tearDown()
    }

    func testGlobalScopeFetchesClientsWithNilSiteAndLimit1000() async {
        mockClient.queuedClientsResults = [
            .success(.init(items: [client(name: "Josh", site: "HQ")], total: 2, next: "page-2")),
            .success(.init(items: [client(name: "Josh Two", site: "Branch")], total: 2, next: nil))
        ]

        sut.query = "Josh"
        await waitForLoadedResults()

        XCTAssertEqual(
            mockClient.clientFetchCalls,
            [
                .init(site: nil, limit: 1_000, next: nil),
                .init(site: nil, limit: 1_000, next: "page-2")
            ]
        )
    }

    func testSelectedSiteScopesIndexFetch() async {
        mockClient.clientsResult = .success(.of([client(name: "Josh", site: "HQ")]))
        sut.setScope(siteName: "HQ")

        sut.query = "Josh"
        await waitForLoadedResults()

        XCTAssertEqual(mockClient.clientFetchCalls, [.init(site: "HQ", limit: 1_000, next: nil)])
    }

    func testSecondQueryUsesCacheWithoutAnotherListFetch() async {
        mockClient.clientsResult = .success(.of([
            client(name: "Josh", site: "HQ"),
            client(macAddress: "11:22:33:44:55:66", name: "Jane", site: "HQ")
        ]))

        sut.query = "Josh"
        await waitForResults(named: ["Josh"])
        sut.query = "Jane"
        await waitForResults(named: ["Jane"])

        XCTAssertEqual(mockClient.fetchClientsCallCount, 1)
    }

    func testSiteChangeClearsQueryResultsAndUsesIndependentCache() async {
        mockClient.queuedClientsResults = [
            .success(.of([client(name: "Global Josh", site: "HQ")])),
            .success(.of([client(name: "Site Josh", site: "Branch")]))
        ]
        sut.query = "Josh"
        await waitForLoadedResults()

        sut.setScope(siteName: "Branch")
        XCTAssertEqual(sut.query, "")
        XCTAssertNil(sut.results.value)

        sut.query = "Josh"
        await waitForLoadedResults()
        XCTAssertEqual(mockClient.clientFetchCalls.map(\.site), [nil, "Branch"])
    }

    func testRefreshInvalidatesCurrentScopeCache() async {
        mockClient.queuedClientsResults = [
            .success(.of([client(name: "Original Josh", site: "HQ")])),
            .success(.of([client(name: "Refreshed Josh", site: "HQ")]))
        ]
        sut.query = "Josh"
        await waitForLoadedResults()

        await sut.refresh()
        XCTAssertEqual(sut.results.value?.first?.name, "Refreshed Josh")
        XCTAssertEqual(mockClient.fetchClientsCallCount, 2)
    }

    func testRefreshWithEmptyQueryInvalidatesCurrentScopeCache() async {
        mockClient.queuedClientsResults = [
            .success(.of([client(name: "Original Josh", site: "HQ")])),
            .success(.of([client(name: "Refreshed Josh", site: "HQ")]))
        ]
        sut.query = "Josh"
        await waitForLoadedResults()

        sut.clear()
        await sut.refresh()
        sut.query = "Josh"
        await waitForLoadedResults()

        XCTAssertEqual(sut.results.value?.first?.name, "Refreshed Josh")
        XCTAssertEqual(mockClient.fetchClientsCallCount, 2)
    }

    func testCompleteMACUsesDetailLookupBeforeIndexFetch() async {
        let exactClient = client(macAddress: "aa:bb:cc:dd:ee:ff", name: "Josh", site: "HQ")
        mockClient.clientDetailResult = .success(exactClient)

        sut.query = "aa-bb-cc-dd-ee-ff"
        await waitForLoadedResults()

        XCTAssertEqual(sut.results.value, [exactClient])
        XCTAssertEqual(mockClient.fetchClientDetailCallCount, 1)
        XCTAssertEqual(mockClient.fetchClientsCallCount, 0)
    }

    func testDetailLookup404FallsBackToScopedIndex() async {
        let indexedClient = client(macAddress: "aa:bb:cc:dd:ee:ff", name: "Josh", site: "HQ")
        mockClient.clientDetailResult = .failure(.serverError(404))
        mockClient.clientsResult = .success(.of([indexedClient]))

        sut.query = "aa:bb:cc:dd:ee:ff"
        await waitForLoadedResults()

        XCTAssertEqual(sut.results.value, [indexedClient])
        XCTAssertEqual(mockClient.fetchClientDetailCallCount, 1)
        XCTAssertEqual(mockClient.fetchClientsCallCount, 1)
    }

    func testOlderCancelledSearchCannotReplaceNewerResults() async {
        // The older fetch must outlast the second query's 400 ms debounce, or it finishes
        // before it is cancelled and its list is (correctly) cached for the new query.
        mockClient.clientsDelay = 0.8
        mockClient.clientsDelayIgnoresCancellation = true
        mockClient.queuedClientsResults = [
            .success(.of([client(name: "Older Josh", site: "HQ")])),
            .success(.of([client(name: "Newer Jane", site: "HQ")]))
        ]
        sut.query = "Josh"
        try? await Task.sleep(nanoseconds: 550_000_000)
        XCTAssertEqual(mockClient.fetchClientsCallCount, 1, "The older fetch should be in flight")
        sut.query = "Jane"

        await waitForResults(named: ["Newer Jane"], timeout: 4)

        XCTAssertEqual(mockClient.fetchClientsCallCount, 2)
    }

    func testExpiredCacheRefetchesScope() async {
        mockClient.queuedClientsResults = [
            .success(.of([client(name: "Original Josh", site: "HQ")])),
            .success(.of([client(name: "Expired Josh", site: "HQ")]))
        ]
        sut.query = "Josh"
        await waitForLoadedResults()
        now = now.addingTimeInterval(301)
        sut.query = "Expired"

        await waitForResults(named: ["Expired Josh"])

        XCTAssertEqual(mockClient.fetchClientsCallCount, 2)
    }

    private func waitForLoadedResults(timeout: TimeInterval = 2) async {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if case .loaded = sut.results { return }
            try? await Task.sleep(nanoseconds: 25_000_000)
        }
        XCTFail("Timed out waiting for loaded search results")
    }

    /// Use after a second query: the first query's results stay `.loaded` through the
    /// debounce, so waiting for "any loaded results" would return too early.
    private func waitForResults(named names: [String], timeout: TimeInterval = 2) async {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if sut.results.value?.compactMap(\.name) == names { return }
            try? await Task.sleep(nanoseconds: 25_000_000)
        }
        XCTFail("Timed out waiting for \(names); got \(sut.results)")
    }

    private func client(
        macAddress: String = "aa:bb:cc:dd:ee:ff",
        name: String,
        site: String
    ) -> CentralClient {
        CentralClient(
            macAddress: macAddress,
            name: name,
            ipAddress: "10.0.1.10",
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
