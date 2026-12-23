import SwiftUI

struct ClientsView: View {
    private let apiClient: CentralAPIClientProtocol
    @StateObject private var viewModel: ClientsViewModel
    @State private var showingSitePicker = false
    private let onClientSelected: ((CentralClient) -> Void)?
    /// Highlighted in split layouts, where its page is beside the list.
    private let selected: CentralClient?
    /// Set when opened from a site page, which has already chosen the site.
    private let fixedSite: String?

    init(apiClient: CentralAPIClientProtocol,
         fixedSite: String? = nil,
         selected: CentralClient? = nil,
         onClientSelected: ((CentralClient) -> Void)? = nil) {
        self.apiClient = apiClient
        _viewModel = StateObject(wrappedValue: ClientsViewModel(apiClient: apiClient))
        self.onClientSelected = onClientSelected
        self.fixedSite = fixedSite
        self.selected = selected
    }

    var body: some View {
        Group {
            switch viewModel.clientsState {
            case .idle:
                emptyPrompt

            case .loading:
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

            case .loaded:
                clientList

            case .error(let error):
                VStack(spacing: 16) {
                    Spacer()
                    Text(error.userMessage)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding()
                    Button("Try Again") { Task { await viewModel.refresh() } }
                        .buttonStyle(.bordered)
                    Spacer()
                }
            }
        }
        .background(Color.appBackground)
        .navigationTitle("Clients")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { if fixedSite == nil { sitePickerToolbar } }
        .sheet(isPresented: $showingSitePicker) {
            SitePicker(options: viewModel.sites.map { SiteOption(name: $0) }, selected: viewModel.selectedSite,
                       allLabel: "No site") { site in
                Task { await viewModel.selectSite(site) }
            }
        }
        .refreshable {
            await viewModel.refresh()
        }
        .task {
            if let fixedSite {
                if viewModel.selectedSite == nil { await viewModel.selectSite(fixedSite) }
            } else {
                await viewModel.loadSites()
            }
        }
    }

    // MARK: - Sub-views

    private var emptyPrompt: some View {
        ContentUnavailableView {
            Label("Choose a site", systemImage: "person.2")
        } description: {
            Text("See everyone connected at one site. To find a client anywhere, use Search.")
        } actions: {
            Button("Choose Site") { showingSitePicker = true }
                .buttonStyle(.borderedProminent)
                .foregroundStyle(Color.onAccent)
        }
    }

    @ViewBuilder
    private var clientList: some View {
        List {
            wirelessSection
            wiredSection
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(Color.appBackground)
    }

    @ViewBuilder
    private var wirelessSection: some View {
        if !viewModel.wirelessClients.isEmpty {
            Section("Wireless (\(viewModel.wirelessClients.count))") {
                ForEach(viewModel.wirelessClients) { client in
                    clientNavigationRow(client)
                }
            }
        }
    }

    @ViewBuilder
    private var wiredSection: some View {
        if !viewModel.wiredClients.isEmpty {
            Section("Wired (\(viewModel.wiredClients.count))") {
                ForEach(viewModel.wiredClients) { client in
                    clientNavigationRow(client)
                }
            }
        }
    }

    @ToolbarContentBuilder
    private var sitePickerToolbar: some ToolbarContent {
        ToolbarItem(placement: .navigationBarTrailing) {
            Button {
                showingSitePicker = true
            } label: {
                Label(viewModel.selectedSite ?? "Choose Site", systemImage: "building.2")
                    .labelStyle(.titleAndIcon)
            }
        }
    }

    @ViewBuilder
    private func clientNavigationRow(_ client: CentralClient) -> some View {
        if let onClientSelected {
            Button { onClientSelected(client) } label: {
                ClientRowView(client: client).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .selectableRow(isSelected: client.id == selected?.id)
        } else {
            NavigationLink(value: client) {
                ClientRowView(client: client)
            }
            .listRowBackground(Color.cardBackground)
        }
    }
}

// MARK: - ClientRowView

struct ClientRowView: View {
    let client: CentralClient

    var body: some View {
        HStack(spacing: 12) {
            IconTile(systemImage: client.symbol, color: .brandAccent)
            VStack(alignment: .leading, spacing: 1) {
                Text(client.name ?? client.macAddress).font(.body.weight(.semibold))
                if !detail.isEmpty { Text(detail).font(.subheadline).foregroundStyle(.secondary) }
                if client.name != nil {
                    Text(client.macAddress).font(.footnote).monospacedDigit().foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 3)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilityLabel)
    }

    private var detail: String {
        let place = client.connectionType == .wireless
            ? client.ssid : client.port.map { "Port \(SwitchInterface.plainPort($0))" }
        return [client.ipAddress, place].compactMap { $0 }.joined(separator: ", ")
    }

    private var accessibilityLabel: String {
        let name = client.name ?? client.macAddress
        let conn = client.connectionType == .wireless ? "wireless" : "wired"
        let ip   = client.ipAddress ?? "unknown IP"
        return "\(name), \(conn), \(ip)"
    }
}
