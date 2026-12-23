import Foundation

protocol CentralAPIClientProtocol: AnyObject {
    // Sites
    func fetchSiteHealth() async throws -> [Site]

    // APs
    func fetchAPs(site: String?, search: String?, limit: Int, next: String?) async throws -> PaginatedResponse<AccessPoint>
    func fetchAPDetail(serial: String) async throws -> AccessPoint
    func fetchAPRadios(serial: String) async throws -> [Radio]
    func fetchAPClients(serial: String, limit: Int, next: String?) async throws -> PaginatedResponse<CentralClient>

    // Switches
    func fetchSwitches(site: String?, search: String?, limit: Int, next: String?) async throws -> PaginatedResponse<CentralSwitch>
    func fetchSwitchDetail(serial: String) async throws -> CentralSwitch
    func fetchSwitchVitals(serial: String) async throws -> SwitchVitals
    func fetchSwitchInterfaces(serial: String) async throws -> [SwitchInterface]
    func fetchSwitchVLANs(serial: String) async throws -> [VLAN]
    func fetchPortPower(serial: String) async throws -> [PortPower]
    func fetchTrend(_ chart: TrendChart, from source: TrendSource, period: TrendPeriod) async throws -> Trend
    /// What Central answers about a switch's power and trends, asked several ways, as text to share.
    func switchReport(for sw: CentralSwitch, port: String?) async -> String
    func fetchStackMembers(serial: String) async throws -> [StackMember]

    // Clients
    func fetchClients(site: String?, limit: Int, next: String?) async throws -> PaginatedResponse<CentralClient>
    func fetchClientDetail(macAddress: String) async throws -> CentralClient
    func fetchClientRecord(macAddress: String) async throws -> ClientRecord

    // Alerts
    func fetchAlerts(limit: Int, next: String?, siteId: String?) async throws -> PaginatedResponse<CentralAlert>
    /// Open critical alerts across the network, by the same severities the alert list shows.
    func fetchCriticalAlertCount() async throws -> Int
    /// What Central answers to several ways of asking for the same alerts, as text to share.
    func alertReport(siteId: String) async -> String
    func clearAlert(key: String, reason: AlertClearReason) async throws

    /// Sets an alert aside until a time.
    func deferAlert(key: String, until date: Date) async throws

    // History, newest first
    func fetchEvents(_ context: EventContext, id: String, siteId: String, days: Int) async throws -> [NetworkEvent]
    func fetchRoams(macAddress: String, days: Int) async throws -> [ClientRoam]

    // Actions
    /// Nil if the test hadn't finished when the app stopped checking.
    func runTest(_ kind: DeviceTestKind, on target: DeviceTestTarget, input: String) async throws -> DeviceTestResult?
    func locateSwitch(_ target: PortBounceTarget) async throws
    func disconnectClient(macAddress: String, fromAP serial: String) async throws
    func rebootAP(serial: String) async throws
    func blinkAPLED(serial: String) async throws
    func disconnectAllClientsFromAP(serial: String) async throws
    func bouncePort(_ portId: String, kind: PortBounceKind, on target: PortBounceTarget) async throws -> PortBounceOutcome

    /// Forgets recent answers whose URL contains `fragment`, or all of them, so the next call
    /// really asks Central.
    func expireCache(containing fragment: String?)

    /// Also deletes the copies on disk, for when the account or region changes.
    func forgetEverything()
    /// When the oldest saved answer now on screen was fetched. Nil while Central is answering.
    var savedCopyDate: Date? { get }

    // Settings
    func testConnection() async throws
    func updateBaseURL(_ url: URL)

    // Whole lists, for search
    func fetchAllAPs() async throws -> [AccessPoint]
    func fetchAllSwitches() async throws -> [CentralSwitch]
    func fetchAllClients() async throws -> [CentralClient]
}
