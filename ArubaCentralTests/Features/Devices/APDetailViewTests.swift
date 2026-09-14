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
