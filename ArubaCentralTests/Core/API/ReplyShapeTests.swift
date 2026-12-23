import XCTest
@testable import ArubaCentral

@MainActor
final class ReplyShapeTests: XCTestCase {
    func testDescribesWithoutRepeatingNames() {
        let reply: [String: Any] = ["keys": ["cpuUtilization"], "id": "SERIAL1", "message": "Device not found: SERIAL1",
                                    "samples": [["data": [27.5], "timestamp": 1_764_592_073_958]]]
        let text = ReplyShape.describe(reply)
        XCTAssertTrue(text.contains("cpuUtilization"), text)
        XCTAssertTrue(text.contains("27.5"), text)
        XCTAssertFalse(text.contains("SERIAL1"), text)
    }

    func testCountsPortsByMember() {
        XCTAssertEqual(ReplyShape.ports([["name": "1/1/1"], ["name": "1/1/2"], ["name": "2/1/1"]]), "1/1 x2, 2/1 x1")
    }
}
