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

    /// Physical devices offline: a stack counts each member.
    var downCount: Int {
        switch self {
        case .ap, .switch_:  return status == .down ? 1 : 0
        case .stack(let s):  return s.members.filter { $0.status == .down }.count
        }
    }

    /// Physical devices online, counted the same way. Unknown ones are in neither count.
    var upCount: Int {
        switch self {
        case .ap, .switch_:  return status == .up ? 1 : 0
        case .stack(let s):  return s.members.filter { $0.status == .up }.count
        }
    }

    var deviceCount: Int {
        if case .stack(let s) = self { return s.memberCount }
        return 1
    }

    /// What opening this row leads to.
    var target: SearchResult {
        switch self {
        case .ap(let ap):      return .ap(ap)
        case .switch_(let sw): return .switch_(sw)
        case .stack(let s):    return .switch_(s.representative)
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

    var deviceType: DeviceFilterType {
        switch self {
        case .ap:      return .ap
        case .switch_: return .switch_
        case .stack:   return .switch_
        }
    }
}

// MARK: - Filter

struct DeviceFilter: Equatable {
    var site: String?
    var type = DeviceFilterType.all
    var onlyDown = false

    func includes(_ item: DeviceItem) -> Bool {
        (site == nil || item.siteName == site)
            && (type == .all || item.deviceType == type)
            && (!onlyDown || item.downCount > 0)
    }
}

struct DeviceGroup: Identifiable {
    let status: DeviceStatus
    let items: [DeviceItem]

    var id: String { status.rawValue }
}

extension Array where Element == DeviceItem {
    var downCount: Int { reduce(0) { $0 + $1.downCount } }
    var upCount: Int { reduce(0) { $0 + $1.upCount } }
    var deviceCount: Int { reduce(0) { $0 + $1.deviceCount } }

    /// Problems first, then anything unknown, then everything working.
    var groupedByStatus: [DeviceGroup] {
        [DeviceStatus.down, .unknown, .up].compactMap { status in
            let items = filter { $0.status == status }
            return items.isEmpty ? nil : DeviceGroup(status: status, items: items)
        }
    }
}

// MARK: - Loading

@MainActor
enum DeviceList {
    private static let pageSize = 1_000
    // Same bound as the search paginators (A-4): never follow a `next` cursor forever.
    private static let maxPages = 50

    static func expire(in client: CentralAPIClientProtocol) {
        client.expireCache(containing: "/v1/aps")
        client.expireCache(containing: "/v1/switches")
    }

    /// Every AP and switch, stacks as one item, each kind in natural name order. A site's devices
    /// are picked from the whole list, which other pages have usually just loaded.
    static func load(from client: CentralAPIClientProtocol, site: String? = nil) async throws -> [DeviceItem] {
        async let allAPs = fetchAPs(client)
        async let allSwitches = fetchSwitches(client)
        var (aps, switches) = try await (allAPs, allSwitches)
        if let site {
            aps = aps.filter { $0.siteName == site }
            switches = switches.filter { $0.siteName == site }
        }
        let switchItems = switches.groupedIntoStacks().map { entry -> DeviceItem in
            switch entry {
            case .standalone(let sw): return .switch_(sw)
            case .stack(let stack):   return .stack(stack)
            }
        }
        return byName(aps.map { .ap($0) }) + byName(switchItems)
    }

    private static func byName(_ items: [DeviceItem]) -> [DeviceItem] {
        items.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    private static func fetchAPs(_ client: CentralAPIClientProtocol) async throws -> [AccessPoint] {
        var all: [AccessPoint] = []
        var cursor: String?
        var pages = 0
        repeat {
            let page = try await client.fetchAPs(site: nil, search: nil, limit: pageSize, next: cursor)
            all.append(contentsOf: page.items)
            cursor = page.hasMore ? page.next : nil
            pages += 1
        } while cursor != nil && pages < maxPages
        return all
    }

    private static func fetchSwitches(_ client: CentralAPIClientProtocol) async throws -> [CentralSwitch] {
        var all: [CentralSwitch] = []
        var cursor: String?
        var pages = 0
        repeat {
            let page = try await client.fetchSwitches(site: nil, search: nil, limit: pageSize, next: cursor)
            all.append(contentsOf: page.items)
            cursor = page.hasMore ? page.next : nil
            pages += 1
        } while cursor != nil && pages < maxPages
        return all
    }
}

// MARK: - DevicesViewModel

@MainActor
final class DevicesViewModel: ObservableObject {
    /// Every device. Filtering happens on the way to the screen, so it needs no download.
    @Published private(set) var devicesState: LoadState<[DeviceItem]> = .idle

    let apiClient: CentralAPIClientProtocol

    init(apiClient: CentralAPIClientProtocol) {
        self.apiClient = apiClient
    }

    /// Runs each time the screen appears: shows a spinner only when there is nothing to show yet.
    func load() async {
        let quietly = devicesState.value != nil
        if !quietly { devicesState = .loading }
        await fetch(quietly: quietly)
    }

    /// Keeps the list on screen: removing it mid-refresh makes SwiftUI cancel the refresh.
    func refresh() async {
        DeviceList.expire(in: apiClient)
        await fetch(quietly: false)
    }

    private func fetch(quietly: Bool) async {
        do {
            devicesState = .loaded(try await DeviceList.load(from: apiClient))
        } catch let error as APIError {
            devicesState.fail(error, quietly: quietly)
        } catch {
            devicesState.fail(.networkError, quietly: quietly)
        }
    }

    /// Sites with devices, for the site picker. Counts follow the type filter but not the others.
    func siteOptions(type: DeviceFilterType) -> [SiteOption] {
        let items = (devicesState.value ?? []).filter { DeviceFilter(type: type).includes($0) }
        return Dictionary(grouping: items.filter { $0.siteName != nil }, by: { $0.siteName! })
            .map { SiteOption(name: $0.key, count: $0.value.deviceCount, down: $0.value.downCount) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
}
