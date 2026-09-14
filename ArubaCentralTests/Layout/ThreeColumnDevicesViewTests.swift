import XCTest
import SwiftUI
@testable import ArubaCentral

@MainActor
final class ThreeColumnDevicesViewTests: XCTestCase {

    private var mockClient: MockCentralAPIClient!

    override func setUp() {
        super.setUp()
        mockClient = MockCentralAPIClient()
    }

    override func tearDown() {
        mockClient = nil
        super.tearDown()
    }

    func test_init_doesNotCrash() {
        let sut = ThreeColumnDevicesView(apiClient: mockClient)
        XCTAssertNotNil(sut)
    }

    func test_selectedSiteName_startsNil() {
        let coordinator = ThreeColumnCoordinator()
        XCTAssertNil(coordinator.selectedSiteName)
    }

    func test_selectedDeviceSerial_startsNil() {
        let coordinator = ThreeColumnCoordinator()
        XCTAssertNil(coordinator.selectedDeviceSerial)
    }

    func test_selectedClient_startsNil() {
        let coordinator = ThreeColumnCoordinator()
        XCTAssertNil(coordinator.selectedClient)
    }

    func test_selectingDevice_clearsSelectedClient() {
        let coordinator = ThreeColumnCoordinator()
        coordinator.selectClient(makeClient())

        coordinator.selectDevice(serial: "AP1")

        XCTAssertEqual(coordinator.selectedDeviceSerial, "AP1")
        XCTAssertNil(coordinator.selectedClient)
    }

    private func makeClient() -> CentralClient {
        CentralClient(
            macAddress: "aa:bb:cc:dd:ee:ff",
            name: "Test Client",
            ipAddress: "192.0.2.1",
            connectionType: .wireless,
            associatedDeviceSerial: "AP1",
            site: "HQ",
            ssid: "Corp",
            vlan: nil,
            port: nil,
            signalStrength: nil,
            txDataRate: nil,
            rxDataRate: nil,
            connectedAt: nil
        )
    }
}
