import Foundation

enum NeighbourDestination: Equatable {
    case client(CentralClient)
    case accessPoint(AccessPoint)
}

struct NeighbourDestinationResolver {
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
        let accessPoints = try await apiClient.searchDevices(query: neighbour).compactMap { result -> AccessPoint? in
            guard case .ap(let accessPoint) = result else { return nil }
            return accessPoint
        }.filter {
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
            let results = try await apiClient.searchDevices(query: macAddress)
            guard let accessPoint = results.compactMap({ result -> AccessPoint? in
                if case .ap(let accessPoint) = result { return accessPoint }
                return nil
            }).first(where: {
                ClientSearchMatcher.normalizedMAC($0.macAddress) == macAddress
            }) else {
                return nil
            }
            return .accessPoint(accessPoint)
        }
    }

    private static func isAccessPointRole(_ role: String?) -> Bool {
        let normalizedRole = role?
            .filter(\.isLetter)
            .lowercased()
        return normalizedRole == "accesspoint" || normalizedRole == "ap"
    }
}
