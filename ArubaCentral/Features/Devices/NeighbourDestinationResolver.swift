import Foundation

enum NeighbourDestination: Equatable {
    case client(CentralClient)
    case accessPoint(AccessPoint)
}

struct NeighbourDestinationResolver {
    // Same bound as the search paginators (A-4): never follow a `next` cursor forever.
    private static let maxAPPages = 50

    private let apiClient: CentralAPIClientProtocol

    init(apiClient: CentralAPIClientProtocol) {
        self.apiClient = apiClient
    }

    static func isActionable(neighbour: String, role: String?) -> Bool {
        ClientSearchMatcher.isCompleteMAC(neighbour) || isAccessPointRole(role)
    }

    func resolve(neighbour: String) async throws -> NeighbourDestination? {
        try await resolve(neighbour: neighbour, role: nil)
    }

    func resolve(neighbour: String, role: String?) async throws -> NeighbourDestination? {
        if ClientSearchMatcher.isCompleteMAC(neighbour) {
            return try await resolveMAC(neighbour: neighbour)
        }

        guard Self.isAccessPointRole(role) else { return nil }

        let trimmedNeighbour = neighbour.trimmingCharacters(in: .whitespacesAndNewlines)
        let accessPoints = try await fetchAllAccessPoints().filter {
            $0.name.trimmingCharacters(in: .whitespacesAndNewlines)
                .caseInsensitiveCompare(trimmedNeighbour) == .orderedSame
        }

        guard accessPoints.count == 1, let accessPoint = accessPoints.first else { return nil }
        return .accessPoint(accessPoint)
    }

    private func resolveMAC(neighbour: String) async throws -> NeighbourDestination? {
        let macAddress = ClientSearchMatcher.normalizedMAC(neighbour)

        do {
            return .client(try await apiClient.fetchClientDetail(macAddress: macAddress))
        } catch let error as APIError where error == .serverError(404) {
            guard let accessPoint = try await fetchAllAccessPoints().first(where: {
                ClientSearchMatcher.normalizedMAC($0.macAddress) == macAddress
            }) else {
                return nil
            }
            return .accessPoint(accessPoint)
        }
    }

    /// Reads only the AP list; a device search would also download every switch and client.
    private func fetchAllAccessPoints() async throws -> [AccessPoint] {
        var accessPoints: [AccessPoint] = []
        var cursor: String?
        var pages = 0
        repeat {
            try Task.checkCancellation()
            let page = try await apiClient.fetchAPs(site: nil, search: nil, limit: 1_000, next: cursor)
            accessPoints.append(contentsOf: page.items)
            cursor = page.hasMore ? page.next : nil
            pages += 1
        } while cursor != nil && pages < Self.maxAPPages
        return accessPoints
    }

    private static func isAccessPointRole(_ role: String?) -> Bool {
        let normalizedRole = role?
            .filter(\.isLetter)
            .lowercased()
        return normalizedRole == "accesspoint" || normalizedRole == "ap"
    }
}
