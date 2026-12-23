import XCTest
@testable import ArubaCentral

@MainActor
final class PortFaceplateTests: XCTestCase {
    func testOddPortsSitAboveEvenOnes() {
        let plate = PortFaceplate((1...24).reversed().map { port("1/1/\($0)") })
        XCTAssertEqual(plate.sections.count, 1)
        XCTAssertEqual(plate.sections[0].blocks.map(names), [
            ["1", "3", "5", "7", "9", "11", "13", "15", "17", "19", "21", "23",
             "2", "4", "6", "8", "10", "12", "14", "16", "18", "20", "22", "24"],
        ])
    }

    func testShortBlockKeepsPortsPaired() {
        let plate = PortFaceplate((1...5).map { port("\($0)") })
        let gap = [String?](repeating: nil, count: 9)
        let expected: [String?] = ["1", "3", "5"] + gap + ["2", "4"]
        XCTAssertEqual(names(plate.sections[0].blocks[0]), expected)
    }

    func testFortyEightPortsWithUplinksMakeThreeBlocks() {
        let plate = PortFaceplate((1...52).map { port("1/1/\($0)") })
        XCTAssertEqual(plate.sections[0].blocks.map { $0.cells.compactMap(\.port).count }, [24, 24, 4])
        XCTAssertEqual(plate.ordered.map(\.portId).suffix(2), ["1/1/51", "1/1/52"])
    }

    func testStackMembersAreSeparateAndInOrder() {
        let plate = PortFaceplate(["10/1/1", "2/1/1", "1/1/1"].map { port($0) })
        XCTAssertEqual(plate.sections.map(\.prefix), ["1/1", "2/1", "10/1"])
    }

    func testOnlyRealPortsAreOnThePanel() {
        let plate = PortFaceplate(["A3", "1/1/49:1", "1/14", "lag1", "vlan10", "mgmt"].map { port($0) })
        XCTAssertEqual(plate.others.map(\.portId), ["lag1", "mgmt", "vlan10"])
        XCTAssertEqual(plate.sections.flatMap(\.blocks).flatMap(\.cells).compactMap(\.port).count, 3)
    }

    func testFindsAClientsPortHoweverItIsWritten() {
        let ports = ["SW1:1/1/4", "SW1:1/1/14"].map { port($0) }
        for text in ["1/1/14", "SW1:1/1/14", "OTHER:1/1/14"] {
            XCTAssertEqual(PortFaceplate.port(matching: text, in: ports)?.portId, "1/1/14", text)
        }
        XCTAssertNil(PortFaceplate.port(matching: "1/1/1", in: ports), "A partial match is the wrong port")
        XCTAssertNil(PortFaceplate.port(matching: nil, in: ports))
        XCTAssertNil(PortFaceplate.port(matching: "7", in: [port("A:7"), port("B:7")]), "Two switches have a port 7")
    }

    func testPortIdDropsSwitchSerial() {
        XCTAssertEqual(port("CN12345678:1/1/4").portId, "1/1/4")
        XCTAssertEqual(port("CN12345678:1/1/49:1").portId, "1/1/49:1")
        ["1/1/4", "24", "A3", "1/1/49:1", "CN12345678:"].forEach { XCTAssertEqual(port($0).portId, $0) }
        XCTAssertNotEqual(port("CN11111111:1").id, port("CN22222222:1").id)
    }

    func testSpeedReadsNaturally() {
        XCTAssertEqual(port("1", speed: 1_000_000_000).speedText, "1 Gbps")
        XCTAssertEqual(port("1", speed: 100_000_000).speedText, "100 Mbps")
        XCTAssertEqual(port("1", speed: 2_500).speedText, "2.5 Gbps")
        XCTAssertNil(port("1", speed: 0).speedText)
    }

    func testCentralsUplinksWarnBeforeABounce() throws {
        let sw = CentralSwitch(serial: "SW1", name: "Core", model: "Unlisted", status: .up, ipAddress: nil, macAddress: nil,
                               firmware: nil, uptime: nil, site: nil, stackId: nil)
        XCTAssertNil(PortBounceTarget(sw), "Neither the model nor Central says what it is")
        var vitals = SwitchVitals()
        vitals.switchType = "cx"
        vitals.uplinks = ["1/1/24"]
        let target = try XCTUnwrap(PortBounceTarget(sw, vitals: vitals))
        XCTAssertEqual(target.platform, .cx)
        XCTAssertNotNil(target.warning(for: port("SW1:1/1/24")))
        XCTAssertNil(target.warning(for: port("SW1:1/1/4")))
    }

    private func names(_ block: PortFaceplate.Block) -> [String?] {
        block.cells.map { $0.port.map { PortFaceplate.shortName($0.portId) } }
    }

    private func port(_ id: String, speed: Int? = nil) -> SwitchInterface {
        SwitchInterface(portId: id, status: .up, speed: speed, vlan: nil, neighbour: nil, txBytes: nil, rxBytes: nil)
    }
}
