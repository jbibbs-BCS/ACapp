@preconcurrency import Foundation
import Combine

// MARK: - DeviceFilterType

enum DeviceFilterType: String, CaseIterable, Identifiable, Equatable {
    case all     = "All"
    case ap      = "APs"
    case switch_ = "Switches"
    var id: String { rawValue }
}

// MARK: - DeviceItem (enum — wraps AP or Switch)

enum DeviceItem: Identifiable {
    case ap(AccessPoint)
    case switch_(CentralSwitch)
    case stack(SwitchStack)

    var id: String {
        switch self {
        case .ap(let ap):      return ap.serial
        case .switch_(let sw): return sw.serial
        case .stack(let s):    return "stack-\(s.stackId)"
        }
    }

    var serial: String {
        switch self {
        case .ap(let ap):      return ap.serial
        case .switch_(let sw): return sw.serial
        case .stack(let s):    return s.representative.serial
        }
    }

    var name: String {
        switch self {
        case .ap(let ap):      return ap.name
        case .switch_(let sw): return sw.name
        case .stack(let s):    return s.name
        }
    }

    var model: String {
        switch self {
        case .ap(let ap):      return ap.model
        case .switch_(let sw): return sw.model
        case .stack(let s):    return s.model
        }
    }

    var status: DeviceStatus {
        switch self {
        case .ap(let ap):      return ap.status
        case .switch_(let sw): return sw.status
        case .stack(let s):    return s.status
        }
    }

    var uptime: Int? {
        switch self {
        case .ap(let ap):      return ap.uptime
        case .switch_(let sw): return sw.uptime
        case .stack:           return nil
        }
    }

    var siteName: String? {
        switch self {
        case .ap(let ap):      return ap.siteName
        case .switch_(let sw): return sw.siteName
        case .stack(let s):    return s.siteName
        }
    }

    /// Convenience for filter comparisons in tests
    var deviceType: DeviceFilterType {
        switch self {
        case .ap:      return .ap
        case .switch_: return .switch_
        case .stack:   return .switch_
        }
    }
}

// MARK: - DevicesViewModel

@MainActor
final class DevicesViewModel: ObservableObject {
    @Published private(set) var devicesState: LoadState<[DeviceItem]> = .idle
    @Published var filterType: DeviceFilterType = .all {
        didSet { applyFilter() }
    }
    @Published var selectedSite: String? = nil

    let apiClient: CentralAPIClientProtocol
    private var allItems: [DeviceItem] = []
    private let pageSize = 1_000
    // Same bound as the search paginators (A-4): never follow a `next` cursor forever.
    private let maxPages = 50

    init(apiClient: CentralAPIClientProtocol) {
        self.apiClient = apiClient
    }

    // MARK: - Load

    /// Runs each time the screen appears: shows a spinner only when there is nothing to show yet.
    func load() async {
        let quietly = devicesState.value != nil
        if !quietly { devicesState = .loading }
        await fetch(quietly: quietly)
    }

    /// Keeps the list on screen: removing it mid-refresh makes SwiftUI cancel the refresh.
    func refresh() async { await fetch(quietly: false) }

    private func fetch(quietly: Bool) async {
        do {
            async let allAPs      = fetchAllAPs()
            async let allSwitches = fetchAllSwitches()
            let (aps, switches) = try await (allAPs, allSwitches)

            // Build list: APs first, then switches — stacked members collapsed into one row per stack.
            var items: [DeviceItem] = aps.map { .ap($0) }
            var switchItems: [DeviceItem] = []
            for entry in switches.groupedIntoStacks() {
                switch entry {
                case .standalone(let sw): switchItems.append(.switch_(sw))
                case .stack(let stack):   switchItems.append(.stack(stack))
                }
            }
            // Sort switches by hostname (natural order, e.g. SW-2 before SW-10).
            switchItems.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            items.append(contentsOf: switchItems)

            allItems = items
            applyFilter()
        } catch let error as APIError {
            devicesState.fail(error, quietly: quietly)
        } catch {
            devicesState.fail(.networkError, quietly: quietly)
        }
    }

    private func fetchAllAPs() async throws -> [AccessPoint] {
        var all: [AccessPoint] = []
        var cursor: String?
        var pages = 0
        repeat {
            let page = try await apiClient.fetchAPs(site: selectedSite, search: nil,
                                                    limit: pageSize, next: cursor)
            all.append(contentsOf: page.items)
            cursor = page.hasMore ? page.next : nil
            pages += 1
        } while cursor != nil && pages < maxPages
        return all
    }

    private func fetchAllSwitches() async throws -> [CentralSwitch] {
        var all: [CentralSwitch] = []
        var cursor: String?
        var pages = 0
        repeat {
            let page = try await apiClient.fetchSwitches(site: selectedSite, search: nil,
                                                         limit: pageSize, next: cursor)
            all.append(contentsOf: page.items)
            cursor = page.hasMore ? page.next : nil
            pages += 1
        } while cursor != nil && pages < maxPages
        return all
    }

    // MARK: - Phase 10 helpers

    func devices(forSite siteID: String) -> [DeviceItem] {
        allItems.filter { $0.siteName == siteID }
    }

    func device(withSerial serial: String) -> DeviceItem? {
        // For a stack, `serial` is the representative (conductor) serial.
        allItems.first { $0.serial == serial }
    }

    // MARK: - Private

    private func applyFilter() {
        let filtered: [DeviceItem]
        switch filterType {
        case .all:     filtered = allItems
        case .ap:      filtered = allItems.filter { $0.deviceType == .ap }
        case .switch_: filtered = allItems.filter { $0.deviceType == .switch_ }
        }
        devicesState = .loaded(filtered)
    }
}
