import XCTest
@testable import ArubaCentral

@MainActor
final class PortBounceTests: XCTestCase {
    private var mockClient: MockCentralAPIClient!

    override func setUp() {
        super.setUp()
        mockClient = MockCentralAPIClient()
    }

    func testPlatformComesFromTheModel() {
        XCTAssertEqual(SwitchPlatform(model: "AS-2930F"), .aosS)
        XCTAssertEqual(SwitchPlatform(model: "6300M"), .cx)
        XCTAssertEqual(SwitchPlatform(model: "CX 6200F 48-port"), .cx)
        XCTAssertEqual(SwitchPlatform(model: "Aruba 10000-48Y6C"), .cx)
        XCTAssertNil(SwitchPlatform(model: "Unknown"))
        XCTAssertNil(SwitchPlatform(model: "Other 1234"))
    }

    func testTargetUsesStackIdForStacks() {
        XCTAssertEqual(makeTarget(stackId: "STACK-1")?.deviceId, "STACK-1")
        XCTAssertEqual(makeTarget(stackId: nil)?.deviceId, "SW1")
        XCTAssertNil(makeTarget(stackId: nil, model: "Mystery"))
    }

    func testWarningsCoverUplinksAPsAndTrunks() {
        XCTAssertNotNil(makePort(role: "Core Switch").bounceWarning)
        XCTAssertNotNil(makePort(role: "Gateway").bounceWarning)
        XCTAssertNotNil(makePort(role: "Access Point").bounceWarning)
        XCTAssertNotNil(makePort(role: "ACCESS_POINT").bounceWarning)
        XCTAssertNotNil(makePort(role: "AP").bounceWarning)
        XCTAssertNotNil(makePort(role: nil, vlans: [10, 20]).bounceWarning)
        XCTAssertNil(makePort(role: nil, vlans: [10]).bounceWarning)
        XCTAssertNil(makePort(role: "Laptop").bounceWarning)
    }

    func testOrdinaryPortBouncesOnce() async throws {
        let sut = try makeViewModel(makePort(role: nil))
        await sut.bounce()
        await sut.bounce()
        XCTAssertEqual(sut.state, .finished(.bounced))
        XCTAssertEqual(mockClient.bounceCalls, ["1/1/4"])
    }

    func testRiskyPortNeedsItsNumberTyped() async throws {
        let sut = try makeViewModel(makePort(role: "Switch"))
        await sut.bounce()
        sut.typedPort = "1/1/5"
        await sut.bounce()
        XCTAssertEqual(mockClient.bounceCalls, [])

        sut.typedPort = " 1/1/4 "
        await sut.bounce()
        XCTAssertEqual(mockClient.bounceCalls, ["1/1/4"])
    }

    func testFailureShowsTheReason() async throws {
        mockClient.bounceResult = .failure(.actionFailed("Invalid port"))
        let sut = try makeViewModel(makePort(role: nil))
        await sut.bounce()
        XCTAssertEqual(sut.state, .failed("Invalid port"))
    }

    private func makeViewModel(_ port: SwitchInterface) throws -> PortBounceViewModel {
        PortBounceViewModel(port: port, kind: .link, target: try XCTUnwrap(makeTarget(stackId: nil)),
                            apiClient: mockClient)
    }

    private func makeTarget(stackId: String?, model: String = "6300M") -> PortBounceTarget? {
        PortBounceTarget(CentralSwitch(serial: "SW1", name: "Core-1", model: model, status: .up,
                                       ipAddress: nil, macAddress: nil, firmware: nil, uptime: nil,
                                       site: "HQ", stackId: stackId))
    }

    private func makePort(role: String?, vlans: [Int]? = nil) -> SwitchInterface {
        SwitchInterface(portId: "SW1:1/1/4", status: .up, speed: nil, vlan: 10, neighbour: nil,
                        neighbourRole: role, allowedVlanIds: vlans, txBytes: nil, rxBytes: nil)
    }
}
