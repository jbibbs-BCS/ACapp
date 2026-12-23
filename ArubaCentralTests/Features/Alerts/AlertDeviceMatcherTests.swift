import XCTest
@testable import ArubaCentral

@MainActor
final class AlertDeviceMatcherTests: XCTestCase {
    func testFindsWholeNamesOnly() {
        let aps = [ap("OAK-AP-1"), ap("OAK-AP-10"), ap("OAK-AP-1-Gym")]
        XCTAssertEqual(names("AP OAK-AP-10 is offline.", aps), ["OAK-AP-10"])
        XCTAssertEqual(names("Offline: OAK-AP-1.", aps), ["OAK-AP-1"])
        XCTAssertEqual(names("oak-ap-1-gym went down", aps), ["OAK-AP-1-Gym"])
        XCTAssertEqual(names("Nothing named here", aps), [])
    }

    func testLongerNameWins() {
        XCTAssertEqual(names("Gym Lobby lost power", [ap("Gym"), ap("Gym Lobby")]), ["Gym Lobby"])
    }

    func testDeferralUntilTomorrowMorning() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "America/Chicago"))
        let now = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 12, day: 22, hour: 22)))
        let end = AlertDeferral.tomorrow.end(from: now, calendar: calendar)
        XCTAssertEqual(end.timeIntervalSince(now), 9 * 3_600)
    }

    private func names(_ text: String, _ aps: [AccessPoint]) -> [String] {
        AlertDeviceMatcher.devices(in: text, accessPoints: aps, switches: []).map(\.displayName)
    }

    private func ap(_ name: String) -> AccessPoint {
        AccessPoint(serial: "SN \(name.count)", name: name, model: "AP-635", status: .up, ipAddress: nil,
                    macAddress: "", firmware: nil, uptime: nil, site: "HQ", clientCount: nil)
    }
}
