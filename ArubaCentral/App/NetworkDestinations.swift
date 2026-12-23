import SwiftUI

extension View {
    /// Where every site, device and client link leads. Apply once, inside each NavigationStack.
    func networkDestinations(apiClient: CentralAPIClientProtocol) -> some View {
        navigationDestination(for: Site.self) { SiteDetailView(site: $0, apiClient: apiClient) }
            .navigationDestination(for: AccessPoint.self) { APDetailView(ap: $0, apiClient: apiClient) }
            .navigationDestination(for: CentralSwitch.self) { SwitchDetailView(sw: $0, apiClient: apiClient) }
            .navigationDestination(for: CentralClient.self) { ClientDetailView(client: $0, apiClient: apiClient) }
            .navigationDestination(for: LinkedPage.self) { $0.content() }
    }
}

/// A link to a page that isn't simply a site, device or client.
///
/// Use this instead of `NavigationLink { page }`. When a page opened that way contains a
/// `NavigationLink(value:)`, SwiftUI puts the new page underneath it instead of on top.
struct PageLink<Page: View, Label: View>: View {
    /// Names the page within the app, such as "alerts-42".
    let id: String
    @ViewBuilder let page: () -> Page
    @ViewBuilder let label: () -> Label

    var body: some View {
        NavigationLink(value: LinkedPage(id: id, content: { AnyView(page()) }), label: label)
    }
}

struct LinkedPage: Hashable {
    let id: String
    let content: () -> AnyView

    static func == (lhs: LinkedPage, rhs: LinkedPage) -> Bool { lhs.id == rhs.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}
