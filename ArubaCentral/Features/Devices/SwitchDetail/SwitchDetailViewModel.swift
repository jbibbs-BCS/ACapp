import Combine
import UIKit

@MainActor
final class SwitchDetailViewModel: ObservableObject {
    @Published private(set) var detailState: LoadState<CentralSwitch>     = .idle
    @Published private(set) var portsState:  LoadState<[SwitchInterface]> = .idle
    @Published private(set) var vlansState:  LoadState<[VLAN]>            = .idle
    /// Nil until loaded, and if Central has none for this switch.
    @Published private(set) var vitals: SwitchVitals?
    @Published private(set) var site: Site?
    @Published var actionMessage: ActionMessage?
    /// PoE by lowercased port name. Loaded only when asked for.
    @Published private(set) var power: LoadState<[String: PortPower]> = .idle

    struct ActionMessage: Equatable {
        let title: String
        let text: String
    }

    let sw: CentralSwitch
    private let client: CentralAPIClientProtocol

    init(sw: CentralSwitch, apiClient: CentralAPIClientProtocol) {
        self.sw     = sw
        self.client = apiClient
    }

    /// Runs each time the screen appears: shows a spinner only when there is nothing to show yet.
    func load() async {
        if portsState.value == nil { portsState = .loading }
        if vlansState.value == nil { vlansState = .loading }
        await fetch(quietly: true)
    }

    func copyReport() async {
        let port = portsState.value?.first { $0.status == .up }?.portId
        UIPasteboard.general.string = await client.switchReport(for: sw, port: port)
        actionMessage = .init(title: "Copied", text: "Paste it into a message to share. It has no names, serial numbers or addresses.")
    }

    func loadPower() async {
        if power.value == nil { power = .loading }
        do {
            power = .loaded(PortPower.byPort(try await client.fetchPortPower(serial: sw.stackId ?? sw.serial)))
        } catch {
            power = .error(error as? APIError ?? .networkError)
        }
    }

    func locate(_ target: PortBounceTarget) async {
        do {
            try await client.locateSwitch(target)
            actionMessage = .init(title: "Request Sent",
                                  text: "Central accepted the request. The locator light on \(sw.name) should start blinking shortly.")
        } catch {
            actionMessage = .init(title: "Action Failed", text: (error as? APIError ?? .networkError).userMessage)
        }
    }

    func refresh() async {
        client.expireCache(containing: sw.stackId ?? sw.serial)
        await fetch(quietly: false)
        if power.value != nil { await loadPower() }
    }

    /// The switch's own details cover only the conductor, so a stack's load and power come from its
    /// trends, which list every member. Both read the same answer: one call.
    private func addStackTotals(to vitals: inout SwitchVitals) async {
        let stack = TrendSource.networkSwitch(id: sw.stackId ?? sw.serial)
        async let powerTrend = client.fetchTrend(.power, from: stack, period: .threeHours)
        async let loadTrend = client.fetchTrend(.load, from: stack, period: .threeHours)
        guard let trends = try? await (powerTrend, loadTrend) else { return }
        if let used = trends.0.latest("In use"), let available = trends.0.latest("Available") {
            vitals.poeUsed = used
            vitals.poeAvailable = available
        }
        if let cpu = trends.1.latest("CPU") { vitals.cpu = cpu }
        if let memory = trends.1.latest("Memory") { vitals.memory = memory }
    }

    /// `quietly` only matters for tabs that already have data; the others always show the error.
    private func fetch(quietly: Bool) async {
        // The overview starts from the CentralSwitch the list passed in; vitals add to it when they arrive.
        // Stacked switches require stackId; standalone switches use serial.
        detailState = .loaded(sw)

        let deviceId = sw.stackId ?? sw.serial

        async let interfaces = client.fetchSwitchInterfaces(serial: deviceId)
        async let vlans      = client.fetchSwitchVLANs(serial: deviceId)
        async let newVitals  = client.fetchSwitchVitals(serial: deviceId)

        do {
            portsState = .loaded(try await interfaces)
        } catch let e as APIError {
            portsState.fail(e, quietly: quietly)
        } catch {
            portsState.fail(.networkError, quietly: quietly)
        }

        if var loaded = try? await newVitals {
            if sw.stackId != nil { await addStackTotals(to: &loaded) }
            vitals = loaded
        }

        do {
            vlansState = .loaded(try await vlans)
        } catch {
            // VLAN data is not available for all switch types; show empty rather than error.
            if vlansState.value == nil { vlansState = .loaded([]) }
        }

        if site == nil, let name = sw.siteName {
            site = try? await client.fetchSiteHealth().first { $0.name == name }
        }
    }
}
