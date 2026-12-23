import SwiftUI

struct SearchView: View {
    @ObservedObject var viewModel: SearchViewModel
    @State private var isScanning = false

    var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.appBackground)
            .navigationTitle("Search")
            .searchable(text: $viewModel.query, prompt: "Name, IP, MAC or serial")
            .autocorrectionDisabled()
            .textInputAutocapitalization(.never)
            .toolbar {
                if CodeScannerView.isSupported {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Scan a Label", systemImage: "barcode.viewfinder") { isScanning = true }
                    }
                }
            }
            .sheet(isPresented: $isScanning) {
                CodeScannerView(onCode: { viewModel.accept(scanned: $0) }, onSearchAnyway: { viewModel.query = $0 })
            }
            .onAppear { viewModel.prepare() }
    }

    @ViewBuilder
    private var content: some View {
        if !viewModel.hasQuery {
            ContentUnavailableView(
                "Find anything on your network",
                systemImage: "magnifyingglass",
                description: Text("Search sites, access points, switches and clients in one place.")
            )
        } else if let error = viewModel.error, viewModel.matches.isEmpty {
            ContentUnavailableView {
                Label("Search isn\u{2019}t available", systemImage: "exclamationmark.triangle")
            } description: {
                Text(error.userMessage)
            } actions: {
                Button("Try Again") { Task { await viewModel.refresh() } }
                    .buttonStyle(.bordered)
            }
        } else if viewModel.matches.isEmpty, !viewModel.isLoading, viewModel.clientsError == nil {
            ContentUnavailableView.search(text: viewModel.query)
        } else {
            resultList
        }
    }

    private var resultList: some View {
        List {
            ForEach(viewModel.matches) { matches in
                Section {
                    ForEach(matches.results) { result in
                        SearchResultLink(result: result)
                    }
                } header: {
                    Text(matches.group.title)
                } footer: {
                    if matches.total > matches.results.count {
                        Text("Showing \(matches.results.count) of \(matches.total). Type more to narrow it down.")
                    }
                }
                .listRowBackground(Color.cardBackground)
            }
            statusSection
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .refreshable { await viewModel.refresh() }
    }

    @ViewBuilder
    private var statusSection: some View {
        if viewModel.isLoading {
            Section {
                HStack(spacing: 12) {
                    ProgressView()
                    Text(viewModel.isLoadingDevices ? "Loading your network\u{2026}" : "Still loading clients\u{2026}")
                        .foregroundStyle(.secondary)
                }
            }
            .listRowBackground(Color.cardBackground)
        } else if let error = viewModel.clientsError {
            Section {
                Label("Clients couldn\u{2019}t be loaded. \(error.userMessage)", systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.secondary)
                Button("Try Again") { Task { await viewModel.refresh() } }
            }
            .listRowBackground(Color.cardBackground)
        }
    }
}

/// A site, device or client in a list, leading to its page.
struct SearchResultLink: View {
    let result: SearchResult

    var body: some View {
        switch result {
        case .site(let site):     NavigationLink(value: site) { row }
        case .ap(let ap):         NavigationLink(value: ap) { row }
        case .switch_(let sw):    NavigationLink(value: sw) { row }
        case .client(let client): NavigationLink(value: client) { row }
        }
    }

    private var row: some View {
        HStack(spacing: 12) {
            IconTile(systemImage: result.systemImage, color: tint)
            VStack(alignment: .leading, spacing: 2) {
                Text(result.displayName).font(.body.weight(.semibold))
                if !result.subtitle.isEmpty {
                    Text(result.subtitle).font(.subheadline).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 8)
            if let status, status != .up { DeviceStatusBadge(status: status) }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
        .accessibilityValue(status?.longLabel ?? "")
    }

    private var status: DeviceStatus? {
        switch result {
        case .ap(let ap):      return ap.status
        case .switch_(let sw): return sw.status
        case .site, .client:   return nil
        }
    }

    private var tint: Color {
        if case .site(let site) = result { return .healthColor(for: site.healthLevel) }
        return status?.color ?? .brandAccent
    }
}

#Preview {
    NavigationStack { SearchView(viewModel: SearchViewModel(apiClient: PreviewMockClient())) }
}
