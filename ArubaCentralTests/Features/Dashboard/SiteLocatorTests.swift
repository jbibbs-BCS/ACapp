import CoreLocation
import XCTest
@testable import ArubaCentral

@MainActor
final class SiteLocatorTests: XCTestCase {
    private var defaults: UserDefaults!
    private var asked: [String] = []

    override func setUp() {
        super.setUp()
        defaults = UserDefaults(suiteName: "SiteLocatorTests")
        defaults.removePersistentDomain(forName: "SiteLocatorTests")
        asked = []
    }

    func testEachAddressIsLookedUpOnceAndRemembered() async {
        let site = makeSite("1", street: "10 Main St")
        let first = makeLocator()
        await first.locate([site])
        await first.locate([site])
        XCTAssertEqual(first.coordinate(for: site)?.latitude, 35)

        let second = makeLocator()
        await second.locate([site])
        XCTAssertEqual(second.coordinate(for: site)?.latitude, 35)
        XCTAssertEqual(asked, ["10 Main St, Bartlett, TN, 38134, US"])
    }

    func testChangedAddressIsLookedUpAgain() async {
        let sut = makeLocator()
        await sut.locate([makeSite("1", street: "10 Main St")])
        let moved = makeSite("1", street: "20 Oak Ave")
        XCTAssertNil(sut.coordinate(for: moved), "The old place must not be shown for a new address")
        await sut.locate([moved])
        XCTAssertEqual(asked.count, 2)
    }

    func testSitesWithoutAUsableAddressAreSkipped() async {
        let sut = makeLocator()
        await sut.locate([makeSite("1", street: "  "), Site(id: "2", name: "B", healthPct: 90, deviceCount: 1, clientCount: 1)])
        XCTAssertTrue(asked.isEmpty)
    }

    func testAnErrorStopsTheRunButNotTheNextOne() async {
        var isOffline = true
        let sut = SiteLocator(defaults: defaults) { _ in
            if isOffline { throw URLError(.notConnectedToInternet) }
            return CLLocationCoordinate2D(latitude: 1, longitude: 2)
        }
        let site = makeSite("1", street: "10 Main St")
        await sut.locate([site])
        XCTAssertNil(sut.coordinate(for: site))
        isOffline = false
        await sut.locate([site])
        XCTAssertNotNil(sut.coordinate(for: site))
    }

    func testRegionHoldsEverySite() throws {
        let sites = [(35.0, -90.0), (35.4, -89.6)].enumerated().map { index, point in
            LocatedSite(entry: .init(site: makeSite("\(index)", street: "x"), down: 0),
                        coordinate: .init(latitude: point.0, longitude: point.1))
        }
        let region = try XCTUnwrap(LocatedSite.region(for: sites))
        XCTAssertEqual(region.center.latitude, 35.2, accuracy: 0.001)
        XCTAssertGreaterThan(region.span.latitudeDelta, 0.4)
        XCTAssertNil(LocatedSite.region(for: []))
    }

    private func makeLocator() -> SiteLocator {
        SiteLocator(defaults: defaults) { [weak self] address in
            await self?.record(address)
            return CLLocationCoordinate2D(latitude: 35, longitude: -90)
        }
    }

    private func record(_ address: String) { asked.append(address) }

    private func makeSite(_ id: String, street: String) -> Site {
        Site(id: id, name: "Site \(id)", healthPct: 90, deviceCount: 1, clientCount: 1,
             address: SiteAddress(address: street, city: "Bartlett", state: "TN", zipCode: "38134", country: "US"))
    }
}
