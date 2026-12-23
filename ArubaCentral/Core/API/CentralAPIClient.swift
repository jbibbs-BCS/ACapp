@preconcurrency import Foundation
import Combine

@MainActor
final class CentralAPIClient: ObservableObject, CentralAPIClientProtocol {
    private let authManager: AuthTokenManager
    private let session: URLSession
    private let decoder: JSONDecoder

    @Published var baseURL: URL

    /// One second, as every pause in this class counts it. Tests set it to zero.
    var actionPollInterval: UInt64 = 1_000_000_000

    /// Central allows 10 calls a second for the whole account. Half is left for everyone else.
    var maxCallsPerSecond = 5

    /// When the oldest saved answer now on screen was fetched. Nil once Central answers again.
    @Published private(set) var savedCopyDate: Date?
    /// Nil keeps nothing on disk.
    private let offline: OfflineStore?
    private let usage: APIUsage
    private let now: () -> Date
    private var recentCalls: [Date] = []
    private var replies: [URL: Reply] = [:]
    private var inFlight: [URL: Task<Data, Error>] = [:]

    private struct Reply {
        let data: Data
        let date: Date
    }

    /// How long an answer may be reused, in seconds. Pulling to refresh always asks again.
    private enum MaxAge {
        static let status: TimeInterval = 60
        static let lists: TimeInterval = 120
        static let vlans: TimeInterval = 300
    }

    init(authManager: AuthTokenManager,
         session: URLSession = .shared,
         baseURL: URL? = nil,
         usage: APIUsage? = nil,
         offline: OfflineStore? = nil,
         now: @escaping () -> Date = Date.init) {
        self.usage = usage ?? .shared
        self.offline = offline
        self.now = now
        self.authManager = authManager
        self.session = session
        self.baseURL = baseURL ?? CentralRegion.defaultRegion.baseURL
        self.decoder = {
            let d = JSONDecoder()
            d.dateDecodingStrategy = .secondsSince1970
            return d
        }()
    }

    // MARK: - Settings

    func updateBaseURL(_ url: URL) {
        // Defense-in-depth (N-2): only accept a base URL from the region allowlist, so no
        // attacker-influenced value could ever aim the client (and its Bearer token) elsewhere.
        guard CentralRegion.all.contains(where: { $0.baseURL == url }) else { return }
        baseURL = url
        forgetEverything()
    }

    func forgetEverything() {
        expireCache(containing: nil)
        offline?.removeAll()
        savedCopyDate = nil
    }

    func expireCache(containing fragment: String?) {
        guard let fragment else {
            replies = [:]
            inFlight = [:]
            return
        }
        replies = replies.filter { !$0.key.absoluteString.contains(fragment) }
        inFlight = inFlight.filter { !$0.key.absoluteString.contains(fragment) }
    }

    // MARK: - Private helpers

    // Interpolated path segments (serials, etc.) must be percent-encoded via `pathSegment`
    // at the call site so they can't smuggle path/query separators (A-2). The `path` passed
    // here is treated as already-safe literal structure plus pre-encoded segments.
    private static let pathSegmentAllowed = CharacterSet(charactersIn:
        "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")

    // Hard cap on search pagination (A-4). Prevents a hostile or looping `next` cursor from
    // driving an unbounded fetch / memory-exhaustion DoS. Pages are large because at 100 each
    // the cap silently cut a big tenant off at 5,000 clients.
    private static let maxSearchPages = 50
    private static let fullListPageSize = 1_000

    /// Percent-encode one variable path segment; reject empty. (A-2)
    private func pathSegment(_ raw: String) throws -> String {
        guard let enc = raw.addingPercentEncoding(withAllowedCharacters: Self.pathSegmentAllowed),
              !enc.isEmpty else { throw APIError.invalidRequest }
        return enc
    }

    /// OData string-literal escaping: a single quote is doubled. (A-3)
    private func odataEscaped(_ s: String) -> String {
        s.replacingOccurrences(of: "'", with: "''")
    }

    private func buildRequest(path: String, queryItems: [URLQueryItem] = []) async throws -> URLRequest {
        let base = baseURL.absoluteString.hasSuffix("/")
            ? String(baseURL.absoluteString.dropLast())
            : baseURL.absoluteString
        let normalizedPath = path.hasPrefix("/") ? path : "/" + path
        // Guarded construction (A-1): throw rather than trap on a malformed URL.
        guard var components = URLComponents(string: base + normalizedPath) else {
            throw APIError.invalidRequest
        }
        if !queryItems.isEmpty { components.queryItems = queryItems }
        guard let url = components.url else { throw APIError.invalidRequest }
        return URLRequest(url: url)
    }

    /// Every call to Central goes through here: counted, and paced so this app can't use up the
    /// account's calls per second.
    private func send(_ unsigned: URLRequest) async throws -> (data: Data, http: HTTPURLResponse) {
        var request = unsigned
        // Signed here rather than when built, so a reused or saved answer needs no sign-in.
        if request.value(forHTTPHeaderField: "Authorization") == nil {
            let token = try await authManager.validToken()
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        while recentCalls.count >= maxCallsPerSecond {
            let wait = 1 - now().timeIntervalSince(recentCalls[0])
            guard wait > 0, wait <= 1 else {      // over 1 means the clock was set back
                recentCalls.removeFirst()
                continue
            }
            try await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000))
        }
        recentCalls.append(now())
        usage.recordCall(to: request.url?.path ?? "")
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw APIError.networkError }
        usage.read(http)
        if savedCopyDate != nil { savedCopyDate = nil }
        return (data, http)
    }

    /// `maxAge` lets a recent answer to the same question be reused, and lets two pages asking at
    /// once share one call. Zero always asks. `keepsCopy` saves the answer for use without a connection.
    private func perform<T: Decodable>(_ request: URLRequest, maxAge: TimeInterval = 0,
                                       keepsCopy: Bool = false) async throws -> T {
        guard maxAge > 0, let url = request.url else { return try decode(try await load(request)) }
        if let reply = replies[url], now().timeIntervalSince(reply.date) < maxAge {
            usage.recordSaved()
            return try decode(reply.data)
        }
        if let running = inFlight[url] {
            usage.recordSaved()
            do {
                return try decode(try await running.value)
            } catch {
                return try savedAnswer(for: url, allowed: keepsCopy, after: error)
            }
        }
        // Its own task, so leaving the page doesn't throw away an answer already on its way.
        let task = Task { try await load(request) }
        inFlight[url] = task
        let data: Data
        do {
            data = try await task.value
        } catch {
            if inFlight[url] == task { inFlight[url] = nil }
            return try savedAnswer(for: url, allowed: keepsCopy, after: error)
        }
        let value: T
        do {
            value = try decode(data)
        } catch {
            if inFlight[url] == task { inFlight[url] = nil }
            throw error
        }
        // Not kept if a refresh came while it was on its way.
        if inFlight[url] == task {
            inFlight[url] = nil
            replies = replies.filter { now().timeIntervalSince($0.value.date) < MaxAge.vlans }
            replies[url] = Reply(data: data, date: now())
            if keepsCopy { offline?.save(data, for: url) }
        }
        return value
    }

    /// The copy on disk if there was no connection. Any other failure is passed on, so that old
    /// data never hides a refusal.
    private func savedAnswer<T: Decodable>(for url: URL, allowed: Bool, after error: Error) throws -> T {
        guard allowed, (error as? APIError) == .networkError, let copy = offline?.copy(for: url),
              let value: T = try? decode(copy.data) else { throw error }
        savedCopyDate = min(savedCopyDate ?? copy.date, copy.date)
        return value
    }

    private func decode<T: Decodable>(_ data: Data) throws -> T {
        do { return try decoder.decode(T.self, from: data) }
        catch { throw APIError.decodingError }
    }

    /// Asks, signing in again after a 401 and waiting once after a 429.
    private func load(_ request: URLRequest) async throws -> Data {
        do {
            var (data, http) = try await send(request)
            if http.statusCode == 429, usage.remaining != 0 {
                let asked = http.value(forHTTPHeaderField: "Retry-After").flatMap(UInt64.init) ?? 2
                try await Task.sleep(nanoseconds: min(max(asked, 1), 10) * actionPollInterval)
                (data, http) = try await send(request)
            }
            switch http.statusCode {
            case 200...299:
                logAlertListIdentifiers(request: request, data: data)
                return data
            case 401: return try await retryAfterRefresh(request)
            case 403: throw APIError.forbidden
            case 429: throw APIError.rateLimited
            default:  throw APIError.serverError(http.statusCode)
            }
        } catch let error as APIError {
            throw error
        } catch is KeychainError {
            throw APIError.unauthorized
        } catch {
            throw APIError.networkError
        }
    }

    private func retryAfterRefresh(_ original: URLRequest) async throws -> Data {
        try await authManager.fetchNewToken()
        let newToken = try await authManager.validToken()
        var retried = original
        retried.setValue("Bearer \(newToken)", forHTTPHeaderField: "Authorization")
        let (data, http) = try await send(retried)
        guard (200...299).contains(http.statusCode) else { throw APIError.sessionExpired }
        return data
    }

    private func performVoid(_ request: URLRequest) async throws {
        _ = try await performAction(request)
    }

    /// Sends an action and returns its response body, which may be empty.
    private func performAction(_ request: URLRequest) async throws -> Data {
        do {
            let (data, http) = try await send(request)
            switch http.statusCode {
            case 200...299:
                return data
            case 401:
                return try await retryAfterRefresh(request)
            case 403:
                throw APIError.forbidden
            case 429:
                throw APIError.rateLimited
            default:
                logAlertClearFailure(request: request, response: http, data: data)
                if (400...499).contains(http.statusCode),
                   let message = (try? decoder.decode(ErrorBody.self, from: data))?.message,
                   !message.isEmpty {
                    throw APIError.actionFailed("Central refused this (\(http.statusCode)): \(message)")
                }
                throw APIError.serverError(http.statusCode)
            }
        } catch let error as APIError {
            throw error
        } catch is KeychainError {
            throw APIError.unauthorized
        } catch {
            throw APIError.networkError
        }
    }

    private func logAlertClearFailure(
        request: URLRequest,
        response: HTTPURLResponse,
        data: Data
    ) {
        #if DEBUG
        guard request.url?.path == "/network-notifications/v1/alerts/clear",
              let message = String(data: data, encoding: .utf8),
              !message.isEmpty else { return }
        print("Aruba Central alert-clear failure (HTTP \(response.statusCode)): \(message)")
        #endif
    }

    private func logAlertClearRequest(_ request: URLRequest) {
        #if DEBUG
        guard request.url?.path == "/network-notifications/v1/alerts/clear",
              let body = request.httpBody,
              let payload = String(data: body, encoding: .utf8)
        else {
            return
        }

        print("Aruba Central alert-clear request: \(payload)")
        #endif
    }

    private func logAlertListIdentifiers(request: URLRequest, data: Data) {
        #if DEBUG
        guard request.url?.path == "/network-notifications/v1/alerts",
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let items = object["items"] as? [[String: Any]]
        else {
            return
        }

        let identifiers = items.prefix(5).map { item in
            ["id": item["id"], "key": item["key"], "alertId": item["alertId"]]
        }
        print("Aruba Central alert identifiers: \(identifiers)")
        #endif
    }

    private func postRequest(path: String, body: some Encodable) async throws -> URLRequest {
        var request = try await buildRequest(path: path)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.httpBody = try JSONEncoder().encode(body)
        return request
    }

    // MARK: - Private API response wrappers
    // The New Central API wraps list results in resource-specific keys.
    // These types handle the wire format; callers receive PaginatedResponse<T>.

    private struct SiteHealthListResponse: Decodable {
        let items: [Site]
        let next: String?
    }

    private struct APListResponse: Decodable {
        let items: [AccessPoint]
        let next: String?
    }

    private struct SwitchListResponse: Decodable {
        let items: [CentralSwitch]
        let next: String?
    }

    private struct ClientListResponse: Decodable {
        let items: [CentralClient]
        let total: Int?
        let next: String?
    }

    private struct AlertListResponse: Decodable {
        let items: [CentralAlert]
        let next: String?
    }

    private struct AlertCountsResponse: Decodable {
        struct Group: Decodable {
            let name: String
            let count: Int
        }
        let classificationData: [Group]
    }

    private struct RadioListResponse: Decodable {
        let items: [Radio]
    }

    private struct SwitchInterfaceListResponse: Decodable {
        let items: [SwitchInterface]

        private enum CodingKeys: String, CodingKey { case items, interfaces }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            items = (try? c.decode([SwitchInterface].self, forKey: .items))
                 ?? (try? c.decode([SwitchInterface].self, forKey: .interfaces))
                 ?? []
        }
    }

    private struct VLANListResponse: Decodable {
        let items: [VLAN]

        private enum CodingKeys: String, CodingKey { case items, vlans }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            items = (try? c.decode([VLAN].self, forKey: .items))
                 ?? (try? c.decode([VLAN].self, forKey: .vlans))
                 ?? []
        }
    }

    private struct StackMemberListResponse: Decodable {
        let members: [StackMember]

        private enum CodingKeys: String, CodingKey { case members, items }

        init(from decoder: Decoder) throws {
            let c   = try decoder.container(keyedBy: CodingKeys.self)
            members = (try? c.decode([StackMember].self, forKey: .members))
                   ?? (try? c.decode([StackMember].self, forKey: .items))
                   ?? []
        }
    }

    // MARK: - Sites

    func fetchSiteHealth() async throws -> [Site] {
        let request = try await buildRequest(
            path: "/network-monitoring/v1/sites-health",
            queryItems: [
                .init(name: "limit", value: "1000"),
                .init(name: "offset", value: "0")
            ]
        )
        let response: SiteHealthListResponse = try await perform(request, maxAge: MaxAge.status, keepsCopy: true)
        return response.items
    }

    // MARK: - APs

    func fetchAPs(site: String? = nil, search: String? = nil,
                  limit: Int = 100, next: String? = nil) async throws -> PaginatedResponse<AccessPoint> {
        var queryItems: [URLQueryItem] = [.init(name: "limit", value: "\(limit)")]
        if let next { queryItems.append(.init(name: "next", value: next)) }
        var filters: [String] = []
        if let site { filters.append("siteName eq '\(odataEscaped(site))'") }
        if !filters.isEmpty { queryItems.append(.init(name: "filter", value: filters.joined(separator: " and "))) }
        let request = try await buildRequest(path: "/network-monitoring/v1/aps", queryItems: queryItems)
        let response: APListResponse = try await perform(request, maxAge: MaxAge.lists, keepsCopy: true)
        return PaginatedResponse(items: response.items, total: nil, next: response.next)
    }

    func fetchAPDetail(serial: String) async throws -> AccessPoint {
        let request = try await buildRequest(path: "/network-monitoring/v1/aps/\(try pathSegment(serial))")
        return try await perform(request, maxAge: MaxAge.status)
    }

    func fetchAPRadios(serial: String) async throws -> [Radio] {
        let request = try await buildRequest(path: "/network-monitoring/v1/aps/\(try pathSegment(serial))/radios")
        let response: RadioListResponse = try await perform(request, maxAge: MaxAge.status)
        return response.items
    }

    func fetchAPClients(
        serial: String,
        limit: Int = 100,
        next: String? = nil
    ) async throws -> PaginatedResponse<CentralClient> {
        var queryItems: [URLQueryItem] = [
            .init(name: "limit", value: "\(limit)"),
            .init(name: "serial-number", value: serial)
        ]
        if let next {
            queryItems.append(.init(name: "next", value: next))
        }

        let request = try await buildRequest(
            path: "/network-monitoring/v1/clients",
            queryItems: queryItems
        )
        let response: ClientListResponse = try await perform(request, maxAge: MaxAge.lists)

        return PaginatedResponse(
            items: response.items,
            total: response.total,
            next: response.next
        )
    }

    // MARK: - Switches

    func fetchSwitches(site: String? = nil, search: String? = nil,
                       limit: Int = 100, next: String? = nil) async throws -> PaginatedResponse<CentralSwitch> {
        var queryItems: [URLQueryItem] = [.init(name: "limit", value: "\(limit)")]
        if let next { queryItems.append(.init(name: "next", value: next)) }
        var filters: [String] = []
        if let site { filters.append("siteName eq '\(odataEscaped(site))'") }
        if !filters.isEmpty { queryItems.append(.init(name: "filter", value: filters.joined(separator: " and "))) }
        let request = try await buildRequest(path: "/network-monitoring/v1/switches", queryItems: queryItems)
        let response: SwitchListResponse = try await perform(request, maxAge: MaxAge.lists, keepsCopy: true)
        return PaginatedResponse(items: response.items, total: nil, next: response.next)
    }

    func fetchSwitchDetail(serial: String) async throws -> CentralSwitch {
        let request = try await buildRequest(path: "/network-monitoring/v1/switches/\(try pathSegment(serial))")
        return try await perform(request, maxAge: MaxAge.status)
    }

    func fetchSwitchVitals(serial: String) async throws -> SwitchVitals {
        try await perform(try await buildRequest(path: "/network-monitoring/v1/switches/\(try pathSegment(serial))"),
                          maxAge: MaxAge.status)
    }

    func fetchSwitchInterfaces(serial: String) async throws -> [SwitchInterface] {
        let request = try await buildRequest(path: "/network-monitoring/v1/switches/\(try pathSegment(serial))/interfaces")
        let response: SwitchInterfaceListResponse = try await perform(request, maxAge: MaxAge.status)
        return response.items
    }

    func fetchSwitchVLANs(serial: String) async throws -> [VLAN] {
        let request = try await buildRequest(path: "/network-monitoring/v1/switches/\(try pathSegment(serial))/vlans")
        let response: VLANListResponse = try await perform(request, maxAge: MaxAge.vlans)
        return response.items
    }

    func fetchPortPower(serial: String) async throws -> [PortPower] {
        let request = try await buildRequest(path: "/network-monitoring/v1/switches/\(try pathSegment(serial))/interface-poe")
        let response: PortPowerResponse = try await perform(request, maxAge: MaxAge.status)
        return response.items
    }

    func fetchTrend(_ chart: TrendChart, from source: TrendSource, period: TrendPeriod) async throws -> Trend {
        // To the last five minutes, which is how often Central samples.
        let end = Date(timeIntervalSince1970: (now().timeIntervalSince1970 / 300).rounded(.down) * 300)
        let start = end.addingTimeInterval(-Double(period.rawValue) * 3_600)
        let from = start.formatted(.iso8601), to = end.formatted(.iso8601)
        let filter = URLQueryItem(name: "filter", value: "timestamp gt \(from) and timestamp lt \(to)")
        let path: String
        var queryItems = [filter]
        switch (source, chart) {
        case (.site(let id), _):
            path = "/clients-trend"
            queryItems = [.init(name: "site-id", value: id), .init(name: "start-at", value: from), .init(name: "end-at", value: to)]
        case (.accessPoint(let serial), .clients):
            path = "/clients-trend"
            queryItems = [.init(name: "serial-number", value: serial), .init(name: "start-at", value: from), .init(name: "end-at", value: to)]
        case (.accessPoint(let serial), .traffic):
            path = "/aps/\(try pathSegment(serial))/throughput-trends"
            queryItems.append(.init(name: "interface-type", value: "WIRELESS"))
        case (.accessPoint(let serial), _):
            path = "/aps/\(try pathSegment(serial))/cpu-utilization-trends"
        case (.networkSwitch(let id), .load), (.networkSwitch(let id), .power):
            path = "/switches/\(try pathSegment(id))/hardware-trends"
        case (.networkSwitch(let id), _):
            path = "/switches/\(try pathSegment(id))/interface-trends"
        case (.port(let id, let port), _):
            path = "/switches/\(try pathSegment(id))/interface-trends"
            queryItems.append(.init(name: "interface-id", value: port))
        }
        let request = try await buildRequest(path: "/network-monitoring/v1" + path, queryItems: queryItems)
        do {
            let reply: TrendReply = try await perform(request, maxAge: 300)
            return reply.trend(for: chart, from: source)
        } catch APIError.serverError(404) where path.hasSuffix("/interface-trends") {
            // Central answers this way for some switches however it is asked.
            throw APIError.actionFailed("Central doesn\u{2019}t offer traffic and error history for this switch.")
        }
    }

    func fetchStackMembers(serial: String) async throws -> [StackMember] {
        let request = try await buildRequest(path: "/network-monitoring/v1/stack/\(try pathSegment(serial))/members")
        let response: StackMemberListResponse = try await perform(request)
        return response.members
    }

    // MARK: - Clients

    func fetchClients(
        site: String? = nil,
        limit: Int = 100,
        next: String? = nil
    ) async throws -> PaginatedResponse<CentralClient> {
        var queryItems: [URLQueryItem] = [
            .init(name: "limit", value: "\(limit)")
        ]

        if let site {
            queryItems.append(.init(name: "site-name", value: site))
        }

        if let next {
            queryItems.append(.init(name: "next", value: next))
        }

        let request = try await buildRequest(
            path: "/network-monitoring/v1/clients",
            queryItems: queryItems
        )
        let response: ClientListResponse = try await perform(request, maxAge: MaxAge.lists)

        return PaginatedResponse(
            items: response.items,
            total: response.total,
            next: response.next
        )
    }

    func fetchClientDetail(macAddress: String) async throws -> CentralClient {
        try await perform(try await clientRequest(macAddress: macAddress), maxAge: MaxAge.status)
    }

    func fetchClientRecord(macAddress: String) async throws -> ClientRecord {
        try await perform(try await clientRequest(macAddress: macAddress), maxAge: MaxAge.status)
    }

    private func clientRequest(macAddress: String) async throws -> URLRequest {
        let canonicalMACAddress = canonicalClientMAC(macAddress)
        return try await buildRequest(
            path: "/network-monitoring/v1/clients/\(try pathSegment(canonicalMACAddress))"
        )
    }

    private func canonicalClientMAC(_ macAddress: String) -> String {
        let normalized = macAddress.filter(\.isHexDigit).lowercased()
        guard normalized.count == 12 else { return macAddress }

        return stride(from: 0, to: normalized.count, by: 2)
            .map { String(normalized.dropFirst($0).prefix(2)) }
            .joined(separator: ":")
    }

    // MARK: - Alerts

    func fetchAlerts(limit: Int = 100, next: String? = nil,
                     siteId: String? = nil) async throws -> PaginatedResponse<CentralAlert> {
        var filter = Self.openAlerts
        if let siteId { filter += " and siteId eq '\(odataEscaped(siteId))'" }
        // Central lists cleared alerts too. Unfiltered, a page of recent cleared ones hides open alerts.
        var queryItems: [URLQueryItem] = [
            .init(name: "limit", value: "\(limit)"),
            .init(name: "filter", value: filter)
        ]
        if let next { queryItems.append(.init(name: "next", value: next)) }
        let request = try await buildRequest(path: "/network-notifications/v1/alerts", queryItems: queryItems)
        let response: AlertListResponse = try await perform(request, maxAge: MaxAge.status, keepsCopy: siteId == nil)
        return PaginatedResponse(items: response.items, total: nil, next: response.next)
    }

    private static let openAlerts = "status in ('Active', 'Deferred')"

    /// The site summary has a critical count too, but it rates alerts differently from the list:
    /// one it called critical was listed as Info.
    func fetchCriticalAlertCount() async throws -> Int {
        let request = try await buildRequest(path: "/network-notifications/v1/alerts/classification", queryItems: [
            .init(name: "type", value: "severity"),
            .init(name: "filter", value: Self.openAlerts)
        ])
        let response: AlertCountsResponse = try await perform(request, maxAge: MaxAge.status, keepsCopy: true)
        // Central leaves out severities with no alerts.
        return response.classificationData.first { AlertSeverity(central: $0.name) == .critical }?.count ?? 0
    }

    func alertReport(siteId: String) async -> String {
        let site = "siteId eq '\(odataEscaped(siteId))'"
        let open = Self.openAlerts
        let alerts = "/network-notifications/v1/alerts"
        let counts = alerts + "/classification"
        let questions: [(String, String, [String: String])] = [
            ("All, by status", counts, ["type": "status"]),
            ("Open, by severity", counts, ["type": "severity", "filter": open]),
            ("Site, by status", counts, ["type": "status", "filter": site]),
            ("Site, by severity", counts, ["type": "severity", "filter": site]),
            ("Site, any status", alerts, ["limit": "5", "filter": site]),
            ("Site, active", alerts, ["limit": "5", "filter": "status eq 'Active' and " + site]),
            ("Site, open", alerts, ["limit": "5", "filter": open + " and " + site]),
        ]
        var lines = ["Site ID \(siteId)"]
        let sites = await reply("/network-monitoring/v1/sites-health", ["limit": "1000", "offset": "0"])
        let summary = (sites.body?["items"] as? [[String: Any]])?.first { "\($0["id"] ?? "")" == siteId }
        lines.append("Site summary: \(summary?["alerts"] ?? "HTTP \(sites.code), site not found")")
        for (name, path, query) in questions {
            lines.append("\(name): \(await answer(path, query))")
        }
        return lines.joined(separator: "\n")
    }

    func switchReport(for sw: CentralSwitch, port: String?) async -> String {
        let siblings = (try? await fetchAllSwitches())?.filter { sw.stackId != nil && $0.stackId == sw.stackId } ?? []
        var ids: [(label: String, id: String)] = []
        if let stackId = sw.stackId { ids.append((label: "stack ID", id: stackId)) }
        ids.append((label: sw.stackId == nil ? "serial" : "conductor", id: sw.serial))
        let trendIds = ids
        if let other = siblings.first(where: { $0.serial != sw.serial }) { ids.append((label: "member", id: other.serial)) }

        var lines = ["\(sw.model), \(sw.stackId == nil ? "standalone" : "stack of \(siblings.count)")"]
        for (label, id) in ids {
            guard let path = try? pathSegment(id) else { continue }
            let (code, body) = await reply("/network-monitoring/v1/switches/\(path)/interface-poe", [:])
            let inner = body?["response"] as? [String: Any]
            let items = (inner?["items"] ?? body?["response"] ?? body?["items"]) as? [[String: Any]] ?? []
            lines.append("PoE by \(label): HTTP \(code) \(ReplyShape.describe(body)) ports: \(ReplyShape.ports(items))")
        }

        let siteId = (try? await fetchSiteHealth())?.first { $0.name == sw.siteName }?.id
        let end = Date(timeIntervalSince1970: (now().timeIntervalSince1970 / 300).rounded(.down) * 300)
        let start = end.addingTimeInterval(-86_400)
        let filter = "timestamp gt \(start.formatted(.iso8601)) and timestamp lt \(end.formatted(.iso8601))"
        let hardware: [(label: String, query: [String: String])] = [(label: "24 h", query: ["filter": filter])]
        var interfaces = hardware
        interfaces.append((label: "uplink", query: ["uplink": "true", "filter": filter]))
        if let port {
            interfaces.append((label: "port + 24 h", query: ["interface-id": port, "filter": filter]))
            if let siteId {
                interfaces.append((label: "port + 24 h + site", query: ["interface-id": port, "filter": filter, "site-id": siteId]))
            }
        }
        for (label, id) in trendIds {
            guard let path = try? pathSegment(id) else { continue }
            for (name, queries) in [("hardware", hardware), ("interface", interfaces)] {
                for (variant, query) in queries {
                    let (code, body) = await reply("/network-monitoring/v1/switches/\(path)/\(name)-trends", query)
                    lines.append("\(name) by \(label), \(variant): HTTP \(code) \(ReplyShape.describe(body))")
                }
            }
        }
        return lines.joined(separator: "\n")
    }

    /// Only counts, states and times: no device names, addresses or credentials.
    private func answer(_ path: String, _ query: [String: String]) async -> String {
        let (code, content) = await reply(path, query)
        guard code == 200, let body = content else { return code == 0 ? "no answer" : "HTTP \(code)" }
        if let groups = body["classificationData"] as? [[String: Any]] {
            return groups.map { "\($0["name"] ?? "?") \($0["count"] ?? "?")" }.joined(separator: ", ")
        }
        let list = body["items"] as? [[String: Any]] ?? []
        let rows = list.prefix(5).map { "\n  \($0["severity"] ?? "?") \($0["status"] ?? "?") \($0["createdAt"] ?? "?")" }
        return "total \(body["total"] ?? "?"), \(list.count) returned" + rows.joined()
    }

    private func reply(_ path: String, _ query: [String: String]) async -> (code: Int, body: [String: Any]?) {
        let items = query.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        guard let request = try? await buildRequest(path: path, queryItems: items),
              let (data, http) = try? await send(request) else { return (0, nil) }
        return (http.statusCode, (try? JSONSerialization.jsonObject(with: data)) as? [String: Any])
    }

    func clearAlert(key: String, reason: AlertClearReason) async throws {
        let request = try await postRequest(
            path: "/network-notifications/v1/alerts/clear",
            body: ClearAlertsBody(keys: [key], reason: reason.rawValue)
        )
        logAlertClearRequest(request)
        // Last, because a list read while Central is still working shows the old state.
        defer {
            expireCache(containing: "/network-notifications/")
            expireCache(containing: "/sites-health")
        }
        let data = try await performAction(request)
        if let taskId = (try? decoder.decode(AlertActionAccepted.self, from: data))?.taskId {
            try await confirmAlertAction(taskId: taskId)
        }
    }

    func deferAlert(key: String, until date: Date) async throws {
        let request = try await postRequest(
            path: "/network-notifications/v1/alerts/defer",
            body: DeferAlertsBody(keys: [key], deferUntil: date.formatted(.iso8601))
        )
        defer { expireCache(containing: "/network-notifications/") }
        let data = try await performAction(request)
        if let taskId = (try? decoder.decode(AlertActionAccepted.self, from: data))?.taskId {
            try await confirmAlertAction(taskId: taskId)
        }
    }

    /// Central answers alert actions with "accepted" and does the work afterwards. Throws only
    /// if it reports a failure; if the outcome can't be read in time, the acceptance stands and
    /// the next refresh shows the real state.
    private func confirmAlertAction(taskId: String) async throws {
        for delay: UInt64 in [1, 1, 2, 3] {
            try? await Task.sleep(nanoseconds: delay * actionPollInterval)
            guard let request = try? await buildRequest(
                path: "/network-notifications/v1/alerts/async-operations/\(try pathSegment(taskId))"
            ), let status: AlertActionStatus = try? await perform(request) else { return }

            switch status.state?.uppercased() {
            case "SUCCEEDED":
                return
            case "FAILED":
                let reason = status.error?.details ?? status.error?.message ?? "no reason given"
                throw APIError.actionFailed("Central couldn't change this alert: \(reason)")
            default:
                continue
            }
        }
    }

    // MARK: - History

    /// Ends on the last whole minute, so that asking twice in a minute is the same question.
    private func window(days: Int) -> [URLQueryItem] {
        let end = Date(timeIntervalSince1970: (now().timeIntervalSince1970 / 60).rounded(.down) * 60)
        return [
            .init(name: "start-at", value: CentralDate.text(end.addingTimeInterval(-Double(days) * 86_400))),
            .init(name: "end-at", value: CentralDate.text(end)),
            .init(name: "limit", value: "100"),
        ]
    }

    func fetchEvents(_ context: EventContext, id: String, siteId: String, days: Int) async throws -> [NetworkEvent] {
        let isClient = context == .wirelessClient || context == .wiredClient
        var queryItems = window(days: days)
        queryItems.append(.init(name: "context-type", value: context.rawValue))
        queryItems.append(.init(name: "context-identifier", value: isClient ? canonicalClientMAC(id) : id))
        queryItems.append(.init(name: "site-id", value: siteId))
        queryItems.append(.init(name: "sort", value: "timeAt desc"))
        let request = try await buildRequest(path: "/network-troubleshooting/v1/events", queryItems: queryItems)
        let response: EventListResponse = try await perform(request, maxAge: MaxAge.status)
        return response.events.sorted { $0.date > $1.date }
    }

    func fetchRoams(macAddress: String, days: Int) async throws -> [ClientRoam] {
        let request = try await buildRequest(
            path: "/network-monitoring/v1/clients/\(try pathSegment(canonicalClientMAC(macAddress)))/mobility-trail",
            queryItems: window(days: days)
        )
        let response: RoamListResponse = try await perform(request, maxAge: MaxAge.status)
        return response.items.sorted { $0.date > $1.date }
    }

    // MARK: - Actions
    // Reboot is confirmed at /network-troubleshooting/v1alpha1/.
    // Locate and disconnect-clients follow the same prefix by pattern;
    // verify against a live environment if they return 404.

    func rebootAP(serial: String) async throws {
        let request = try await postRequest(
            path: "/network-troubleshooting/v1/aps/\(try pathSegment(serial))/reboot",
                body: EmptyBody()
            )
        try await performVoid(request)
        expireCache(containing: "/aps")
    }

    func blinkAPLED(serial: String) async throws {
        let request = try await postRequest(path: "/network-troubleshooting/v1/aps/\(try pathSegment(serial))/locate",
                                            body: EmptyBody())
        try await performVoid(request)
    }

    func disconnectAllClientsFromAP(serial: String) async throws {
        let request = try await postRequest(path: "/network-troubleshooting/v1/aps/\(try pathSegment(serial))/disconnectUserAll",
                                            body: EmptyBody())
        try await performVoid(request)
    }

    func disconnectClient(macAddress: String, fromAP serial: String) async throws {
        let request = try await postRequest(
            path: "/network-troubleshooting/v1/aps/\(try pathSegment(serial))/disconnectUserByMacAddress",
            body: DisconnectBody(userMacAddress: canonicalClientMAC(macAddress).uppercased())
        )
        try await performVoid(request)
        expireCache(containing: "/v1/clients")
    }

    func locateSwitch(_ target: PortBounceTarget) async throws {
        let request = try await postRequest(
            path: "/network-troubleshooting/v1/\(target.platform.rawValue)/\(try pathSegment(target.deviceId))/locate",
            body: EmptyBody()
        )
        try await performVoid(request)
    }

    func runTest(_ kind: DeviceTestKind, on target: DeviceTestTarget, input: String) async throws -> DeviceTestResult? {
        let path = "/network-troubleshooting/v1/\(target.platformPath)/\(try pathSegment(target.deviceId))/\(kind.rawValue)"
        let request: URLRequest
        switch kind {
        case .cable:
            request = try await postRequest(path: path, body: PortsBody(ports: [input]))
        case .ping, .traceroute:
            guard let destination = TestDestination.clean(input) else { throw APIError.invalidRequest }
            request = try await postRequest(path: path, body: DestinationBody(destination: destination))
        case .speedTest:
            guard let server = TestDestination.clean(input) else { throw APIError.invalidRequest }
            request = try await postRequest(path: path, body: SpeedTestBody(iperfServerAddress: server, includeReverse: true))
        }
        do {
            guard let job = try await runJob(request, path: path, delays: kind.checkDelays) else { return nil }
            return DeviceTestResult(kind: kind, output: job["output"] as? [String: Any] ?? [:])
        } catch let failure as JobFailure {
            throw APIError.actionFailed("The \(kind.title.lowercased()) failed: \(failure.reason)")
        }
    }

    func bouncePort(_ portId: String, kind: PortBounceKind,
                    on target: PortBounceTarget) async throws -> PortBounceOutcome {
        let path = "/network-troubleshooting/v1/\(target.platform.rawValue)/"
            + "\(try pathSegment(target.deviceId))/\(kind.rawValue)"
        let request = try await postRequest(path: path, body: PortsBody(ports: [portId]))
        defer { expireCache(containing: "/switches/\(target.deviceId)") }
        do {
            guard let job = try await runJob(request, path: path, delays: [1, 2, 2, 3, 3, 4, 5]) else { return .unconfirmed }
            // "Completed" covers the job, not the port: a port can still read "Failed. Invalid port."
            let rows = (job["output"] as? [String: Any])?["results"] as? [[String: Any]]
            guard let status = rows?.first(where: { $0["port"] as? String == portId })?["status"] as? String
            else { return .unconfirmed }
            guard status.caseInsensitiveCompare("Bounced") == .orderedSame else {
                throw APIError.actionFailed("The switch didn't bounce port \(portId): \(status)")
            }
            return .bounced
        } catch let failure as JobFailure {
            throw APIError.actionFailed("The switch didn't bounce port \(portId): \(failure.reason)")
        }
    }

    private struct JobFailure: Error { let reason: String }

    /// Starts a troubleshooting job and checks on it, less often as it goes. Returns the finished
    /// job, or nil if it was still running after the last check.
    private func runJob(_ request: URLRequest, path: String, delays: [UInt64]) async throws -> [String: Any]? {
        let data = try await performAction(request)
        // Only the task ID is taken from the reply; the path is ours, so a reply can't redirect the token.
        guard let location = (try? decoder.decode(TroubleshootingAccepted.self, from: data))?.location,
              let taskId = location.split(separator: "/").last.map(String.init) else { return nil }
        let resultPath = "\(path)/async-operations/\(try pathSegment(taskId))"

        for delay in delays {
            try? await Task.sleep(nanoseconds: delay * actionPollInterval)
            // Closing the page stops the checks, not the job itself.
            if Task.isCancelled { return nil }
            guard let check = try? await buildRequest(path: resultPath), let reply = try? await load(check),
                  let job = (try? JSONSerialization.jsonObject(with: reply)) as? [String: Any] else { continue }
            switch (job["status"] as? String)?.uppercased() {
            case "COMPLETED": return job
            case "FAILED":    throw JobFailure(reason: job["failReason"] as? String ?? "no reason given")
            default:          continue
            }
        }
        return nil
    }

    // MARK: - Connection test
    // Performs a raw HTTP check against a known endpoint so a decodingError
    // in the response body never masks a successful connection.

    func testConnection() async throws {
        let request = try await buildRequest(path: "/network-monitoring/v1/sites-health",
                                             queryItems: [.init(name: "limit", value: "1")])
        do {
            let (_, http) = try await send(request)
            switch http.statusCode {
            case 200...299: return
            case 401: throw APIError.unauthorized
            case 403: throw APIError.forbidden
            case 429: throw APIError.rateLimited
            default:  throw APIError.serverError(http.statusCode)
            }
        } catch let error as APIError {
            throw error
        } catch is KeychainError {
            throw APIError.unauthorized
        } catch {
            throw APIError.networkError
        }
    }

    // MARK: - Whole lists, for search

    func fetchAllAPs() async throws -> [AccessPoint] {
        var all: [AccessPoint] = []
        var cursor: String? = nil
        var pages = 0
        repeat {
            let page = try await fetchAPs(site: nil, search: nil, limit: Self.fullListPageSize, next: cursor)
            all.append(contentsOf: page.items)
            cursor = page.next
            pages += 1
        } while cursor != nil && pages < Self.maxSearchPages
        return all
    }

    func fetchAllSwitches() async throws -> [CentralSwitch] {
        var all: [CentralSwitch] = []
        var cursor: String? = nil
        var pages = 0
        repeat {
            let page = try await fetchSwitches(site: nil, search: nil, limit: Self.fullListPageSize, next: cursor)
            all.append(contentsOf: page.items)
            cursor = page.next
            pages += 1
        } while cursor != nil && pages < Self.maxSearchPages
        return all
    }

    func fetchAllClients() async throws -> [CentralClient] {
        var all: [CentralClient] = []
        var cursor: String? = nil
        var pages = 0
        repeat {
            let page = try await fetchClients(site: nil, limit: Self.fullListPageSize, next: cursor)
            all.append(contentsOf: page.items)
            cursor = page.next
            pages += 1
        } while cursor != nil && pages < Self.maxSearchPages
        return all
    }
}

private struct EmptyBody: Encodable {}
private struct PortsBody: Encodable { let ports: [String] }
private struct TroubleshootingAccepted: Decodable { let location: String? }
private struct DestinationBody: Encodable { let destination: String }
private struct DisconnectBody: Encodable { let userMacAddress: String }
private struct SpeedTestBody: Encodable {
    let iperfServerAddress: String
    let includeReverse: Bool
}
private struct DeferAlertsBody: Encodable {
    let keys: [String]
    let deferUntil: String
}
private struct PortPowerResponse: Decodable {
    let items: [PortPower]

    private enum CodingKeys: String, CodingKey { case items, response }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        // Switch replies can be wrapped in "response", which HPE's documentation doesn't show.
        if let inner = try? c.nestedContainer(keyedBy: CodingKeys.self, forKey: .response) {
            items = try inner.decode([PortPower].self, forKey: .items)
        } else if let list = try? c.decode([PortPower].self, forKey: .response) {
            items = list
        } else {
            items = try c.decode([PortPower].self, forKey: .items)
        }
    }
}
private struct EventListResponse: Decodable { let events: [NetworkEvent] }
private struct RoamListResponse: Decodable { let items: [ClientRoam] }
private struct ErrorBody: Decodable { let message: String? }
private struct AlertActionAccepted: Decodable { let taskId: String? }
private struct AlertActionStatus: Decodable {
    struct Failure: Decodable {
        let message: String?
        let details: String?
    }
    let state: String?
    let error: Failure?
}
private struct ClearAlertsBody: Encodable {
    let keys: [String]
    let reason: String?
    let notes: String?

    init(keys: [String], reason: String? = nil, notes: String? = nil) {
        self.keys = keys
        self.reason = reason
        self.notes = notes
    }
}
