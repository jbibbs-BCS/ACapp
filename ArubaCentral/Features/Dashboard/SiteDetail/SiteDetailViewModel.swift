import Foundation
import Combine

@MainActor
final class SiteDetailViewModel: ObservableObject {
    @Published private(set) var apsState: LoadState<[AccessPoint]>        = .idle
    @Published private(set) var switchesState: LoadState<[CentralSwitch]> = .idle

    let site: Site
    private let apiClient: CentralAPIClientProtocol
    private let pageSize = 100

    private var apNextCursor:       String? = nil
    private var apHasMore:          Bool    = false
    private var isLoadingMoreAPs:   Bool    = false
    private var hasExtraAPPages:    Bool    = false

    private var switchNextCursor:       String? = nil
    private var switchHasMore:          Bool    = false
    private var isLoadingMoreSwitches:  Bool    = false
    private var hasExtraSwitchPages:    Bool    = false

    init(site: Site, apiClient: CentralAPIClientProtocol) {
        self.site      = site
        self.apiClient = apiClient
    }

    /// Runs each time the screen appears: shows a spinner only when there is nothing to show yet.
    /// A list scrolled past its first page is left alone, since reloading would cut it back to page one.
    func load() async {
        async let apsTask: Void      = loadAPs()
        async let switchesTask: Void = loadSwitches()
        await apsTask
        await switchesTask
    }

    private func loadAPs() async {
        let quietly = apsState.value != nil
        if quietly && hasExtraAPPages { return }
        if !quietly { apsState = .loading }
        await fetchAPs(next: nil, appending: false, quietly: quietly)
    }

    private func loadSwitches() async {
        let quietly = switchesState.value != nil
        if quietly && hasExtraSwitchPages { return }
        if !quietly { switchesState = .loading }
        await fetchSwitches(next: nil, appending: false, quietly: quietly)
    }

    func refresh() async {
        apNextCursor     = nil
        switchNextCursor = nil
        async let apsTask      = fetchAPs(next: nil, appending: false)
        async let switchesTask = fetchSwitches(next: nil, appending: false)
        await apsTask
        await switchesTask
    }

    func loadNextAPPage() async {
        guard apHasMore, !isLoadingMoreAPs else { return }
        isLoadingMoreAPs = true
        defer { isLoadingMoreAPs = false }
        await fetchAPs(next: apNextCursor, appending: true)
    }

    func loadNextSwitchPage() async {
        guard switchHasMore, !isLoadingMoreSwitches else { return }
        isLoadingMoreSwitches = true
        defer { isLoadingMoreSwitches = false }
        await fetchSwitches(next: switchNextCursor, appending: true)
    }

    // MARK: - Private fetch

    private func fetchAPs(next: String?, appending: Bool, quietly: Bool = false) async {
        do {
            let page = try await apiClient.fetchAPs(site: site.name, search: nil,
                                                    limit: pageSize, next: next)
            apNextCursor = page.next
            apHasMore    = page.hasMore
            hasExtraAPPages = appending

            if appending, case .loaded(let existing) = apsState {
                apsState = .loaded(existing + page.items)
            } else {
                apsState = .loaded(page.items)
            }
        } catch let error as APIError {
            if !appending { apsState.fail(error, quietly: quietly) }
        } catch {
            if !appending { apsState.fail(.networkError, quietly: quietly) }
        }
    }

    private func fetchSwitches(next: String?, appending: Bool, quietly: Bool = false) async {
        do {
            let page = try await apiClient.fetchSwitches(site: site.name, search: nil,
                                                         limit: pageSize, next: next)
            switchNextCursor = page.next
            switchHasMore    = page.hasMore
            hasExtraSwitchPages = appending

            let switches: [CentralSwitch]
            if appending, case .loaded(let existing) = switchesState {
                switches = existing + page.items
            } else {
                switches = page.items
            }
            // Sort switches by hostname (natural order, e.g. SW-2 before SW-10).
            let sorted = switches.sorted {
                $0.name.localizedStandardCompare($1.name) == .orderedAscending
            }
            switchesState = .loaded(sorted)
        } catch let error as APIError {
            if !appending { switchesState.fail(error, quietly: quietly) }
        } catch {
            if !appending { switchesState.fail(.networkError, quietly: quietly) }
        }
    }
}
