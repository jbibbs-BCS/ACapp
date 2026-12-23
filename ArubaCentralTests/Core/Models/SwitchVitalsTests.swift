import XCTest
@testable import ArubaCentral

@MainActor
final class SwitchVitalsTests: XCTestCase {
    func testReadsAStackAsOneSwitch() throws {
        let vitals = try decode("""
        {
            "health": "Poor", "healthReasons": {"poorReasons": ["DEVICE_OFFLINE"], "fairReasons": {}},
            "switchType": "pvos", "configStatus": "Synchronized", "lastConfigChange": 1707907296000,
            "lastRestartReason": null, "jNumber": "JL258A",
            "switchTrends": [
                {"cpuUtilization": 10, "memoryUtilization": "36", "systemTemperature": 41, "poeAvailable": 370, "poeConsumption": 100, "upLinkPorts": "1/8"},
                {"cpuUtilization": 25, "memoryUtilization": 30, "systemTemperature": 47, "poeAvailable": 370, "poeConsumption": 85, "upLinkPorts": "['2/8', '2/9']"}
            ]
        }
        """)
        XCTAssertEqual(vitals.reasons.map(SwitchVitals.plain), ["Device offline"])
        XCTAssertEqual(vitals.cpu, 25)
        XCTAssertEqual(vitals.memory, 36)
        XCTAssertEqual(vitals.temperature, 47)
        XCTAssertEqual(vitals.poePercent ?? 0, 25, accuracy: 0.01)
        XCTAssertEqual(vitals.uplinks, ["1/8", "2/8", "2/9"])
        XCTAssertEqual(vitals.lastConfigChange, Date(timeIntervalSince1970: 1_707_907_296))
        XCTAssertNil(vitals.lastRestartReason)
    }

    func testMissingAndSingleTrendsAreFine() throws {
        XCTAssertNil(try decode("{}").cpu)
        XCTAssertNil(try decode("{}").poePercent)
        XCTAssertEqual(try decode(#"{"switchTrends": {"cpuUtilization": 7}}"#).cpu, 7)
        XCTAssertNil(try decode(#"{"switchTrends": [{"poeAvailable": 0, "poeConsumption": 0}]}"#).poePercent)
    }

    private func decode(_ json: String) throws -> SwitchVitals {
        try JSONDecoder().decode(SwitchVitals.self, from: Data(json.utf8))
    }
}
