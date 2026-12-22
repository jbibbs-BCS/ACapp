import Foundation
import Combine

@MainActor
final class SwitchDetailViewModel: ObservableObject {
    @Published private(set) var detailState: LoadState<CentralSwitch>     = .idle
    @Published private(set) var portsState:  LoadState<[SwitchInterface]> = .idle
    @Published private(set) var vlansState:  LoadState<[VLAN]>            = .idle
    @Published var actionError: APIError? = nil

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

    func refresh() async { await fetch(quietly: false) }

    /// `quietly` only matters for tabs that already have data; the others always show the error.
    private func fetch(quietly: Bool) async {
        // Overview uses the CentralSwitch passed from the list — no per-switch detail endpoint exists.
        // Stacked switches require stackId; standalone switches use serial.
        detailState = .loaded(sw)

        let deviceId = sw.stackId ?? sw.serial

        async let interfaces = client.fetchSwitchInterfaces(serial: deviceId)
        async let vlans      = client.fetchSwitchVLANs(serial: deviceId)

        do {
            portsState = .loaded(try await interfaces)
        } catch let e as APIError {
            portsState.fail(e, quietly: quietly)
        } catch {
            portsState.fail(.networkError, quietly: quietly)
        }

        do {
            vlansState = .loaded(try await vlans)
        } catch {
            // VLAN data is not available for all switch types; show empty rather than error.
            if vlansState.value == nil { vlansState = .loaded([]) }
        }
    }
}
