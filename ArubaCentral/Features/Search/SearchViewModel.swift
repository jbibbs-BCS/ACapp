import Combine
import Foundation

/// One search across sites, access points, switches and clients. The lists are downloaded once and
/// kept for a few minutes; typing only filters what is already here.
@MainActor
final class SearchViewModel: ObservableObject {
    @Published var query = ""
    @Published private(set) var matches: [SearchIndex.Matches] = []
    @Published private(set) var isLoadingDevices = false
    /// Clients are the longest list, so they arrive after everything else is searchable.
    @Published private(set) var isLoadingClients = false
    @Published private(set) var error: APIError?
    @Published private(set) var clientsError: APIError?

    var isLoading: Bool { isLoadingDevices || isLoadingClients }
    var hasQuery: Bool { trimmedQuery.count >= 2 }

    private let apiClient: CentralAPIClientProtocol
    private let now: () -> Date
    private let lifetime: TimeInterval = 300
    private var index = SearchIndex()
    private var loadedAt: Date?
    private var loadTask: Task<Void, Never>?
    private var lookupTask: Task<Void, Never>?
    private var cancellables = Set<AnyCancellable>()

    private var trimmedQuery: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    init(apiClient: CentralAPIClientProtocol, now: @escaping () -> Date = Date.init) {
        self.apiClient = apiClient
        self.now = now
        $query
            .removeDuplicates()
            .debounce(for: .milliseconds(200), scheduler: RunLoop.main)
            .sink { [weak self] _ in self?.updateMatches() }
            .store(in: &cancellables)
    }

    /// Call when search appears. Leaving the tab doesn't cancel the download.
    func prepare() {
        if let loadedAt, now().timeIntervalSince(loadedAt) < lifetime { return }
        guard loadTask == nil else { return }
        loadTask = Task { [weak self] in
            await self?.load()
            self?.loadTask = nil
        }
    }

    /// Searches for a scanned code if it names a known device or client.
    func accept(scanned code: String) -> Bool {
        guard let match = DeviceCode.candidates(in: code).first(where: { !index.matches(for: $0).isEmpty }) else { return false }
        query = match
        return true
    }

    func refresh() async {
        apiClient.expireCache(containing: nil)
        loadedAt = nil
        prepare()
        await loadTask?.value
    }

    private func load() async {
        isLoadingDevices = true
        isLoadingClients = true
        error = nil
        clientsError = nil
        defer {
            isLoadingDevices = false
            isLoadingClients = false
        }

        do {
            async let sites = apiClient.fetchSiteHealth()
            async let aps = apiClient.fetchAllAPs()
            async let switches = apiClient.fetchAllSwitches()
            let devices = try await (sites, aps, switches)
            index.setSites(devices.0)
            index.setAccessPoints(devices.1)
            index.setSwitches(devices.2)
        } catch {
            self.error = error as? APIError ?? .networkError
            return
        }
        isLoadingDevices = false
        updateMatches()

        do {
            index.setClients(try await apiClient.fetchAllClients())
            loadedAt = now()
        } catch {
            clientsError = error as? APIError ?? .networkError
        }
        isLoadingClients = false
        updateMatches()
    }

    private func updateMatches() {
        lookupTask?.cancel()
        guard hasQuery else {
            matches = []
            return
        }
        matches = index.matches(for: query)
        lookUpMACIfNeeded()
    }

    /// A full MAC address can be asked for directly, without waiting for the client list.
    private func lookUpMACIfNeeded() {
        let mac = trimmedQuery
        guard isLoadingClients || clientsError != nil, ClientSearchMatcher.isCompleteMAC(mac),
              !matches.contains(where: { $0.group == .clients }) else { return }
        lookupTask = Task { [weak self] in
            guard let client = try? await self?.apiClient.fetchClientDetail(macAddress: mac) else { return }
            guard let self, !Task.isCancelled, self.trimmedQuery == mac,
                  !self.matches.contains(where: { $0.group == .clients }) else { return }
            self.matches.append(.init(group: .clients, results: [.client(client)], total: 1))
        }
    }
}
