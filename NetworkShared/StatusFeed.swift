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
        let alerts: AlertReply = try await get("/network-notifications/v1/alerts/classification",
                                               ["type": "severity", "filter": "status in ('Active', 'Deferred')"])
        let accessPoints = try await downBySite("/network-monitoring/v1/aps")
        let switches = try await downBySite("/network-monitoring/v1/switches")
        let shown = sites.items.filter { !StatusSnapshot.hiddenSites.contains($0.siteName.lowercased()) }
        let lines = shown.map { site in
            StatusSnapshot.SiteLine(name: site.siteName,
                                    healthPct: site.health?.groups.first { $0.name == "Good" }?.value ?? 0,
                                    down: accessPoints[site.siteName, default: 0] + switches[site.siteName, default: 0])
        }
        let critical = alerts.classificationData.first { $0.name.caseInsensitiveCompare("Critical") == .orderedSame }
        return StatusSnapshot(date: now(), sites: lines, clients: shown.reduce(0) { $0 + ($1.clients?.count ?? 0) },
                              critical: critical?.count ?? 0)
    }

    /// Offline devices for each site. Every page is read, up to a limit no real network reaches.
    private func downBySite(_ path: String) async throws -> [String: Int] {
        var counts: [String: Int] = [:]
        var next: String?
        for _ in 0..<20 {
            var query = ["limit": "1000"]
            if let next { query["next"] = next }
            let page: DeviceReply = try await get(path, query)
            for device in page.items where ["DOWN", "OFFLINE"].contains(device.status?.uppercased() ?? "") {
                if let site = device.siteName { counts[site, default: 0] += 1 }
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
