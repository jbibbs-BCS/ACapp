import XCTest
@testable import ArubaCentral

/// The app shares Central's rate limit with other people and tools, so it must not ask twice.
@MainActor
final class APIBudgetTests: XCTestCase {
    private var sut: CentralAPIClient!
    private var usage: APIUsage!
    private var defaults: UserDefaults!
    private var time = Date(timeIntervalSince1970: 1_800_000_000)
    private let keychain = KeychainManager()

    override func setUp() {
        super.setUp()
        KeychainManager.Key.allCases.forEach { keychain.delete(for: $0) }
        try! keychain.save("valid-token", for: .accessToken)
        try! keychain.save(String(Date().timeIntervalSince1970 + 3600), for: .tokenExpiry)
        defaults = UserDefaults(suiteName: "APIBudgetTests")!
        defaults.removePersistentDomain(forName: "APIBudgetTests")
        usage = APIUsage(defaults: defaults, now: { [unowned self] in time })
        sut = CentralAPIClient(authManager: AuthTokenManager(session: MockURLProtocol.makeSession()),
                               session: MockURLProtocol.makeSession(), usage: usage, now: { [unowned self] in time })
        sut.actionPollInterval = 0
        sut.maxCallsPerSecond = .max
        MockURLProtocol.respondWith(statusCode: 200, json: #"{"items":[],"next":null}"#)
    }

    override func tearDown() {
        KeychainManager.Key.allCases.forEach { keychain.delete(for: $0) }
        MockURLProtocol.requestHandler = nil
        super.tearDown()
    }

    func testRepeatedQuestionIsAskedOnceUntilItIsOld() async throws {
        _ = try await sut.fetchSiteHealth()
        _ = try await sut.fetchSiteHealth()
        XCTAssertEqual(usage.calls, 1)
        XCTAssertEqual(usage.saved, 1)

        time += 61
        _ = try await sut.fetchSiteHealth()
        XCTAssertEqual(usage.calls, 2)
    }

    func testTwoPagesAskingAtOnceShareACall() async throws {
        async let first = sut.fetchAllAPs()
        async let second = sut.fetchAllAPs()
        _ = try await (first, second)
        XCTAssertEqual(usage.calls, 1)
    }

    func testRefreshAsksAgainButOnlyForItsOwnData() async throws {
        _ = try await sut.fetchSiteHealth()
        _ = try await sut.fetchAllAPs()
        sut.expireCache(containing: "/v1/aps")
        _ = try await sut.fetchSiteHealth()
        _ = try await sut.fetchAllAPs()
        XCTAssertEqual(usage.calls, 3)
    }

    func testFailuresAreNotKept() async throws {
        MockURLProtocol.respondWith(statusCode: 500, json: "{}")
        do {
            _ = try await sut.fetchSiteHealth()
            XCTFail("Expected throw")
        } catch { XCTAssertEqual(error as? APIError, .serverError(500)) }
        MockURLProtocol.respondWith(statusCode: 200, json: #"{"items":[]}"#)
        _ = try await sut.fetchSiteHealth()
        XCTAssertEqual(usage.calls, 2)
    }

    func testClearingAnAlertForgetsTheAlertList() async throws {
        _ = try await sut.fetchAlerts()
        MockURLProtocol.respondWith(statusCode: 200, json: "{}")
        try await sut.clearAlert(key: "k", reason: .resolved)
        MockURLProtocol.respondWith(statusCode: 200, json: #"{"items":[],"next":null}"#)
        _ = try await sut.fetchAlerts()
        XCTAssertEqual(usage.callsByKind["Alerts"], 3)
    }

    func testRateLimitIsRetriedOnlyOnce() async {
        MockURLProtocol.respondWith(statusCode: 429, json: "{}")
        do {
            _ = try await sut.fetchSiteHealth()
            XCTFail("Expected throw")
        } catch { XCTAssertEqual(error as? APIError, .rateLimited) }
        XCTAssertEqual(usage.calls, 2)
    }

    func testCallsAreSortedByPurposeWithoutKeepingSerials() async throws {
        _ = try await sut.fetchAllAPs()
        _ = try await sut.fetchSwitchInterfaces(serial: "SECRET1")
        _ = try await sut.fetchAlerts()
        XCTAssertEqual(usage.callsByKind, ["Access point list": 1, "Switch pages": 1, "Site health": 1, "Alerts": 1])
        usage.reset()
        XCTAssertEqual(usage.calls, 0)
        XCTAssertTrue(usage.callsByKind.isEmpty)
    }

    func testSavedCopyIsUsedOnlyWithoutAConnection() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "OfflineStoreTests")
        let store = OfflineStore(directory: folder)
        store.removeAll()
        defer { store.removeAll() }
        let client = CentralAPIClient(authManager: AuthTokenManager(session: MockURLProtocol.makeSession()),
                                      session: MockURLProtocol.makeSession(), usage: usage, offline: store)
        client.actionPollInterval = 0
        MockURLProtocol.respondWith(statusCode: 200, json: #"{"items":[],"next":null}"#)
        _ = try await client.fetchAllAPs()
        XCTAssertNil(client.savedCopyDate)

        MockURLProtocol.requestHandler = nil        // fails as if offline
        client.expireCache(containing: nil)
        _ = try await client.fetchAllAPs()
        XCTAssertNotNil(client.savedCopyDate)

        MockURLProtocol.respondWith(statusCode: 403, json: "{}")
        do {
            _ = try await client.fetchAllAPs()
            XCTFail("A refusal must not be hidden by old data")
        } catch { XCTAssertEqual(error as? APIError, .forbidden) }

        client.forgetEverything()
        MockURLProtocol.requestHandler = nil
        do {
            _ = try await client.fetchAllAPs()
            XCTFail("Expected throw")
        } catch { XCTAssertEqual(error as? APIError, .networkError) }
    }

    func testNothingFromAHiddenSiteIsShown() async throws {
        MockURLProtocol.requestHandler = { request in
            let url = request.url!
            let filter = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "filter" }?.value ?? ""
            let isHidden = filter.contains("siteId eq '9'")
            let json: String
            switch url.path {
            case "/network-monitoring/v1/sites-health":
                let rest = #""health":{"groups":[{"name":"Good","value":90}]}"#
                json = #"{"items":[{"id":"1","siteName":"HQ",\#(rest)},{"id":"9","siteName":"Test Equipment",\#(rest)}]}"#
            case "/network-notifications/v1/alerts":
                let lab = #"{"id":"lab","name":"Down","severity":"Critical","status":"Active"}"#
                json = isHidden ? #"{"items":[\#(lab)]}"# : #"{"items":[{"id":"real","name":"Down","severity":"Critical","status":"Active"},\#(lab)]}"#
            case "/network-notifications/v1/alerts/classification":
                json = #"{"classificationData":[{"name":"Critical","count":\#(isHidden ? 1 : 2)}]}"#
            case "/network-monitoring/v1/aps":
                json = #"{"items":[{"serialNumber":"A","deviceName":"A","siteName":"HQ"},{"serialNumber":"B","deviceName":"B","siteName":"TEST EQUIPMENT"}]}"#
            default:
                json = #"{"items":[{"macAddress":"aa","siteName":"Test Equipment"},{"macAddress":"bb"}]}"#
            }
            return (HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!, Data(json.utf8))
        }
        let sites = try await sut.fetchSiteHealth()
        let aps = try await sut.fetchAllAPs()
        let clients = try await sut.fetchAllClients()
        let alerts = try await sut.fetchAlerts()
        let critical = try await sut.fetchCriticalAlertCount()
        XCTAssertEqual(sites.map(\.name), ["HQ"])
        XCTAssertEqual(aps.map(\.serial), ["A"])
        XCTAssertEqual(clients.map(\.macAddress), ["bb"], "A client with no site is still shown")
        XCTAssertEqual(alerts.items.map(\.id), ["real"])
        XCTAssertEqual(critical, 1)
    }

    func testReadsWhatIsLeftForTheAccount() async throws {
        MockURLProtocol.requestHandler = { request in
            (HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil,
                             headerFields: ["X-RateLimit-Remaining": "4210", "X-RateLimit-Limit": "5000"])!,
             Data(#"{"items":[]}"#.utf8))
        }
        _ = try await sut.fetchSiteHealth()
        XCTAssertEqual(usage.remaining, 4_210)
        XCTAssertEqual(usage.limit, 5_000)
    }

    func testCountsStartOverEachDayAndSurviveARelaunch() {
        usage.recordCall()
        XCTAssertEqual(APIUsage(defaults: defaults, now: { [unowned self] in time }).calls, 1)
        time += 86_400
        usage.recordCall()
        XCTAssertEqual(usage.calls, 1)
    }
}

extension APIUsage {
    /// Tests run inside the app, so the shared count would include their made-up calls.
    static func forTests() -> APIUsage {
        let name = "APIUsage.tests"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return APIUsage(defaults: defaults)
    }
}
