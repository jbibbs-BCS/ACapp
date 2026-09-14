import XCTest
@testable import ArubaCentral

@MainActor
final class APDetailViewTests: XCTestCase {

    func test_init_acceptsClientSelectionHandler() {
        let view = APDetailView(
            ap: makeAP(),
            apiClient: MockCentralAPIClient(),
            onClientSelected: { _ in }
        )

        XCTAssertNotNil(view)
    }

    func test_init_retainsClientForDefaultClientNavigation() {
        let apiClient = MockCentralAPIClient()
        let view = APDetailView(ap: makeAP(), apiClient: apiClient)

        XCTAssertTrue(
            Mirror(reflecting: view).children.contains { $0.label == "apiClient" }
        )
    }

    private func makeAP() -> AccessPoint {
        AccessPoint(
            serial: "AP1",
            name: "AP-Lobby",
            model: "AP-635",
            status: .up,
            ipAddress: "192.0.2.10",
            macAddress: "aa:bb:cc:dd:ee:ff",
            firmware: "10.7.0",
            uptime: nil,
            site: "HQ",
            clientCount: 1
        )
    }
}
