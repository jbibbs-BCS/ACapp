import Combine
import Foundation

@MainActor
final class SiteDetailViewModel: ObservableObject {
    @Published private(set) var site: Site
    @Published private(set) var devicesState: LoadState<[DeviceItem]> = .idle

    private let apiClient: CentralAPIClientProtocol

    init(site: Site, apiClient: CentralAPIClientProtocol) {
        self.site = site
        self.apiClient = apiClient
    }

    private var devices: [DeviceItem] { devicesState.value ?? [] }
    var accessPoints: [DeviceItem] { devices.filter { $0.deviceType == .ap } }
    var switches: [DeviceItem] { devices.filter { $0.deviceType == .switch_ } }
    /// Offline devices, including stacks with a member down.
    var down: [DeviceItem] { devices.filter { $0.downCount > 0 } }

    /// Nil until the devices have loaded.
    var downCount: Int? { devicesState.value?.downCount }
    var upCount: Int? { devicesState.value?.upCount }

    /// Runs each time the screen appears: shows a spinner only when there is nothing to show yet.
    func load() async {
        let quietly = devicesState.value != nil
        if !quietly { devicesState = .loading }
        await fetchDevices(quietly: quietly)
    }

    func refresh() async {
        DeviceList.expire(in: apiClient)
        apiClient.expireCache(containing: "/sites-health")
        async let devices: Void = fetchDevices(quietly: false)
        async let health: Void = fetchHealth()
        _ = await (devices, health)
    }

    private func fetchDevices(quietly: Bool) async {
        do {
            devicesState = .loaded(try await DeviceList.load(from: apiClient, site: site.name))
        } catch let error as APIError {
            devicesState.fail(error, quietly: quietly)
        } catch {
            devicesState.fail(.networkError, quietly: quietly)
        }
    }

    /// The score and its reasons came with the list this page was opened from; a refresh renews them.
    private func fetchHealth() async {
        if let updated = try? await apiClient.fetchSiteHealth().first(where: { $0.id == site.id }) { site = updated }
    }
}
