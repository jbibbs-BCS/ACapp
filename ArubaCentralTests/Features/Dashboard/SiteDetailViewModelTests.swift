import XCTest
@testable import ArubaCentral

@MainActor
final class SiteDetailViewModelTests: XCTestCase {
    private var mockClient: MockCentralAPIClient!
    private var sut: SiteDetailViewModel!
    private let site = Site(id: "s1", name: "HQ", healthPct: 90, deviceCount: 3, clientCount: 50)

    override func setUp() {
        super.setUp()
        mockClient = MockCentralAPIClient()
        sut = SiteDetailViewModel(site: site, apiClient: mockClient)
    }

    func testLoadsOnlyThisSitesDevicesAndCountsThem() async {
        mockClient.apsResult = .success(.of([makeAP("AP1", .up), makeAP("AP2", .down), makeAP("AP3", .unknown),
                                              makeAP("AP4", .down, site: "Annex")]))
        mockClient.switchesResult = .success(.of([makeSW("M1", .up), makeSW("M2", .down)]))
        XCTAssertNil(sut.downCount, "Not zero before anything has loaded")

        await sut.load()

        XCTAssertNil(mockClient.lastSiteFilter, "Picked from the whole list, which is usually cached")
        XCTAssertEqual(sut.accessPoints.count, 3)
        XCTAssertEqual(sut.switches.count, 1, "The stack is one row")
        XCTAssertEqual(sut.downCount, 2)
        XCTAssertEqual(sut.upCount, 2)
        XCTAssertEqual(sut.down.map(\.name), ["AP2", "Stack"])
    }

    func testReadsEveryPage() async {
        mockClient.queuedAPsResults = [
            .success(PaginatedResponse(items: [makeAP("AP1", .up)], total: 2, next: "2")),
            .success(.of([makeAP("AP2", .up)])),
        ]
        await sut.load()
        XCTAssertEqual(sut.accessPoints.map(\.name), ["AP1", "AP2"])
    }

    func testFirstFailureShowsAndLaterOnesKeepTheDevices() async {
        mockClient.apsResult = .failure(.serverError(503))
        await sut.load()
        XCTAssertEqual(sut.devicesState.error, .serverError(503))

        mockClient.apsResult = .success(.of([makeAP("AP1", .up)]))
        await sut.load()
        mockClient.apsResult = .failure(.networkError)
        await sut.load()
        XCTAssertEqual(sut.accessPoints.count, 1)
    }

    func testRefreshRenewsTheHealthScore() async {
        mockClient.sitesResult = .success([
            Site(id: "other", name: "Other", healthPct: 5, deviceCount: 1, clientCount: 1),
            Site(id: "s1", name: "HQ", healthPct: 42, deviceCount: 3, clientCount: 60),
        ])
        await sut.refresh()
        XCTAssertEqual(sut.site.healthPct, 42)
    }

    private func makeAP(_ serial: String, _ status: DeviceStatus, site: String = "HQ") -> AccessPoint {
        AccessPoint(serial: serial, name: serial, model: "AP-635", status: status, ipAddress: nil,
                    macAddress: "", firmware: nil, uptime: nil, site: site, clientCount: 0)
    }

    private func makeSW(_ serial: String, _ status: DeviceStatus) -> CentralSwitch {
        CentralSwitch(serial: serial, name: "Stack", model: "6300M", status: status, ipAddress: nil,
                      macAddress: nil, firmware: nil, uptime: nil, site: "HQ", stackId: "S1")
    }
}
