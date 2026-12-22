import SwiftUI
import Combine

@MainActor
final class ClientDetailViewModel: ObservableObject {
    @Published private(set) var detailState: LoadState<CentralClient> = .idle
    /// The AP or switch this client is on, once found.
    @Published private(set) var connectedDevice: SearchResult? = nil

    var connectedDeviceName: String? { connectedDevice?.displayName }

    let client: CentralClient
    private let apiClient: CentralAPIClientProtocol

    init(client: CentralClient, apiClient: CentralAPIClientProtocol) {
        self.client    = client
        self.apiClient = apiClient
        self.detailState = .loaded(client)
    }

    func load() async {
        guard connectedDevice == nil, let serial = client.associatedDeviceSerial else { return }
        if client.connectionType == .wireless {
            connectedDevice = (try? await apiClient.fetchAPDetail(serial: serial)).map { .ap($0) }
        } else {
            connectedDevice = await connectedSwitch(serial: serial).map { .switch_($0) }
        }
    }

    /// Looks in the switch list first: it carries the stack ID, which a stack's ports are read by.
    private func connectedSwitch(serial: String) async -> CentralSwitch? {
        if let page = try? await apiClient.fetchSwitches(site: client.siteName, search: nil,
                                                         limit: 1_000, next: nil) {
            for entry in page.items.groupedIntoStacks() {
                switch entry {
                case .standalone(let sw) where sw.serial == serial:
                    return sw
                case .stack(let stack) where stack.stackId == serial
                    || stack.members.contains(where: { $0.serial == serial }):
                    return stack.representative
                default:
                    continue
                }
            }
        }
        return try? await apiClient.fetchSwitchDetail(serial: serial)
    }

}

struct ClientDetailView: View {
    @StateObject private var viewModel: ClientDetailViewModel
    private let apiClient: CentralAPIClientProtocol

    init(client: CentralClient, apiClient: CentralAPIClientProtocol) {
        _viewModel = StateObject(wrappedValue: ClientDetailViewModel(client: client,
                                                                      apiClient: apiClient))
        self.apiClient = apiClient
    }

    var body: some View {
        LoadStateView(
            state: viewModel.detailState,
            content: { detail in detailContent(detail) },
            retry: { Task { await viewModel.load() } }
        )
        .background(Color.appBackground)
        .navigationTitle(viewModel.client.name ?? viewModel.client.macAddress)
        .navigationBarTitleDisplayMode(.inline)
        .task { await viewModel.load() }
        .refreshable { await viewModel.load() }
    }

    @ViewBuilder
    private func detailContent(_ client: CentralClient) -> some View {
        List {
            Section("Identity") {
                if let name = client.name { LabeledContent("Name",    value: name) }
                LabeledContent("MAC",     value: client.macAddress)
                if let ip = client.ipAddress { LabeledContent("IP",  value: ip) }
            }
            .listRowBackground(Color.cardBackground)
            Section("Connection") {
                LabeledContent("Type",  value: client.connectionType == .wireless ? "Wireless" : "Wired")
                if let ssid = client.ssid    { LabeledContent("SSID",   value: ssid) }
                if let role = client.role    { LabeledContent("Role",   value: role) }
                if let port = client.port    { LabeledContent("Port",   value: port) }
                if let vlan = client.vlan    { LabeledContent("VLAN",   value: "\(vlan)") }
                if let serial = client.associatedDeviceSerial {
                    connectedDeviceRow(serial: serial,
                                       title: client.connectionType == .wireless ? "Access Point" : "Switch")
                }
                if let site = client.siteName { LabeledContent("Site",   value: site) }
            }
            .listRowBackground(Color.cardBackground)
            if client.connectionType == .wireless {
                Section("Signal") {
                    // Central reports SNR here, not RSSI (see CentralClient.CodingKeys).
                    if let snr = client.signalStrength {
                        LabeledContent("SNR",      value: "\(snr) dB")
                    }
                    if let tx = client.txDataRate {
                        LabeledContent("TX Rate",  value: String(format: "%.0f Mbps", tx))
                    }
                    if let rx = client.rxDataRate {
                        LabeledContent("RX Rate",  value: String(format: "%.0f Mbps", rx))
                    }
                    if let band = client.wirelessBand {
                        LabeledContent("Band",     value: band)
                    }
                    if let channel = client.wirelessChannel {
                        LabeledContent("Channel",  value: "\(channel)")
                    }
                }
                .listRowBackground(Color.cardBackground)
            }
            clientDetailsSection(client)
            if let connectedAt = client.connectedAt {
                Section("Session") {
                    LabeledContent("Connected", value: connectedAt.formatted(.relative(presentation: .named)))
                }
                .listRowBackground(Color.cardBackground)
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(Color.appBackground)
    }

    /// A link once the device is found; until then, or if it can't be, just its serial.
    @ViewBuilder
    private func connectedDeviceRow(serial: String, title: String) -> some View {
        switch viewModel.connectedDevice {
        case .ap(let ap):
            NavigationLink {
                APDetailView(ap: ap, apiClient: apiClient)
            } label: {
                LabeledContent(title, value: ap.name)
            }
        case .switch_(let sw):
            NavigationLink {
                SwitchDetailView(sw: sw, apiClient: apiClient)
            } label: {
                LabeledContent(title, value: sw.name)
            }
        case .client, .site, nil:
            LabeledContent(title, value: serial)
        }
    }

    @ViewBuilder
    private func clientDetailsSection(_ client: CentralClient) -> some View {
        let hasAny = client.clientManufacturer != nil || client.clientFunction != nil
            || client.clientVendor != nil || client.clientOperatingSystem != nil
            || client.clientTags != nil || client.clientCategory != nil
        if hasAny {
            Section("Client Details") {
                if let v = client.clientManufacturer    { LabeledContent("Manufacturer", value: v) }
                if let v = client.clientFunction         { LabeledContent("Function",     value: v) }
                if let v = client.clientVendor           { LabeledContent("Vendor",       value: v) }
                if let v = client.clientOperatingSystem  { LabeledContent("OS",           value: v) }
                if let v = client.clientTags             { LabeledContent("Tags",         value: v) }
                if let v = client.clientCategory         { LabeledContent("Category",     value: v) }
            }
            .listRowBackground(Color.cardBackground)
        }
    }

}
