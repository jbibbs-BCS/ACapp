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
            .resolve(neighbour: client.macAddress)

        XCTAssertEqual(result, .client(client))
        XCTAssertEqual(apiClient.searchDevicesCallCount, 0)
    }

    func testAPMatchFollowsMissingClient() async throws {
        let ap = makeAP()
        apiClient.clientDetailResult = .failure(.serverError(404))
        apiClient.searchDevicesResult = .success([.ap(ap)])

        let result = try await NeighbourDestinationResolver(apiClient: apiClient)
            .resolve(neighbour: ap.macAddress)

        XCTAssertEqual(result, .accessPoint(ap))
    }

    func testUnknownMACDoesNotResolve() async throws {
        apiClient.clientDetailResult = .failure(.serverError(404))
        apiClient.searchDevicesResult = .success([])

        let result = try await NeighbourDestinationResolver(apiClient: apiClient)
            .resolve(neighbour: "aa:bb:cc:dd:ee:ff")

        XCTAssertNil(result)
    }

    func testUniqueAccessPointNameResolvesToAccessPoint() async throws {
        let ap = makeAP()
        apiClient.searchDevicesResult = .success([.ap(ap)])

        let result = try await NeighbourDestinationResolver(apiClient: apiClient)
            .resolve(neighbour: ap.name, role: "Access Point")

        XCTAssertEqual(result, .accessPoint(ap))
    }

    func testPartialAccessPointNameDoesNotResolve() async throws {
        apiClient.searchDevicesResult = .success([.ap(makeAP())])

        let result = try await NeighbourDestinationResolver(apiClient: apiClient)
            .resolve(neighbour: "AP", role: "Access Point")

        XCTAssertNil(result)
    }

    func testNonAccessPointRoleDoesNotSearch() async throws {
        let result = try await NeighbourDestinationResolver(apiClient: apiClient)
            .resolve(neighbour: "AP-Lobby", role: "Switch")

        XCTAssertNil(result)
        XCTAssertEqual(apiClient.searchDevicesCallCount, 0)
    }

    private func makeClient() -> CentralClient {
        CentralClient(macAddress: "aa:bb:cc:dd:ee:ff", name: "Laptop", ipAddress: "192.0.2.1",
                      connectionType: .wired, associatedDeviceSerial: "SW1", site: "HQ", ssid: nil,
                      vlan: 10, port: "1/1/1", signalStrength: nil, txDataRate: nil, rxDataRate: nil,
                      connectedAt: nil)
    }

    private func makeAP() -> AccessPoint {
        AccessPoint(serial: "AP1", name: "AP-Lobby", model: "AP-635", status: .up,
                    ipAddress: "192.0.2.2", macAddress: "11:22:33:44:55:66", firmware: nil,
                    uptime: nil, site: "HQ", clientCount: 0)
    }
}
