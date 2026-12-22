import SwiftUI

extension View {
    /// Where every site, device and client link leads. Apply once, inside each NavigationStack.
    func networkDestinations(apiClient: CentralAPIClientProtocol) -> some View {
        navigationDestination(for: Site.self) { SiteDetailView(site: $0, apiClient: apiClient) }
            .navigationDestination(for: AccessPoint.self) { APDetailView(ap: $0, apiClient: apiClient) }
            .navigationDestination(for: CentralSwitch.self) { SwitchDetailView(sw: $0, apiClient: apiClient) }
            .navigationDestination(for: CentralClient.self) { ClientDetailView(client: $0, apiClient: apiClient) }
    }
}
