import Foundation
import Combine

@MainActor
final class DashboardViewModel: ObservableObject {
    @Published private(set) var sitesState: LoadState<[Site]> = .idle
    @Published private(set) var alertCounts: AlertSummaryCounts = .empty

    /// Nothing to show and the credentials are missing or refused.
    var needsCredentials: Bool {
        sitesState.error == .unauthorized || sitesState.error == .sessionExpired
    }

    private let client: CentralAPIClientProtocol

    // Site names hidden from the dashboard (compared case-insensitively).
    private let hiddenSiteNames: Set<String> = ["test equipment"]

    init(apiClient: CentralAPIClientProtocol) {
        self.client = apiClient
    }

    /// Runs each time the screen appears: shows a spinner only when there is nothing to show yet.
    func load() async {
        let quietly = sitesState.value != nil
        if !quietly { sitesState = .loading }
        await fetch(quietly: quietly)
    }

    func refresh() async {
        await fetch(quietly: false)
    }

    private func fetch(quietly: Bool) async {
        async let sitesTask = client.fetchSiteHealth()
        async let alertsTask = client.fetchAlerts(limit: 100, next: nil)

        do {
            let sites = try await sitesTask
            let visible = sites.filter { !hiddenSiteNames.contains($0.name.lowercased()) }
            sitesState = .loaded(visible.sorted { $0.healthLevel.sortOrder < $1.healthLevel.sortOrder })
        } catch let error as APIError {
            sitesState.fail(error, quietly: quietly)
        } catch {
            sitesState.fail(.networkError, quietly: quietly)
        }

        if let page = try? await alertsTask {
            alertCounts = AlertSummaryCounts(alerts: page.items.filter { !$0.isCleared })
        }
    }
}

struct AlertSummaryCounts {
    let critical: Int
    let major: Int
    let minor: Int
    let info: Int

    static let empty = AlertSummaryCounts(critical: 0, major: 0, minor: 0, info: 0)

    init(critical: Int, major: Int, minor: Int, info: Int) {
        self.critical = critical
        self.major = major
        self.minor = minor
        self.info = info
    }

    init(alerts: [CentralAlert]) {
        critical = alerts.filter { $0.severity == .critical }.count
        major    = alerts.filter { $0.severity == .major }.count
        minor    = alerts.filter { $0.severity == .minor }.count
        info     = alerts.filter { $0.severity == .info }.count
    }

    var total: Int  { critical + major + minor + info }
    var hasAny: Bool { total > 0 }
}

private extension HealthLevel {
    var sortOrder: Int {
        switch self {
        case .critical: return 0
        case .warning:  return 1
        case .good:     return 2
        }
    }
}
