import XCTest
@testable import ArubaCentral

@MainActor
final class NeighbourDestinationResolverTests: XCTestCase {
    private var apiClient: MockCentralAPIClient!

    override func setUp() {
        super.setUp()
        apiClient = MockCentralAPIClient()
    }

    func testInvalidNeighbourDoesNotResolve() async throws {
        let result = try await NeighbourDestinationResolver(apiClient: apiClient)
            .resolve(neighbour: "AP-Lobby")

        XCTAssertNil(result)
        XCTAssertEqual(apiClient.fetchClientDetailCallCount, 0)
    }

    func testClientMatchTakesPriority() async throws {
        let client = makeClient()
        apiClient.clientDetailResult = .success(client)

        let result = try await NeighbourDestinationResolver(apiClient: apiClient)
            .resolve(neighbour: client.macAddress, role: "Access Point")

        XCTAssertEqual(result, .client(client))
        XCTAssertEqual(apiClient.fetchAPsCallCount, 0)
    }

    func testAPMatchFollowsMissingClient() async throws {
        let ap = makeAP()
        apiClient.clientDetailResult = .failure(.serverError(404))
        apiClient.apsResult = .success(.of([ap]))

        let result = try await NeighbourDestinationResolver(apiClient: apiClient)
            .resolve(neighbour: ap.macAddress)

        XCTAssertEqual(result, .accessPoint(ap))
    }

    func testAPMatchesWhenNeighbourMACUsesAnotherFormat() async throws {
        let ap = makeAP()
        apiClient.clientDetailResult = .failure(.serverError(404))
        apiClient.apsResult = .success(.of([ap]))

        for neighbour in ["112233445566", "11-22-33-44-55-66", "1122.3344.5566"] {
            let result = try await NeighbourDestinationResolver(apiClient: apiClient)
                .resolve(neighbour: neighbour)
            XCTAssertEqual(result, .accessPoint(ap), "Expected a match for \(neighbour)")
        }
        XCTAssertEqual(apiClient.searchDevicesCallCount, 0, "Only the AP list should be read")
    }

    func testAPNameWithTwelveHexLettersIsNotTreatedAsMAC() async throws {
        let ap = makeAP(name: "AP-CAFE-FACADE-1")
        apiClient.apsResult = .success(.of([ap]))

        let result = try await NeighbourDestinationResolver(apiClient: apiClient)
            .resolve(neighbour: ap.name, role: "AP")

        XCTAssertEqual(result, .accessPoint(ap))
        XCTAssertEqual(apiClient.fetchClientDetailCallCount, 0)
    }

    func testAPLookupStopsAtPageCap() async throws {
        apiClient.apsResult = .success(PaginatedResponse(items: [], total: nil, next: "more"))

        let result = try await NeighbourDestinationResolver(apiClient: apiClient)
            .resolve(neighbour: "AP-Lobby", role: "AP")

        XCTAssertNil(result)
        XCTAssertEqual(apiClient.fetchAPsCallCount, 50)
    }

    func testUnknownMACDoesNotResolve() async throws {
        apiClient.clientDetailResult = .failure(.serverError(404))
        apiClient.apsResult = .success(.empty())

        let result = try await NeighbourDestinationResolver(apiClient: apiClient)
            .resolve(neighbour: "aa:bb:cc:dd:ee:ff")

        XCTAssertNil(result)
    }

    func testUniqueAccessPointNameResolvesToAccessPoint() async throws {
        let ap = makeAP()
        apiClient.apsResult = .success(.of([ap]))

        let result = try await NeighbourDestinationResolver(apiClient: apiClient)
            .resolve(neighbour: "ap-lOBBY", role: "Access Point")

        XCTAssertEqual(result, .accessPoint(ap))
    }

    func testDuplicateAccessPointNamesDoNotResolve() async throws {
        let first = makeAP(name: "AP-Lobby")
        let second = AccessPoint(serial: "AP2", name: "ap-lobby", model: "AP-635", status: .up,
                                 ipAddress: "192.0.2.3", macAddress: "22:33:44:55:66:77", firmware: nil,
                                 uptime: nil, site: "HQ", clientCount: 0)
        apiClient.apsResult = .success(.of([first, second]))

        let result = try await NeighbourDestinationResolver(apiClient: apiClient)
            .resolve(neighbour: "Ap-LoBbY", role: "Access Point")

        XCTAssertNil(result)
    }

    func testPartialAccessPointNameDoesNotResolve() async throws {
        apiClient.apsResult = .success(.of([makeAP()]))

        let result = try await NeighbourDestinationResolver(apiClient: apiClient)
            .resolve(neighbour: "AP", role: "Access Point")

        XCTAssertNil(result)
    }

    func testNonAccessPointRoleDoesNotSearch() async throws {
        let result = try await NeighbourDestinationResolver(apiClient: apiClient)
            .resolve(neighbour: "AP-Lobby", role: "Switch")

        XCTAssertNil(result)
        XCTAssertEqual(apiClient.fetchClientDetailCallCount, 0)
        XCTAssertEqual(apiClient.fetchAPsCallCount, 0)
    }

    func testCompactAccessPointRoleIsActionable() {
        XCTAssertTrue(
            NeighbourDestinationResolver.isActionable(
                neighbour: "AP-Lobby",
                role: "AP"
            )
        )
    }

    private func makeClient() -> CentralClient {
        CentralClient(macAddress: "aa:bb:cc:dd:ee:ff", name: "Laptop", ipAddress: "192.0.2.1",
                      connectionType: .wired, associatedDeviceSerial: "SW1", site: "HQ", ssid: nil,
                      vlan: 10, port: "1/1/1", signalStrength: nil, txDataRate: nil, rxDataRate: nil,
                      connectedAt: nil)
    }

    private func makeAP(name: String = "AP-Lobby") -> AccessPoint {
        AccessPoint(serial: "AP1", name: name, model: "AP-635", status: .up,
                    ipAddress: "192.0.2.2", macAddress: "11:22:33:44:55:66", firmware: nil,
                    uptime: nil, site: "HQ", clientCount: 0)
    }
}
