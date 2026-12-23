import Combine
import Foundation

@MainActor
final class DashboardViewModel: ObservableObject {
    @Published private(set) var sitesState: LoadState<[Site]> = .idle
    @Published private(set) var updatedAt: Date?
    @Published private var downBySite: [String: Int]?
    @Published private var criticalAlerts: Int?
    private var accessPointTallies: [String: StatusSnapshot.Tally] = [:]
    private var switchTallies: [String: StatusSnapshot.Tally] = [:]
    /// For the widget. Set only when every number is fresh.
    @Published private(set) var snapshot: StatusSnapshot?

    /// Nothing to show and the credentials are missing or refused.
    var needsCredentials: Bool {
        sitesState.error == .unauthorized || sitesState.error == .sessionExpired
    }

    var summary: NetworkSummary {
        NetworkSummary(sites: sitesState.value ?? [], downBySite: downBySite, criticalAlerts: criticalAlerts)
    }

    private let client: CentralAPIClientProtocol
    private let now: () -> Date

    // Site names hidden from the dashboard (compared case-insensitively).
    private let hiddenSiteNames = StatusSnapshot.hiddenSites

    init(apiClient: CentralAPIClientProtocol, now: @escaping () -> Date = Date.init) {
        self.client = apiClient
        self.now = now
    }

    /// Runs each time the screen appears: shows a spinner only when there is nothing to show yet.
    func load() async {
        let quietly = sitesState.value != nil
        if !quietly { sitesState = .loading }
        await fetch(quietly: quietly)
    }

    func refresh() async {
        client.expireCache(containing: nil)
        await fetch(quietly: false)
    }

    private func fetch(quietly: Bool) async {
        do {
            let sites = try await client.fetchSiteHealth()
            sitesState = .loaded(sites.filter { !hiddenSiteNames.contains($0.name.lowercased()) })
            updatedAt = client.savedCopyDate ?? now()
        } catch let error as APIError {
            sitesState.fail(error, quietly: quietly)
            return
        } catch {
            sitesState.fail(.networkError, quietly: quietly)
            return
        }
        async let down = countDownDevices()
        async let critical: Void = countCriticalAlerts()
        let (hasFreshDown, _) = await (down, critical)
        if hasFreshDown, client.savedCopyDate == nil { takeSnapshot() }
    }

    private func takeSnapshot() {
        guard let sites = sitesState.value, let criticalAlerts else { return }
        let lines = sites.map {
            StatusSnapshot.SiteLine(name: $0.name, healthPct: $0.healthPct,
                                    accessPoints: accessPointTallies[$0.name] ?? .init(),
                                    switches: switchTallies[$0.name] ?? .init())
        }
        snapshot = StatusSnapshot(date: now(), sites: lines, clients: sites.reduce(0) { $0 + $1.clientCount },
                                  critical: criticalAlerts)
    }

    /// Shows no number rather than an old one if this fails.
    private func countCriticalAlerts() async {
        let count = try? await client.fetchCriticalAlertCount()
        if !Task.isCancelled { criticalAlerts = count }
    }

    /// Site health scores rate how well devices run, not whether they are online, so the number
    /// down comes from the devices themselves. If that fails, the last known count stays and this
    /// returns false.
    private func countDownDevices() async -> Bool {
        async let aps = client.fetchAllAPs()
        async let switches = client.fetchAllSwitches()
        guard let lists = try? await (aps, switches) else { return false }
        let down = lists.0.filter { $0.status == .down }.compactMap(\.siteName)
            + lists.1.filter { $0.status == .down }.compactMap(\.siteName)
        downBySite = Dictionary(grouping: down, by: { $0 }).mapValues(\.count)
        accessPointTallies = Self.tally(lists.0.map { ($0.siteName, $0.status) })
        switchTallies = Self.tally(lists.1.map { ($0.siteName, $0.status) })
        return true
    }

    private static func tally(_ devices: [(site: String?, status: DeviceStatus)]) -> [String: StatusSnapshot.Tally] {
        var result: [String: StatusSnapshot.Tally] = [:]
        for device in devices {
            guard let site = device.site else { continue }
            result[site, default: .init()].add(isUp: device.status == .up, isDown: device.status == .down)
        }
        return result
    }
}
