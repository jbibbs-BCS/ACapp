import XCTest
@testable import ArubaCentral

@MainActor
final class CentralAPIClientTests: XCTestCase {

    var authManager: AuthTokenManager!
    var sut: CentralAPIClient!
    var keychain: KeychainManager!

    override func setUp() {
        super.setUp()
        keychain = KeychainManager()
        KeychainManager.Key.allCases.forEach { keychain.delete(for: $0) }
        try! keychain.save("test-id",     for: .clientId)
        try! keychain.save("test-secret", for: .clientSecret)
        try! keychain.save("valid-token", for: .accessToken)
        let expiry = Date().timeIntervalSince1970 + 3600
        try! keychain.save(String(expiry), for: .tokenExpiry)

        authManager = AuthTokenManager(session: MockURLProtocol.makeSession())
        sut = CentralAPIClient(
            authManager: authManager,
            session: MockURLProtocol.makeSession(),
            baseURL: URL(string: "https://us1.api.central.arubanetworks.com")!,
            usage: .forTests()
        )
        sut.maxCallsPerSecond = .max
    }

    override func tearDown() {
        KeychainManager.Key.allCases.forEach { keychain.delete(for: $0) }
        MockURLProtocol.requestHandler = nil
        sut = nil
        authManager = nil
        super.tearDown()
    }

    // MARK: - fetchSiteHealth

    func testFetchSiteHealthDecodesResponse() async throws {
        MockURLProtocol.respondWith(statusCode: 200, json: """
        {
          "items": [
            {
              "id": "s1", "siteName": "HQ",
              "health": {"groups": [{"name":"Poor","value":0},{"name":"Fair","value":10},{"name":"Good","value":90}]},
              "devices": {"count": 10},
              "clients": {"count": 100},
              "alerts": {"totalCount": 0, "groups": []}
            }
          ]
        }
        """)
        let sites = try await sut.fetchSiteHealth()
        XCTAssertEqual(sites.count, 1)
        XCTAssertEqual(sites[0].name, "HQ")
    }

    func testFetchSiteHealthThrowsForbiddenOn403() async {
        MockURLProtocol.respondWith(statusCode: 403)
        do {
            _ = try await sut.fetchSiteHealth()
            XCTFail("Expected throw")
        } catch let e as APIError {
            XCTAssertEqual(e, .forbidden)
        } catch {
            XCTFail("Unexpected error type: \(error)")
        }
    }

    func testFetchSiteHealthThrowsServerErrorOn500() async {
        MockURLProtocol.respondWith(statusCode: 500)
        do {
            _ = try await sut.fetchSiteHealth()
            XCTFail("Expected throw")
        } catch let e as APIError {
            XCTAssertEqual(e, .serverError(500))
        } catch {
            XCTFail("Unexpected error type: \(error)")
        }
    }

    func testFetchSiteHealthThrowsDecodingErrorOnBadJSON() async {
        MockURLProtocol.respondWith(statusCode: 200, json: "not-json")
        do {
            _ = try await sut.fetchSiteHealth()
            XCTFail("Expected throw")
        } catch let e as APIError {
            XCTAssertEqual(e, .decodingError)
        } catch {
            XCTFail("Unexpected error type: \(error)")
        }
    }

    // MARK: - fetchAPs pagination

    func testFetchAPsIncludesLimitAndNextCursor() async throws {
        var capturedRequest: URLRequest?
        MockURLProtocol.requestHandler = { request in
            capturedRequest = request
            let response = HTTPURLResponse(url: request.url!, statusCode: 200,
                                           httpVersion: nil, headerFields: nil)!
            let json = #"{"items":[],"next":null}"#
            return (response, Data(json.utf8))
        }

        _ = try await sut.fetchAPs(site: nil, search: nil, limit: 100, next: "cursor50")
        let urlString = capturedRequest?.url?.absoluteString ?? ""
        XCTAssertTrue(urlString.contains("next=cursor50"), "Expected next cursor in URL: \(urlString)")
        XCTAssertTrue(urlString.contains("limit=100"))
    }

    func testFetchAPsIncludesSiteFilter() async throws {
        var capturedURL: URL?
        MockURLProtocol.requestHandler = { request in
            capturedURL = request.url
            let response = HTTPURLResponse(url: request.url!, statusCode: 200,
                                           httpVersion: nil, headerFields: nil)!
            return (response, Data(#"{"items":[],"next":null}"#.utf8))
        }

        _ = try await sut.fetchAPs(site: "HQ Campus", search: nil, limit: 100, next: nil)
        let urlString = capturedURL?.absoluteString ?? ""
        XCTAssertTrue(urlString.contains("filter="), "Expected OData filter param in URL: \(urlString)")
        XCTAssertTrue(urlString.lowercased().contains("hq"), "Expected site name in filter: \(urlString)")
    }

    // MARK: - Clients

    func testFetchClientsIncludesSelectedSiteAndLimit() async throws {
        var capturedURL: URL?
        MockURLProtocol.requestHandler = { request in
            capturedURL = request.url
            return Self.jsonResponse(for: request, json: #"{"items":[],"next":null}"#)
        }

        _ = try await sut.fetchClients(site: "HQ Campus", limit: 1000, next: "2")

        let components = try XCTUnwrap(URLComponents(url: try XCTUnwrap(capturedURL), resolvingAgainstBaseURL: false))
        XCTAssertEqual(components.queryItems?.first(where: { $0.name == "site-name" })?.value, "HQ Campus")
        XCTAssertEqual(components.queryItems?.first(where: { $0.name == "limit" })?.value, "1000")
        XCTAssertEqual(components.queryItems?.first(where: { $0.name == "next" })?.value, "2")
    }

    func testFetchClientDetailUsesEncodedMACPath() async throws {
        var capturedURL: URL?
        MockURLProtocol.requestHandler = { request in
            capturedURL = request.url
            return Self.jsonResponse(for: request, json: Self.clientJSON(mac: "aa:bb:cc:dd:ee:ff"))
        }

        _ = try await sut.fetchClientDetail(macAddress: "aa:bb:cc:dd:ee:ff")

        XCTAssertTrue(capturedURL?.absoluteString.contains(
            "/network-monitoring/v1/clients/aa%3Abb%3Acc%3Add%3Aee%3Aff"
        ) == true)
    }

    func testFetchClientDetailCanonicalizesUnseparatedMAC() async throws {
        var capturedURL: URL?
        MockURLProtocol.requestHandler = { request in
            capturedURL = request.url
            return Self.jsonResponse(for: request, json: Self.clientJSON(mac: "aa:bb:cc:dd:ee:ff"))
        }

        _ = try await sut.fetchClientDetail(macAddress: "aabbccddeeff")

        XCTAssertTrue(capturedURL?.absoluteString.contains(
            "/network-monitoring/v1/clients/aa%3Abb%3Acc%3Add%3Aee%3Aff"
        ) == true)
    }

    // MARK: - Whole lists

    func testAllClientsReachesBeyondFiveThousand() async throws {
        // A 13,000-client tenant with the client we want at the very end. The server honours
        // `limit`, so this only passes if the page cap leaves room for the whole list.
        MockURLProtocol.requestHandler = { request in
            guard let url = request.url, url.path == "/network-monitoring/v1/clients" else {
                return Self.jsonResponse(for: request, json: #"{"items":[],"next":null}"#)
            }
            let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
            let limit = items.first { $0.name == "limit" }?.value.flatMap(Int.init) ?? 100
            let page = items.first { $0.name == "next" }?.value.flatMap(Int.init) ?? 1
            let json = page * limit < 13_000
                ? #"{"items":[],"next":"\#(page + 1)"}"#
                : #"{"items":[\#(Self.clientJSON(mac: "aa:bb:cc:dd:ee:ff"))],"next":null}"#
            return Self.jsonResponse(for: request, json: json)
        }

        let clients = try await sut.fetchAllClients()

        XCTAssertEqual(clients.map(\.macAddress), ["aa:bb:cc:dd:ee:ff"])
    }

    // MARK: - 401 retry

    func testFetchSiteHealthRetriesAfter401() async throws {
        var callCount = 0
        MockURLProtocol.requestHandler = { request in
            callCount += 1
            if callCount == 1 {
                // First call returns 401 to trigger token refresh
                let r = HTTPURLResponse(url: request.url!, statusCode: 401,
                                        httpVersion: nil, headerFields: nil)!
                return (r, Data())
            } else if callCount == 2 {
                // Token refresh call
                let r = HTTPURLResponse(url: request.url!, statusCode: 200,
                                        httpVersion: nil, headerFields: nil)!
                let body = #"{"access_token":"new-tok","token_type":"Bearer","expires_in":7199}"#
                return (r, Data(body.utf8))
            } else {
                // Retry of original request
                let r = HTTPURLResponse(url: request.url!, statusCode: 200,
                                        httpVersion: nil, headerFields: nil)!
                let body = #"{"items":[{"id":"s1","siteName":"HQ","health":{"groups":[{"name":"Poor","value":0},{"name":"Fair","value":0},{"name":"Good","value":90}]},"devices":{"count":2},"clients":{"count":1},"alerts":{"totalCount":0,"groups":[]}}]}"#
                return (r, Data(body.utf8))
            }
        }

        let sites = try await sut.fetchSiteHealth()
        XCTAssertEqual(sites.count, 1)
        XCTAssertGreaterThanOrEqual(callCount, 3)
    }

    // MARK: - Alerts

    func testFetchAlertsAsksOnlyForUnclearedAlerts() async throws {
        let capture = RequestCapture()
        MockURLProtocol.requestHandler = { request in
            capture.record(request)
            return Self.jsonResponse(for: request, json: #"{"items":[],"next":null}"#)
        }
        _ = try await sut.fetchAlerts(limit: 100, next: nil)

        let url = try XCTUnwrap(capture.request?.url)
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems
        XCTAssertEqual(items?.first { $0.name == "filter" }?.value, "status in ('Active', 'Deferred')")
    }

    func testFetchAlertsCanBeLimitedToASite() async throws {
        let capture = RequestCapture()
        MockURLProtocol.requestHandler = { request in
            capture.record(request)
            return Self.jsonResponse(for: request, json: #"{"items":[],"next":null}"#)
        }
        _ = try await sut.fetchAlerts(limit: 100, next: nil, siteId: "42'x")

        let url = try XCTUnwrap(capture.request?.url)
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems
        XCTAssertEqual(items?.first { $0.name == "filter" }?.value,
                       "status in ('Active', 'Deferred') and siteId eq '42''x'")
    }

    func testCriticalAlertCountComesFromOpenAlerts() async throws {
        let capture = RequestCapture()
        MockURLProtocol.requestHandler = { request in
            capture.record(request)
            return Self.jsonResponse(for: request, json: #"{"classificationData":[{"name":"Info","count":16},{"name":"Critical","count":3}]}"#)
        }
        let count = try await sut.fetchCriticalAlertCount()
        XCTAssertEqual(count, 3)
        let url = try XCTUnwrap(capture.request?.url)
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems
        XCTAssertEqual(items?.first { $0.name == "filter" }?.value, "status in ('Active', 'Deferred')")
    }

    func testCriticalAlertCountIsZeroWhenCentralListsNone() async throws {
        MockURLProtocol.requestHandler = { request in
            Self.jsonResponse(for: request, json: #"{"classificationData":[{"name":"Info","count":16},{"name":"Major","count":10}]}"#)
        }
        let count = try await sut.fetchCriticalAlertCount()
        XCTAssertEqual(count, 0)
    }

    func testAlertReportGivesCountsWithoutDeviceNames() async {
        MockURLProtocol.requestHandler = { request in
            switch request.url?.path {
            case "/network-notifications/v1/alerts/classification":
                return Self.jsonResponse(for: request, json: #"{"classificationData":[{"name":"Cleared","count":3}]}"#)
            case "/network-notifications/v1/alerts":
                return Self.jsonResponse(for: request, json: #"{"total":1,"items":[{"severity":"Critical","status":"Cleared","createdAt":"T","summary":"OAK-AP-1 down","name":"SecretName"}]}"#)
            default:
                return Self.jsonResponse(for: request, json: #"{"items":[{"id":"42","siteName":"Oak","alerts":{"totalCount":3}}]}"#)
            }
        }
        let report = await sut.alertReport(siteId: "42")
        XCTAssertTrue(report.contains("Site, by status: Cleared 3"), report)
        XCTAssertTrue(report.contains("Critical Cleared T"), report)
        XCTAssertFalse(report.contains("OAK-AP-1") || report.contains("SecretName") || report.contains("valid-token"), report)
    }

    // MARK: - Asynchronous actions

    func testClearAlertAcceptsJSONResponse() async throws {
        let capture = RequestCapture()
        MockURLProtocol.requestHandler = { request in
            capture.record(request)
            let response = HTTPURLResponse(
                url: request.url!, statusCode: 202, httpVersion: nil, headerFields: nil
            )!
            return (response, Data())
        }

        try await sut.clearAlert(key: "22071893000:47765082406", reason: .resolved)

        guard let request = capture.request else {
            return XCTFail("Expected alert-clear request")
        }
        XCTAssertEqual(request.value(forHTTPHeaderField: "Accept"), "application/json")
    }

    func testClearReasonsMatchCentralsAcceptedValues() {
        let accepted: Set = ["Problem was resolved", "False Positive", "Alert is not important",
                             "Insufficient information for troubleshooting", "Other"]
        XCTAssertTrue(accepted.isSuperset(of: AlertClearReason.allCases.map(\.rawValue)))
    }

    func testClearAlertShowsCentralsReasonOn400() async {
        MockURLProtocol.respondWith(statusCode: 400, json: #"{"httpStatusCode":400,"message":"Bad key"}"#)
        await assertClearAlertFails(with: .actionFailed("Central refused this (400): Bad key"))
    }

    func testClearAlertThrowsWhenAcceptedActionFails() async {
        respondToClear(finalState: #"{"state":"FAILED","error":{"details":"Alert ID not found"}}"#)
        await assertClearAlertFails(
            with: .actionFailed("Central couldn't change this alert: Alert ID not found")
        )
    }

    func testClearAlertSucceedsWhenAcceptedActionSucceeds() async throws {
        respondToClear(finalState: #"{"state":"SUCCEEDED"}"#)
        try await sut.clearAlert(key: "k1", reason: .resolved)
    }

    func testClearAlertStopsPollingWhenActionStaysPending() async throws {
        sut.actionPollInterval = 0
        respondToClear(finalState: #"{"state":"PENDING"}"#)
        try await sut.clearAlert(key: "k1", reason: .resolved)
    }

    private func respondToClear(finalState: String) {
        MockURLProtocol.requestHandler = { request in
            let isClear = request.url?.path == "/network-notifications/v1/alerts/clear"
            return Self.jsonResponse(for: request, json: isClear ? #"{"taskId":"t1"}"# : finalState)
        }
    }

    private func assertClearAlertFails(with expected: APIError) async {
        do {
            try await sut.clearAlert(key: "k1", reason: .resolved)
            XCTFail("Expected throw")
        } catch {
            XCTAssertEqual(error as? APIError, expected)
        }
    }

    func testRebootAPAcceptsEmpty202Response() async throws {
        MockURLProtocol.respondWith(statusCode: 202)

        try await sut.rebootAP(serial: "AP00000001")
    }

    // MARK: - Port bounce

    func testBouncePortUsesPlatformPathAndPlainPort() async throws {
        let capture = RequestCapture()
        MockURLProtocol.requestHandler = { request in
            guard request.httpMethod == "POST" else {
                return Self.jsonResponse(for: request, json: #"{"status":"COMPLETED","output":{"ports":["1/1/4"],"results":[{"port":"1/1/4","status":"Bounced"}]}}"#)
            }
            capture.record(request)
            return Self.jsonResponse(for: request, json: #"{"location":"/x/async-operations/task-1"}"#)
        }

        let outcome = try await bounce(.power, model: "AS-2930F")

        XCTAssertEqual(outcome, .bounced)
        XCTAssertEqual(capture.request?.url?.path, "/network-troubleshooting/v1/aos-s/SW1/poeBounce")
    }

    func testBouncePortReportsPortFailureInsideACompletedJob() async throws {
        respondToBounce(result: #"{"status":"COMPLETED","output":{"results":[{"port":"1/1/4","status":"Failed.  Invalid port."}]}}"#)
        do {
            _ = try await bounce(.link, model: "6300M")
            XCTFail("Expected throw")
        } catch {
            XCTAssertEqual(error as? APIError,
                           .actionFailed("The switch didn't bounce port 1/1/4: Failed.  Invalid port."))
        }
    }

    func testPingRunsOnTheAccessPointAndReadsTheResult() async throws {
        sut.actionPollInterval = 0
        let capture = RequestCapture()
        MockURLProtocol.requestHandler = { request in
            guard request.httpMethod == "POST" else {
                return Self.jsonResponse(for: request, json: #"{"status":"COMPLETED","output":{"transmittedPacketsCount":"5","receivedPacketsCount":"5"}}"#)
            }
            capture.record(request)
            return Self.jsonResponse(for: request, json: #"{"location":"/x/async-operations/t1"}"#)
        }
        let ap = AccessPoint(serial: "AP1", name: "AP", model: "", status: .up, ipAddress: nil, macAddress: "",
                             firmware: nil, uptime: nil, site: nil, clientCount: nil)
        let result = try await sut.runTest(.ping, on: DeviceTestTarget(ap), input: "10.0.0.1")
        XCTAssertEqual(result?.verdict, .good)
        XCTAssertEqual(capture.request?.url?.path, "/network-troubleshooting/v1/aps/AP1/ping")
    }

    func testBouncePortIsUnconfirmedWhenItNeverFinishes() async throws {
        respondToBounce(result: #"{"status":"RUNNING","output":null}"#)
        let outcome = try await bounce(.link, model: "6300M")
        XCTAssertEqual(outcome, .unconfirmed)
    }

    private func respondToBounce(result: String) {
        MockURLProtocol.requestHandler = { request in
            let isStart = request.httpMethod == "POST"
            return Self.jsonResponse(for: request, json: isStart ? #"{"location":"/x/async-operations/t1"}"# : result)
        }
    }

    private func bounce(_ kind: PortBounceKind, model: String) async throws -> PortBounceOutcome {
        sut.actionPollInterval = 0
        let sw = CentralSwitch(serial: "SW1", name: "Core-1", model: model, status: .up,
                               ipAddress: nil, macAddress: nil, firmware: nil, uptime: nil,
                               site: "HQ", stackId: nil)
        return try await sut.bouncePort("1/1/4", kind: kind, on: try XCTUnwrap(PortBounceTarget(sw)))
    }

    // MARK: - CentralRegion

    func testCentralRegionAllContains14Regions() {
        XCTAssertEqual(CentralRegion.all.count, 14)
    }

    func testCentralRegionLabelsAreUnique() {
        let labels = CentralRegion.all.map(\.label)
        XCTAssertEqual(labels.count, Set(labels).count)
    }

    func testCentralRegionBaseURLsAreHTTPS() {
        for region in CentralRegion.all {
            XCTAssertEqual(region.baseURL.scheme, "https",
                           "\(region.label) should use HTTPS")
        }
    }

    func testCentralRegionDefaultIsUS1() {
        XCTAssertEqual(CentralRegion.defaultRegion.id, "us1")
    }

    private static func jsonResponse(for request: URLRequest, json: String) -> (HTTPURLResponse, Data) {
        let response = HTTPURLResponse(
            url: request.url!,
            statusCode: 200,
            httpVersion: nil,
            headerFields: ["Content-Type": "application/json"]
        )!
        return (response, Data(json.utf8))
    }

    private static func clientJSON(mac: String) -> String {
        #"{"macAddress":"\#(mac)","clientName":"Test Client","ipv4":"192.0.2.10","clientConnectionType":"WIRELESS","connectedDeviceSerial":"AP00000001","siteName":"HQ Campus","wlanName":"Corporate","vlanId":"10","port":"1/1/1","snr":30,"txDataRate":120.0,"rxDataRate":240.0,"connectedAt":"2026-09-13T12:00:00.000Z","role":"employee","clientManufacturer":"Example","clientFunction":"Laptop","clientVendor":"Example","clientOperatingSystem":"ExampleOS","clientTags":"managed","clientCategory":"computer","wirelessBand":"5GHz","wirelessChannel":36}"#
    }
}

private final class RequestCapture: @unchecked Sendable {
    private let lock = NSLock()
    private var capturedRequest: URLRequest?

    var request: URLRequest? {
        lock.lock()
        defer { lock.unlock() }
        return capturedRequest
    }

    func record(_ request: URLRequest) {
        lock.lock()
        capturedRequest = request
        lock.unlock()
    }
}
