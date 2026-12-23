import SwiftUI

/// Finds the client or access point on the other end of a port, then becomes its page.
struct NeighbourResolutionView: View {
    let neighbour: String
    let role: String?
    let apiClient: CentralAPIClientProtocol
    @State private var resolution: LoadState<NeighbourDestination?> = .loading

    var body: some View {
        switch resolution {
        case .idle, .loading:
            ProgressView("Finding \(neighbour)\u{2026}")
                .task { await resolve() }
        case .loaded(.some(.client(let client))):
            ClientDetailView(client: client, apiClient: apiClient)
        case .loaded(.some(.accessPoint(let accessPoint))):
            APDetailView(ap: accessPoint, apiClient: apiClient)
        case .loaded(nil):
            ContentUnavailableView("Not managed by Central", systemImage: "questionmark.circle",
                                   description: Text("\(neighbour) isn\u{2019}t a client or access point Central knows."))
        case .error(let error):
            ContentUnavailableView {
                Label("Couldn\u{2019}t find \(neighbour)", systemImage: "exclamationmark.triangle")
            } description: {
                Text(error.userMessage)
            } actions: {
                Button("Try Again") { resolution = .loading }.buttonStyle(.bordered)
            }
        }
    }

    private func resolve() async {
        do {
            resolution = .loaded(try await NeighbourDestinationResolver(apiClient: apiClient)
                .resolve(neighbour: neighbour, role: role))
        } catch let error as APIError {
            resolution = .error(error)
        } catch {
            resolution = .error(.networkError)
        }
    }
}
