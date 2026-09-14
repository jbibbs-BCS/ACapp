import Combine
import Foundation

@MainActor
final class ClientSearchViewModel: ObservableObject {
    @Published var query = ""
    @Published private(set) var results: LoadState<[CentralClient]> = .idle

    private enum ScopeKey: Hashable {
        case global
        case site(String)
    }

    private struct CacheEntry {
        let clients: [CentralClient]
        let fetchedAt: Date
    }

    private let apiClient: CentralAPIClientProtocol
    private let now: () -> Date
    private let cacheLifetime: TimeInterval = 300
    private var scope: ScopeKey = .global
    private var cache: [ScopeKey: CacheEntry] = [:]
    private var searchTask: Task<Void, Never>?
    private var cancellables = Set<AnyCancellable>()

    init(
        apiClient: CentralAPIClientProtocol,
        now: @escaping () -> Date = Date.init
    ) {
        self.apiClient = apiClient
        self.now = now
        setupDebounce()
    }

    func setScope(siteName: String?) {
        searchTask?.cancel()
        scope = siteName.map(ScopeKey.site) ?? .global
        query = ""
        results = .idle
    }

    func refresh() async {
        searchTask?.cancel()
        let currentScope = scope
        let currentQuery = query
        cache.removeValue(forKey: currentScope)
        guard isSearchable(currentQuery) else {
            results = .idle
            return
        }

        await search(query: currentQuery, scope: currentScope, forceRefresh: true)
    }

    func clear() {
        searchTask?.cancel()
        query = ""
        results = .idle
    }

    private func setupDebounce() {
        $query
            .removeDuplicates()
            .debounce(for: .milliseconds(400), scheduler: RunLoop.main)
            .sink { [weak self] query in
                self?.handleQueryChange(query)
            }
            .store(in: &cancellables)
    }

    private func handleQueryChange(_ query: String) {
        searchTask?.cancel()
        guard isSearchable(query) else {
            results = .idle
            return
        }

        let searchScope = scope
        searchTask = Task { [weak self] in
            await self?.search(query: query, scope: searchScope, forceRefresh: false)
        }
    }

    private func search(query: String, scope: ScopeKey, forceRefresh: Bool) async {
        guard !Task.isCancelled else { return }

        if ClientSearchMatcher.isCompleteMAC(query) {
            do {
                let client = try await apiClient.fetchClientDetail(
                    macAddress: ClientSearchMatcher.normalizedMAC(query)
                )
                guard !Task.isCancelled, isCurrent(query: query, scope: scope) else { return }

                if clientMatchesScope(client, scope: scope) {
                    results = .loaded([client])
                    return
                }
            } catch let error as APIError where error == .serverError(404) {
                // A stale or disconnected client may still be available in the scoped list.
            } catch let error as APIError {
                guard !Task.isCancelled, isCurrent(query: query, scope: scope) else { return }
                results = .error(error)
                return
            } catch {
                guard !Task.isCancelled, isCurrent(query: query, scope: scope) else { return }
                results = .error(.unknown(error.localizedDescription))
                return
            }
        }

        do {
            let clients = try await clientsForScope(scope, forceRefresh: forceRefresh)
            guard !Task.isCancelled, isCurrent(query: query, scope: scope) else { return }
            results = .loaded(ClientSearchMatcher.rankedMatches(for: query, in: clients))
        } catch let error as APIError {
            guard !Task.isCancelled, isCurrent(query: query, scope: scope) else { return }
            if let cached = validCache(for: scope) {
                results = .loaded(ClientSearchMatcher.rankedMatches(for: query, in: cached.clients))
            } else {
                results = .error(error)
            }
        } catch {
            guard !Task.isCancelled, isCurrent(query: query, scope: scope) else { return }
            if let cached = validCache(for: scope) {
                results = .loaded(ClientSearchMatcher.rankedMatches(for: query, in: cached.clients))
            } else {
                results = .error(.unknown(error.localizedDescription))
            }
        }
    }

    private func clientsForScope(_ scope: ScopeKey, forceRefresh: Bool) async throws -> [CentralClient] {
        if !forceRefresh, let cached = validCache(for: scope) {
            return cached.clients
        }

        results = .loading
        var clients: [CentralClient] = []
        var next: String?
        repeat {
            try Task.checkCancellation()
            let page = try await apiClient.fetchClients(
                site: siteName(for: scope),
                limit: 1_000,
                next: next
            )
            try Task.checkCancellation()
            clients.append(contentsOf: page.items)
            next = page.next
        } while next != nil

        cache[scope] = CacheEntry(clients: clients, fetchedAt: now())
        return clients
    }

    private func validCache(for scope: ScopeKey) -> CacheEntry? {
        guard let entry = cache[scope], now().timeIntervalSince(entry.fetchedAt) < cacheLifetime else {
            return nil
        }
        return entry
    }

    private func siteName(for scope: ScopeKey) -> String? {
        if case .site(let siteName) = scope { return siteName }
        return nil
    }

    private func clientMatchesScope(_ client: CentralClient, scope: ScopeKey) -> Bool {
        guard case .site(let siteName) = scope else { return true }
        return client.siteName == siteName
    }

    private func isCurrent(query: String, scope: ScopeKey) -> Bool {
        self.query == query && self.scope == scope
    }

    private func isSearchable(_ query: String) -> Bool {
        query.trimmingCharacters(in: .whitespacesAndNewlines).count >= 2
    }
}
