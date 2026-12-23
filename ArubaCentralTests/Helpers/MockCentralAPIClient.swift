import Foundation
@testable import ArubaCentral

final class MockCentralAPIClient: CentralAPIClientProtocol {

    struct ClientFetchCall: Equatable {
        let site: String?
        let limit: Int
        let next: String?
    }

    // MARK: - Configurable responses
    var sitesResult:         Result<[Site], APIError>                            = .success([])
    var apsResult:           Result<PaginatedResponse<AccessPoint>, APIError>    = .success(.empty())
    var apDetailResult:      Result<AccessPoint, APIError>                       = .failure(.networkError)
    var radiosResult:        Result<[Radio], APIError>                           = .success([])
    var apClientsResult:     Result<PaginatedResponse<CentralClient>, APIError>  = .success(.empty())
    var switchesResult:      Result<PaginatedResponse<CentralSwitch>, APIError>  = .success(.empty())
    var switchDetailResult:  Result<CentralSwitch, APIError>                     = .failure(.networkError)
    var interfacesResult:    Result<[SwitchInterface], APIError>                 = .success([])
    var vlansResult:         Result<[VLAN], APIError>                            = .success([])
    var stackMembersResult:  Result<[StackMember], APIError>                     = .success([])
    var clientsResult:       Result<PaginatedResponse<CentralClient>, APIError>  = .success(.empty())
    var queuedAPsResults: [Result<PaginatedResponse<AccessPoint>, APIError>] = []
    var queuedClientsResults: [Result<PaginatedResponse<CentralClient>, APIError>] = []
    var clientDetailResult:  Result<CentralClient, APIError>                     = .failure(.networkError)
    var alertsResult:        Result<PaginatedResponse<CentralAlert>, APIError>   = .success(.empty())
    var criticalAlertsResult: Result<Int, APIError> = .success(0)
    var clearAlertError:     APIError?                                           = nil
    var rebootError:         APIError?                                           = nil
    var blinkError:          APIError?                                           = nil
    var disconnectError:     APIError?                                           = nil
    var testConnectionError: APIError?                                           = nil
    var clientsDelay: TimeInterval                                                = 0
    var clientsDelayIgnoresCancellation                                            = false

    // MARK: - Call tracking
    var fetchSitesCallCount        = 0
    var fetchAPsCallCount          = 0
    var fetchClientsCallCount      = 0
    var fetchClientDetailCallCount = 0
    var fetchAlertsCallCount       = 0
    var rebootCallCount            = 0
    var blinkCallCount             = 0
    var clearAlertCallCount        = 0
    var lastClearedAlertKey: String? = nil
    var lastAlertSiteId: String? = nil
    var vitalsResult: Result<SwitchVitals, APIError> = .failure(.networkError)
    var clientRecordResult: Result<ClientRecord, APIError> = .failure(.networkError)
    var bounceCalls: [String] = []
    var bounceResult: Result<PortBounceOutcome, APIError> = .success(.bounced)
    var lastClearReason: AlertClearReason? = nil
    var disconnectCallCount        = 0
    var fetchAllAPsCallCount       = 0
    var fetchAllClientsCallCount   = 0
    /// Holds the client list back until this returns.
    var allClientsGate: (() async -> Void)?
    var lastSearchQuery: String?   = nil
    var expiredFragments: [String?] = []
    var deferredKeys: [String] = []
    var portPowerResult: Result<[PortPower], APIError> = .success([])
    var forgetCallCount = 0
    var savedCopyDate: Date?
    var eventQueries: [String] = []
    var testInputs: [String] = []
    var testResult: Result<DeviceTestResult?, APIError> = .success(nil)
    var locatedSwitches: [String] = []
    var disconnected: [String] = []
    var lastSiteFilter: String?    = nil
    var clientFetchCalls: [ClientFetchCall] = []

    // MARK: - Protocol conformance

    func fetchSiteHealth() async throws -> [Site] {
        fetchSitesCallCount += 1
        return try sitesResult.get()
    }

    func fetchAPs(site: String?, search: String?, limit: Int, next: String?) async throws -> PaginatedResponse<AccessPoint> {
        fetchAPsCallCount += 1
        lastSiteFilter  = site
        lastSearchQuery = search
        if !queuedAPsResults.isEmpty { return try queuedAPsResults.removeFirst().get() }
        return try apsResult.get()
    }

    func fetchAPDetail(serial: String) async throws -> AccessPoint {
        return try apDetailResult.get()
    }

    func fetchAPRadios(serial: String) async throws -> [Radio] {
        return try radiosResult.get()
    }

    func fetchAPClients(serial: String, limit: Int, next: String?) async throws -> PaginatedResponse<CentralClient> {
        return try apClientsResult.get()
    }

    func fetchSwitches(site: String?, search: String?, limit: Int, next: String?) async throws -> PaginatedResponse<CentralSwitch> {
        lastSiteFilter  = site
        lastSearchQuery = search
        return try switchesResult.get()
    }

    func fetchSwitchDetail(serial: String) async throws -> CentralSwitch {
        return try switchDetailResult.get()
    }

    func fetchSwitchVitals(serial: String) async throws -> SwitchVitals {
        return try vitalsResult.get()
    }

    func fetchSwitchInterfaces(serial: String) async throws -> [SwitchInterface] {
        return try interfacesResult.get()
    }

    func fetchSwitchVLANs(serial: String) async throws -> [VLAN] {
        return try vlansResult.get()
    }

    func fetchStackMembers(serial: String) async throws -> [StackMember] {
        return try stackMembersResult.get()
    }

    func fetchClients(site: String?, limit: Int, next: String?) async throws -> PaginatedResponse<CentralClient> {
        fetchClientsCallCount += 1
        lastSiteFilter  = site
        clientFetchCalls.append(.init(site: site, limit: limit, next: next))
        if clientsDelay > 0 {
            if clientsDelayIgnoresCancellation {
                try? await Task.sleep(nanoseconds: UInt64(clientsDelay * 1_000_000_000))
            } else {
                try await Task.sleep(nanoseconds: UInt64(clientsDelay * 1_000_000_000))
            }
        }
        if !queuedClientsResults.isEmpty {
            return try queuedClientsResults.removeFirst().get()
        }
        return try clientsResult.get()
    }

    func fetchClientDetail(macAddress: String) async throws -> CentralClient {
        fetchClientDetailCallCount += 1
        return try clientDetailResult.get()
    }

    func fetchClientRecord(macAddress: String) async throws -> ClientRecord {
        return try clientRecordResult.get()
    }

    func fetchAlerts(limit: Int, next: String?, siteId: String?) async throws -> PaginatedResponse<CentralAlert> {
        lastAlertSiteId = siteId
        fetchAlertsCallCount += 1
        return try alertsResult.get()
    }

    func fetchCriticalAlertCount() async throws -> Int { try criticalAlertsResult.get() }

    func alertReport(siteId: String) async -> String { "report for \(siteId)" }

    func clearAlert(key: String, reason: AlertClearReason) async throws {
        lastClearedAlertKey = key
        lastClearReason = reason
        clearAlertCallCount += 1
        if let error = clearAlertError { throw error }
    }

    func rebootAP(serial: String) async throws {
        rebootCallCount += 1
        if let error = rebootError { throw error }
    }

    func blinkAPLED(serial: String) async throws {
        blinkCallCount += 1
        if let error = blinkError { throw error }
    }

    func disconnectAllClientsFromAP(serial: String) async throws {
        disconnectCallCount += 1
        if let error = disconnectError { throw error }
    }

    func bouncePort(_ portId: String, kind: PortBounceKind,
                    on target: PortBounceTarget) async throws -> PortBounceOutcome {
        bounceCalls.append(portId)
        return try bounceResult.get()
    }

    func deferAlert(key: String, until date: Date) async throws {
        deferredKeys.append(key)
        if let error = clearAlertError { throw error }
    }

    func fetchEvents(_ context: EventContext, id: String, siteId: String, days: Int) async throws -> [NetworkEvent] {
        eventQueries.append("\(context.rawValue) \(id) \(siteId) \(days)")
        return []
    }

    func fetchRoams(macAddress: String, days: Int) async throws -> [ClientRoam] { [] }

    func runTest(_ kind: DeviceTestKind, on target: DeviceTestTarget, input: String) async throws -> DeviceTestResult? {
        testInputs.append(input)
        return try testResult.get()
    }

    func locateSwitch(_ target: PortBounceTarget) async throws { locatedSwitches.append(target.deviceId) }

    func disconnectClient(macAddress: String, fromAP serial: String) async throws {
        disconnected.append("\(macAddress) \(serial)")
        if let error = disconnectError { throw error }
    }

    func fetchPortPower(serial: String) async throws -> [PortPower] { try portPowerResult.get() }
    func fetchTrend(_ chart: TrendChart, from source: TrendSource, period: TrendPeriod) async throws -> Trend {
        Trend(unit: .count, series: [])
    }
    func switchReport(for sw: CentralSwitch, port: String?) async -> String { "report" }
    func forgetEverything() { forgetCallCount += 1 }

    func expireCache(containing fragment: String?) { expiredFragments.append(fragment) }

    func testConnection() async throws {
        if let error = testConnectionError { throw error }
    }

    func updateBaseURL(_ url: URL) {}

    func fetchAllAPs() async throws -> [AccessPoint] {
        fetchAllAPsCallCount += 1
        return try apsResult.get().items
    }

    func fetchAllSwitches() async throws -> [CentralSwitch] {
        try switchesResult.get().items
    }

    func fetchAllClients() async throws -> [CentralClient] {
        fetchAllClientsCallCount += 1
        if let gate = allClientsGate { await gate() }
        return try clientsResult.get().items
    }
}

// MARK: - Convenience

extension PaginatedResponse {
    static func empty() -> PaginatedResponse<T> {
        PaginatedResponse(items: [], total: 0, next: nil)
    }

    static func of(_ items: [T]) -> PaginatedResponse<T> {
        PaginatedResponse(items: items, total: items.count, next: nil)
    }
}
