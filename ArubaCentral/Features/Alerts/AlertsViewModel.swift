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

    /// Alerts cleared here. Central's site summary was read before that, so it still counts them.
    private var clearedCount = 0

    /// How many alerts Central's site summary counts that this list lacks. 0 until every page is in.
    func missingCount(expected: Int) -> Int {
        guard case .loaded = alertsState, !hasMore else { return 0 }
        return max(0, expected - unacknowledgedCount - clearedCount)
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
        client.expireCache(containing: "/network-notifications/")
        nextCursor = nil
        await fetchAlerts(next: nil, appending: false)
    }

    func loadNextPage() async {
        guard hasMore, !isLoadingMore else { return }
        isLoadingMore = true
        defer { isLoadingMore = false }
        await fetchAlerts(next: nextCursor, appending: true)
    }

    /// The devices an alert's text names. The lists are usually cached, so this rarely costs a call.
    func devices(for alert: CentralAlert) async -> [SearchResult] {
        guard let text = alert.description else { return [] }
        async let accessPoints = client.fetchAllAPs()
        async let switches = client.fetchAllSwitches()
        guard let lists = try? await (accessPoints, switches) else { return [] }
        return AlertDeviceMatcher.devices(in: text, accessPoints: lists.0, switches: lists.1)
    }

    func acknowledge(alertId: String, reason: AlertClearReason) async {
        await act(on: alertId, verb: "clear") { key in
            try await self.client.clearAlert(key: key, reason: reason)
            self.clearedCount += 1
            self.update(alertId) { $0.with(status: "Cleared", clearedReason: reason.rawValue) }
        }
    }

    func postpone(alertId: String, until date: Date) async {
        await act(on: alertId, verb: "defer") { key in
            try await self.client.deferAlert(key: key, until: date)
            self.update(alertId) { $0.with(status: "Deferred") }
        }
    }

    private func act(on alertId: String, verb: String, _ action: (String) async throws -> Void) async {
        guard case .loaded(let loaded) = alertsState,
              let target = loaded.first(where: { $0.id == alertId }) else { return }
        guard let key = target.key else {
            actionError = .actionFailed("Central didn't provide the key needed to \(verb) this alert.")
            return
        }
        // Central acts by key. HPE's sample data shows two alerts sharing one, so never
        // change more than the alert the user picked.
        guard !loaded.contains(where: { $0.id != alertId && $0.key == key && !$0.isCleared }) else {
            actionError = .actionFailed("Other active alerts share this alert's key, so this would \(verb) "
                + "them too. Do it in Central instead.")
            return
        }
        do {
            try await action(key)
        } catch let error as APIError {
            actionError = error
        } catch {
            actionError = .networkError
        }
    }

    /// Changes the loaded copy, without downloading the list again.
    private func update(_ alertId: String, _ change: (CentralAlert) -> CentralAlert) {
        guard case .loaded(let alerts) = alertsState else { return }
        alertsState = .loaded(alerts.map { $0.id == alertId ? change($0) : $0 })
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
