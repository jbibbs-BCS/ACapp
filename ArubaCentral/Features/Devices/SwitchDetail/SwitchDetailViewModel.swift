import Foundation
import Combine

@MainActor
final class SwitchDetailViewModel: ObservableObject {
    @Published private(set) var detailState: LoadState<CentralSwitch>     = .idle
    @Published private(set) var portsState:  LoadState<[SwitchInterface]> = .idle
    @Published private(set) var vlansState:  LoadState<[VLAN]>            = .idle
    /// Nil until loaded, and if Central has none for this switch.
    @Published private(set) var vitals: SwitchVitals?
    @Published private(set) var site: Site?
    @Published var actionMessage: ActionMessage?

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

        if let loaded = try? await newVitals { vitals = loaded }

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
