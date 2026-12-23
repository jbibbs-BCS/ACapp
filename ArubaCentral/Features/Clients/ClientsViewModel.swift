import Foundation
import Combine

@MainActor
final class ClientsViewModel: ObservableObject {
    @Published private(set) var clientsState: LoadState<[CentralClient]> = .idle
    @Published var selectedSite: String? = nil
    @Published private(set) var sites: [String] = []

    private let client: CentralAPIClientProtocol
    private let pageSize = 1_000

    var wirelessClients: [CentralClient] {
        guard case .loaded(let items) = clientsState else { return [] }
        return items.filter { $0.connectionType == .wireless }
    }

    var wiredClients: [CentralClient] {
        guard case .loaded(let items) = clientsState else { return [] }
        return items.filter { $0.connectionType == .wired }
    }

    init(apiClient: CentralAPIClientProtocol) {
        self.client = apiClient
    }

    func loadSites() async {
        guard sites.isEmpty else { return }
        if let fetched = try? await client.fetchSiteHealth() {
            sites = fetched.map { $0.name }.sorted()
        }
    }

    func selectSite(_ site: String?) async {
        selectedSite = site
        guard let site else { clientsState = .idle; return }
        clientsState = .loading
        await fetchClients(site: site, showingPages: true)
    }

    /// Keeps the list on screen until the new one is complete: removing it mid-refresh makes
    /// SwiftUI cancel the refresh.
    func refresh() async {
        client.expireCache(containing: "/v1/clients")
        guard let site = selectedSite, clientsState.value != nil else {
            await selectSite(selectedSite)
            return
        }
        await fetchClients(site: site, showingPages: false)
    }

    private func fetchClients(site: String, showingPages: Bool) async {
        var all: [CentralClient] = []
        var cursor: String? = nil
        do {
            repeat {
                let page = try await client.fetchClients(site: site, limit: pageSize, next: cursor)
                all.append(contentsOf: page.items)
                guard selectedSite == site else { return }
                cursor = page.next
                if showingPages || cursor == nil { clientsState = .loaded(all) }
            } while cursor != nil
        } catch let error as APIError {
            if selectedSite == site, all.isEmpty || !showingPages { clientsState = .error(error) }
        } catch {
            if selectedSite == site, all.isEmpty || !showingPages { clientsState = .error(.networkError) }
        }
    }
}
