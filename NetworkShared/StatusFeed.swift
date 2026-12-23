import Foundation

/// Asks Central just enough for the widget: usually four calls. Read-only.
@MainActor
final class StatusFeed {
    private let auth: AuthTokenManager
    private let session: URLSession
    private let baseURL: URL
    private let now: () -> Date

    init(baseURL: URL, session: URLSession = .shared, auth: AuthTokenManager? = nil, now: @escaping () -> Date = Date.init) {
        self.baseURL = baseURL
        self.session = session
        self.auth = auth ?? AuthTokenManager(session: session)
        self.now = now
    }

    func fetch() async throws -> StatusSnapshot {
        let sites: SiteReply = try await get("/network-monitoring/v1/sites-health", ["limit": "1000", "offset": "0"])
        var critical = try await criticalAlerts(atSite: nil)
        for site in sites.items where HiddenSites.contains(site.siteName) {
            if let id = site.id { critical -= try await criticalAlerts(atSite: id) }
        }
        let accessPoints = try await tallies("/network-monitoring/v1/aps")
        let switches = try await tallies("/network-monitoring/v1/switches")
        let shown = sites.items.filter { !HiddenSites.contains($0.siteName) }
        let lines = shown.map { site in
            StatusSnapshot.SiteLine(name: site.siteName,
                                    healthPct: site.health?.groups.first { $0.name == "Good" }?.value ?? 0,
                                    accessPoints: accessPoints[site.siteName] ?? .init(),
                                    switches: switches[site.siteName] ?? .init())
        }
        return StatusSnapshot(date: now(), sites: lines, clients: shown.reduce(0) { $0 + ($1.clients?.count ?? 0) },
                              critical: max(0, critical))
    }

    private func criticalAlerts(atSite siteId: String?) async throws -> Int {
        var filter = "status in ('Active', 'Deferred')"
        if let siteId { filter += " and siteId eq '\(siteId.replacingOccurrences(of: "'", with: "''"))'" }
        let reply: AlertReply = try await get("/network-notifications/v1/alerts/classification",
                                              ["type": "severity", "filter": filter])
        return reply.classificationData.first { $0.name.caseInsensitiveCompare("Critical") == .orderedSame }?.count ?? 0
    }

    /// Devices up and down at each site. Every page is read, up to a limit no real network reaches.
    private func tallies(_ path: String) async throws -> [String: StatusSnapshot.Tally] {
        var counts: [String: StatusSnapshot.Tally] = [:]
        var next: String?
        for _ in 0..<20 {
            var query = ["limit": "1000"]
            if let next { query["next"] = next }
            let page: DeviceReply = try await get(path, query)
            for device in page.items {
                guard let site = device.siteName else { continue }
                let status = device.status?.uppercased() ?? ""
                counts[site, default: .init()].add(isUp: ["UP", "ONLINE"].contains(status),
                                                   isDown: ["DOWN", "OFFLINE"].contains(status))
            }
            next = page.next
            if next == nil { break }
        }
        return counts
    }

    private func get<T: Decodable>(_ path: String, _ query: [String: String]) async throws -> T {
        guard var parts = URLComponents(url: baseURL.appending(path: path), resolvingAgainstBaseURL: false) else {
            throw APIError.invalidRequest
        }
        parts.queryItems = query.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        guard let url = parts.url else { throw APIError.invalidRequest }

        var token = try await auth.validToken()
        for attempt in 0..<2 {
            var request = URLRequest(url: url)
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            let (data, response) = try await session.data(for: request)
            let code = (response as? HTTPURLResponse)?.statusCode ?? 0
            if code == 200 { return try JSONDecoder().decode(T.self, from: data) }
            guard code == 401, attempt == 0 else { throw code == 429 ? APIError.rateLimited : APIError.serverError(code) }
            token = try await auth.fetchNewToken()
        }
        throw APIError.sessionExpired
    }
}

private struct SiteReply: Decodable {
    struct Group: Decodable {
        let name: String
        let value: Int
    }
    struct Health: Decodable { let groups: [Group] }
    struct Count: Decodable { let count: Int }
    struct Item: Decodable {
        let id: String?
        let siteName: String
        let health: Health?
        let clients: Count?
    }
    let items: [Item]
}

private struct AlertReply: Decodable {
    struct Group: Decodable {
        let name: String
        let count: Int
    }
    let classificationData: [Group]
}

private struct DeviceReply: Decodable {
    struct Item: Decodable {
        let status: String?
        let siteName: String?
    }
    let items: [Item]
    let next: String?
}
