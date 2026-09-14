import XCTest
@testable import ArubaCentral

@MainActor
final class ClientsViewTests: XCTestCase {

    func test_init_acceptsClientSelectionHandler() {
        let view = ClientsView(
            apiClient: MockCentralAPIClient(),
            onClientSelected: { _ in }
        )

        XCTAssertNotNil(view)
    }
}
