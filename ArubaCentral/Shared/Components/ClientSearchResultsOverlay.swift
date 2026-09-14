import SwiftUI

struct ClientSearchResultsOverlay: View {
    @ObservedObject var viewModel: ClientSearchViewModel
    let onSelect: (CentralClient) -> Void

    var body: some View {
        switch viewModel.results {
        case .idle:
            EmptyView()
        case .loading:
            ProgressView("Searching…")
                .padding()
                .background(.regularMaterial)
                .clipShape(RoundedRectangle(cornerRadius: 10))
        case .loaded(let clients) where clients.isEmpty:
            Label("No matching clients", systemImage: "magnifyingglass")
                .foregroundStyle(.secondary)
                .padding()
                .background(.regularMaterial)
                .clipShape(RoundedRectangle(cornerRadius: 10))
        case .loaded(let clients):
            List(clients) { client in
                Button { onSelect(client) } label: { ClientRowView(client: client) }
                    .buttonStyle(.plain)
            }
            .listStyle(.insetGrouped)
            .frame(maxHeight: 320)
            .background(.regularMaterial)
            .clipShape(RoundedRectangle(cornerRadius: 10))
        case .error(let error):
            Label(error.userMessage, systemImage: "exclamationmark.triangle")
                .foregroundStyle(.secondary)
                .padding()
                .background(.regularMaterial)
                .clipShape(RoundedRectangle(cornerRadius: 10))
        }
    }
}
