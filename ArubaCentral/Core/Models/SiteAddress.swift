import Foundation

struct SiteAddress: Codable, Equatable, Hashable {
    let address: String?
    let city: String?
    let state: String?
    let zipCode: String?
    let country: String?

    var street: String? { Self.clean(address) }

    /// The full address for looking up, or nil when there isn't enough to find one building.
    var searchText: String? {
        guard street != nil, Self.clean(city) != nil || Self.clean(zipCode) != nil else { return nil }
        return [address, city, state, zipCode, country].compactMap(Self.clean).joined(separator: ", ")
    }

    private nonisolated static func clean(_ text: String?) -> String? {
        guard let text = text?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
        return text
    }
}
