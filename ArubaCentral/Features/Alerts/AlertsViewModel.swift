import Foundation
import Combine

@MainActor
final class AlertsViewModel: ObservableObject {
    @Published private(set) var alertsState: LoadState<[CentralAlert]> = .idle
    @Published var actionError: APIError? = nil

    private let client: CentralAPIClientProtocol
    /// Limits the list to one site.
    private let siteId: String?
    private let pageSize = 100
    private var nextCursor: String? = nil
    @Published private var hasMore = false
    var canLoadMore: Bool { hasMore }
    private var isLoadingMore = false

    var unacknowledgedCount: Int {
        guard case .loaded(let alerts) = alertsState else { return 0 }
        return alerts.filter { !$0.isCleared }.count
    }

    /// Severities of alerts cleared here since Central's site summary was last read.
    private var clearedSinceSummary: [AlertSeverity] = []

    func siteSummaryUpdated() { clearedSinceSummary = [] }

    /// How many alerts Central's site summary counts that this list lacks. 0 until every page is in.
    func missingCount(expected: Int, severity: AlertSeverity?) -> Int {
        guard case .loaded(let alerts) = alertsState, !hasMore else { return 0 }
        let listed = alerts.filter { !$0.isCleared }.map(\.severity) + clearedSinceSummary
        return max(0, expected - listed.filter { severity == nil || $0 == severity }.count)
    }

    init(apiClient: CentralAPIClientProtocol, siteId: String? = nil) {
        self.client = apiClient
        self.siteId = siteId
    }

    /// The loaded copy of an alert, which reflects an acknowledge; the given one if it isn't loaded.
    func current(_ alert: CentralAlert) -> CentralAlert {
        alertsState.value?.first { $0.id == alert.id } ?? alert
    }

    /// Runs each time the screen appears: shows a spinner only when there is nothing to show yet.
    func load() async {
        let quietly = alertsState.value != nil
        if !quietly { alertsState = .loading }
        await fetchAlerts(next: nil, appending: false, quietly: quietly)
    }

    func refresh() async {
        nextCursor = nil
        await fetchAlerts(next: nil, appending: false)
    }

    func loadNextPage() async {
        guard hasMore, !isLoadingMore else { return }
        isLoadingMore = true
        defer { isLoadingMore = false }
        await fetchAlerts(next: nextCursor, appending: true)
    }

    func acknowledge(alertId: String, reason: AlertClearReason) async {
        guard case .loaded(let loaded) = alertsState,
              let target = loaded.first(where: { $0.id == alertId }) else { return }
        guard let key = target.key else {
            actionError = .actionFailed("Central didn't provide the key needed to clear this alert.")
            return
        }
        // Central clears by key. HPE's sample data shows two alerts sharing one, so never
        // clear more than the alert the user picked.
        guard !loaded.contains(where: { $0.id != alertId && $0.key == key && !$0.isCleared }) else {
            actionError = .actionFailed("Other active alerts share this alert's key, so clearing it here "
                + "would clear them too. Clear it in Central instead.")
            return
        }
        do {
            try await client.clearAlert(key: key, reason: reason)
            clearedSinceSummary.append(target.severity)
            // Update locally — mark as cleared without a full refetch
            if case .loaded(let alerts) = alertsState {
                let updated = alerts.map { alert in
                    guard alert.id == alertId else { return alert }
                    return CentralAlert(id: alert.id, key: alert.key, name: alert.name,
                                        severity: alert.severity,
                                        description: alert.description,
                                        deviceSerial: alert.deviceSerial,
                                        siteName: alert.siteName,
                                        createdAt: alert.createdAt,
                                        isCleared: true,
                                        category: alert.category,
                                        deviceType: alert.deviceType,
                                        priority: alert.priority,
                                        status: "Cleared",
                                        clearedReason: reason.rawValue,
                                        updatedAt: alert.updatedAt)
                }
                alertsState = .loaded(updated)
            }
        } catch let error as APIError {
            actionError = error
        } catch {
            actionError = .networkError
        }
    }

    private func fetchAlerts(next: String?, appending: Bool, quietly: Bool = false) async {
        do {
            let page = try await client.fetchAlerts(limit: pageSize, next: next, siteId: siteId)
            self.nextCursor = page.next
            self.hasMore    = page.hasMore

            if appending, case .loaded(let existing) = alertsState {
                alertsState = .loaded(existing + page.items)
            } else {
                alertsState = .loaded(page.items)
            }
        } catch let error as APIError {
            if !appending { alertsState.fail(error, quietly: quietly) } else if !Task.isCancelled { hasMore = false }
        } catch {
            if !appending { alertsState.fail(.networkError, quietly: quietly) } else if !Task.isCancelled { hasMore = false }
        }
    }
}
