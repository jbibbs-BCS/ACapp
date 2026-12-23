import Combine
import CoreLocation
import MapKit

/// Finds where each site is from its street address in Central. Every address is looked up once with
/// Apple Maps and then remembered on this device.
@MainActor
final class SiteLocator: ObservableObject {
    struct Place: Codable, Equatable {
        let searchText: String
        let latitude: Double
        let longitude: Double

        var coordinate: CLLocationCoordinate2D { .init(latitude: latitude, longitude: longitude) }
    }

    /// Used by every screen, so each address is looked up and saved in one place.
    static let shared = SiteLocator()

    typealias Lookup = (String) async throws -> CLLocationCoordinate2D?

    /// Keyed by site ID.
    @Published private(set) var places: [String: Place]

    private static let storageKey = "sitePlaces"
    private let defaults: UserDefaults
    private let lookup: Lookup
    private var failed: Set<String> = []

    init(defaults: UserDefaults = .standard, lookup: @escaping Lookup = SiteLocator.appleMaps) {
        self.defaults = defaults
        self.lookup = lookup
        places = defaults.data(forKey: Self.storageKey)
            .flatMap { try? JSONDecoder().decode([String: Place].self, from: $0) } ?? [:]
    }

    func coordinate(for site: Site) -> CLLocationCoordinate2D? {
        guard let place = places[site.id], place.searchText == site.address?.searchText else { return nil }
        return place.coordinate
    }

    /// Looks up new or changed addresses one at a time, as Apple limits how fast they may be asked for.
    func locate(_ sites: [Site]) async {
        for site in sites where coordinate(for: site) == nil {
            guard !Task.isCancelled else { return }
            guard let searchText = site.address?.searchText, !failed.contains(searchText) else { continue }
            do {
                guard let found = try await lookup(searchText) else {
                    failed.insert(searchText)
                    continue
                }
                places[site.id] = Place(searchText: searchText, latitude: found.latitude, longitude: found.longitude)
                defaults.set(try? JSONEncoder().encode(places), forKey: Self.storageKey)
            } catch {
                // Offline or rate limited: try again next time the Overview appears.
                return
            }
        }
    }

    nonisolated static func appleMaps(_ address: String) async throws -> CLLocationCoordinate2D? {
        guard let request = MKGeocodingRequest(addressString: address) else { return nil }
        do {
            return try await request.mapItems.first?.location.coordinate
        } catch let error as MKError where error.code == .placemarkNotFound {
            return nil
        }
    }
}
