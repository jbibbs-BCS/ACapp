import XCTest
@testable import ArubaCentral

@MainActor
final class StatusFeedTests: XCTestCase {
    private let keychain = KeychainManager()

    override func setUp() {
        super.setUp()
        KeychainManager.Key.allCases.forEach { keychain.delete(for: $0) }
        try! keychain.save("valid-token", for: .accessToken)
        try! keychain.save(String(Date().timeIntervalSince1970 + 3600), for: .tokenExpiry)
    }

    override func tearDown() {
        KeychainManager.Key.allCases.forEach { keychain.delete(for: $0) }
        MockURLProtocol.requestHandler = nil
        super.tearDown()
    }

    func testCountsDownDevicesAndRanksSites() async throws {
        MockURLProtocol.requestHandler = { request in
            let json: String
            switch request.url?.path {
            case "/network-monitoring/v1/sites-health":
                json = #"{"items":[{"id":"1","siteName":"Oak","health":{"groups":[{"name":"Good","value":46}]},"clients":{"count":10}},{"id":"2","siteName":"Elm","health":{"groups":[{"name":"Good","value":97}]},"clients":{"count":5}},{"id":"3","siteName":"Test Equipment","health":{"groups":[{"name":"Good","value":1}]}}]}"#
            case "/network-notifications/v1/alerts/classification":
                // One of the three critical alerts is at the hidden site.
                let count = request.url?.query?.contains("siteId") == true ? 1 : 3
                json = #"{"classificationData":[{"name":"Critical","count":\#(count)},{"name":"Info","count":9}]}"#
            case "/network-monitoring/v1/aps":
                json = #"{"items":[{"status":"OFFLINE","siteName":"Oak"},{"status":"ONLINE","siteName":"Oak"},{"status":"OFFLINE","siteName":"Test Equipment"}],"next":null}"#
            default:
                json = #"{"items":[{"status":"Down","siteName":"Elm"}],"next":null}"#
            }
            return (HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!, Data(json.utf8))
        }
        let feed = StatusFeed(baseURL: CentralRegion.defaultRegion.baseURL, session: MockURLProtocol.makeSession())
        let snapshot = try await feed.fetch()
        XCTAssertEqual(snapshot.siteCount, 2)
        XCTAssertEqual(snapshot.down, 2, "The hidden site doesn't count")
        XCTAssertEqual(snapshot.critical, 2)
        XCTAssertEqual(snapshot.clients, 15)
        XCTAssertEqual(snapshot.accessPoints, .init(up: 1, down: 1, total: 2))
        XCTAssertEqual(snapshot.switches, .init(up: 0, down: 1, total: 1))
        XCTAssertEqual(snapshot.worst.map(\.name), ["Oak", "Elm"], "Elm is healthy but has a switch down")
        XCTAssertEqual(snapshot.worst.map(\.downText), ["1 AP down", "1 switch down"])
    }

    func testAnyFailedCallMeansNoSnapshot() async {
        MockURLProtocol.respondWith(statusCode: 500, json: "{}")
        let feed = StatusFeed(baseURL: CentralRegion.defaultRegion.baseURL, session: MockURLProtocol.makeSession())
        do {
            _ = try await feed.fetch()
            XCTFail("Expected throw")
        } catch { XCTAssertEqual(error as? APIError, .serverError(500)) }
    }

    func testItemsCanBeReadBackAfterSharing() throws {
        keychain.shareExistingItems()
        XCTAssertEqual(try keychain.retrieve(for: .accessToken), "valid-token")
    }
}
