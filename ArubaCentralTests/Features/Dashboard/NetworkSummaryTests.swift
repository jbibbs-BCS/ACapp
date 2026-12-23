import XCTest
@testable import ArubaCentral

@MainActor
final class NetworkSummaryTests: XCTestCase {
    private let oak = Site(id: "1", name: "Oakridge High", healthPct: 46, deviceCount: 102, clientCount: 1_204,
                           alertCount: 3)
    private let cedar = Site(id: "2", name: "Cedar Middle", healthPct: 68, deviceCount: 71, clientCount: 600, alertCount: 1)
    private let elm = Site(id: "3", name: "Elm Primary", healthPct: 97, deviceCount: 40, clientCount: 300)

    func testWorstSiteLeadsAndTotalsAddUp() {
        let summary = NetworkSummary(sites: [elm, cedar, oak], downBySite: ["Oakridge High": 4, "Cedar Middle": 2, "Elm Primary": 1],
                                     criticalAlerts: 2)
        XCTAssertEqual(summary.needsAttention.map(\.site.name), ["Oakridge High", "Cedar Middle"])
        XCTAssertEqual(summary.healthy.map(\.site.name), ["Elm Primary"])
        XCTAssertEqual(summary.down, 7)
        XCTAssertEqual(summary.criticalAlerts, 2)
        XCTAssertEqual(summary.clients, 2_104)
        XCTAssertEqual(summary.headline, "2 of 3 sites need attention")
        XCTAssertEqual(summary.detail, "Oakridge High is worst, with 4 of the 7 devices that are down.")
        XCTAssertEqual(summary.needsAttention[0].detail, "4 devices down, 3 alerts")
        XCTAssertEqual(summary.needsAttention[1].detail, "2 devices down, 1 alert")
    }

    func testWordingWhenOneSiteHoldsEveryDownDevice() {
        XCTAssertEqual(NetworkSummary(sites: [oak, elm], downBySite: ["Oakridge High": 4]).detail,
                       "Oakridge High is worst, with all 4 of the devices that are down.")
        XCTAssertEqual(NetworkSummary(sites: [oak, elm], downBySite: ["Oakridge High": 1]).detail,
                       "Oakridge High is worst, with the only device that\u{2019}s down.")
        XCTAssertEqual(NetworkSummary(sites: [oak, elm], downBySite: [:]).headline, "1 of 2 sites needs attention")
    }

    func testPoorHealthWithNothingDownIsNotCalledDown() {
        XCTAssertEqual(NetworkSummary(sites: [oak, elm], downBySite: [:]).detail,
                       "Oakridge High has the lowest health, at 46%.")
    }

    func testHealthyNetwork() {
        let summary = NetworkSummary(sites: [elm], downBySite: [:])
        XCTAssertEqual(summary.headline, "Your site is healthy")
        XCTAssertEqual(summary.detail, "Every device is up.")
        XCTAssertEqual(summary.healthy[0].detail, "All devices up")
    }

    func testUnknownDeviceCountIsNotShownAsZero() {
        let summary = NetworkSummary(sites: [elm], downBySite: nil)
        XCTAssertNil(summary.down)
        XCTAssertNotEqual(summary.healthy[0].detail, "All devices up")
    }
}
