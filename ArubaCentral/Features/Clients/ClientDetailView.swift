import Combine
import SwiftUI

@MainActor
final class ClientDetailViewModel: ObservableObject {
    @Published private(set) var client: CentralClient
    @Published private(set) var details = ClientDetails()
    /// The AP or switch this client is on, once found.
    @Published private(set) var connectedDevice: SearchResult?
    @Published private(set) var site: Site?
    /// What came of a disconnect.
    @Published var actionMessage: String?

    var connectedDeviceName: String? { connectedDevice?.displayName ?? details[.apName] ?? details[.switchName] }

    private let apiClient: CentralAPIClientProtocol

    init(client: CentralClient, apiClient: CentralAPIClientProtocol) {
        self.client = client
        self.apiClient = apiClient
    }

    func load() async {
        // The page already shows what the list knew, so a failure here only means fewer details.
        if let record = try? await apiClient.fetchClientRecord(macAddress: client.macAddress) {
            client = record.client
            details = record.details
        }
        async let device: Void = findDevice()
        async let place: Void = findSite()
        _ = await (device, place)
    }

    /// Only a wireless client on a known access point can be disconnected.
    var canDisconnect: Bool { client.connectionType == .wireless && client.associatedDeviceSerial != nil }

    func disconnect() async {
        guard canDisconnect, let serial = client.associatedDeviceSerial else { return }
        do {
            try await apiClient.disconnectClient(macAddress: client.macAddress, fromAP: serial)
            actionMessage = "Central accepted the request. The client should drop off and reconnect shortly."
        } catch {
            actionMessage = (error as? APIError ?? .networkError).userMessage
        }
    }

    func refresh() async {
        apiClient.expireCache(containing: "/v1/clients/")
        await load()
    }

    private func findDevice() async {
        guard connectedDevice == nil, let serial = client.associatedDeviceSerial else { return }
        if client.connectionType == .wireless {
            connectedDevice = (try? await apiClient.fetchAPDetail(serial: serial)).map { .ap($0) }
        } else {
            connectedDevice = await connectedSwitch(serial: serial).map { .switch_($0) }
        }
    }

    private func findSite() async {
        guard site == nil, let name = client.siteName else { return }
        site = try? await apiClient.fetchSiteHealth().first { $0.name == name }
    }

    /// Looks in the switch list first: it carries the stack ID, which a stack's ports are read by.
    private func connectedSwitch(serial: String) async -> CentralSwitch? {
        if let page = try? await apiClient.fetchSwitches(site: nil, search: nil,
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
    @State private var isConfirmingDisconnect = false
    private let apiClient: CentralAPIClientProtocol

    init(client: CentralClient, apiClient: CentralAPIClientProtocol) {
        _viewModel = StateObject(wrappedValue: ClientDetailViewModel(client: client, apiClient: apiClient))
        self.apiClient = apiClient
    }

    private var client: CentralClient { viewModel.client }
    private var name: String { client.name ?? client.ipAddress ?? client.macAddress }

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                if client.connectionType == .wireless, let snr = client.signalStrength { SignalCard(snr: snr, client: client) }
                connection
                HistoryLinkCard(subject: history, apiClient: apiClient)
                ForEach(ClientFacts.groups(client: client, details: viewModel.details)) { group in
                    FactCard(title: group.title, facts: group.facts)
                }
            }
            .frame(maxWidth: 700)
            .padding(16)
            .frame(maxWidth: .infinity)
        }
        .background(Color.appBackground)
        .navigationTitle(name)
        .navigationSubtitle(subtitle)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if viewModel.canDisconnect {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu("Actions", systemImage: "ellipsis") {
                        Button("Disconnect", systemImage: "wifi.slash", role: .destructive) { isConfirmingDisconnect = true }
                    }
                }
            }
        }
        .confirmationDialog("Disconnect \(name)?", isPresented: $isConfirmingDisconnect, titleVisibility: .visible) {
            Button("Disconnect", role: .destructive) { Task { await viewModel.disconnect() } }
        } message: {
            Text("It drops off Wi-Fi and normally reconnects by itself. It isn\u{2019}t blocked.")
        }
        .alert("Disconnect", isPresented: Binding(
            get: { viewModel.actionMessage != nil },
            set: { if !$0 { viewModel.actionMessage = nil } }
        )) {
            Button("OK") { viewModel.actionMessage = nil }
        } message: { Text(viewModel.actionMessage ?? "") }
        .refreshable { await viewModel.refresh() }
        .task { await viewModel.load() }
    }

    private var history: HistorySubject {
        HistorySubject(context: client.connectionType == .wireless ? .wirelessClient : .wiredClient,
                       id: client.macAddress, name: name, siteName: client.siteName)
    }

    private var subtitle: String {
        let kind = client.connectionType == .wireless ? "Wireless" : "Wired"
        if let status = viewModel.details[.status], status.caseInsensitiveCompare("Connected") != .orderedSame {
            return "\(kind), \(status.lowercased())"
        }
        guard let since = client.connectedAt else { return kind }
        return "\(kind), connected \(since.formatted(.relative(presentation: .named)))"
    }

    // MARK: - Connection

    private var connection: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text("Connection").font(.headline).padding(.horizontal, 6)
            VStack(spacing: 0) {
                HopRow(systemImage: client.symbol, title: name, detail: "This client", isCurrent: true)
                if client.connectionType == .wired, let port = client.port {
                    hopLink(HopRow(systemImage: "cable.connector", title: "Port \(SwitchInterface.plainPort(port))",
                                   detail: client.vlan.map { "VLAN \($0)" } ?? "Switch port"), to: viewModel.connectedDevice)
                }
                if client.associatedDeviceSerial != nil {
                    hopLink(deviceHop, to: viewModel.connectedDevice)
                }
                if let siteName = client.siteName {
                    let hop = HopRow(systemImage: "building.2", title: siteName, detail: siteDetail, isLast: true)
                    if let site = viewModel.site {
                        NavigationLink(value: site) { hop.withChevron }
                    } else {
                        hop
                    }
                }
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 16)
            .padding(.vertical, 18)
            .cardStyle()
        }
    }

    private var siteDetail: String {
        guard let site = viewModel.site else { return "Site" }
        return "\(site.healthLevel.accessibilityLabel), \(site.healthPct)% health"
    }

    private var deviceHop: HopRow {
        let isWireless = client.connectionType == .wireless
        var detail = isWireless ? "Access point" : "Switch"
        switch viewModel.connectedDevice {
        case .ap(let ap):      detail = [client.ssid, client.wirelessBand.map(ClientFacts.band)].compactMap { $0 }.joined(separator: ", ")
            if detail.isEmpty { detail = ap.model }
        case .switch_(let sw): detail = [sw.model, sw.uptime.map { "up \(UptimeText.short($0))" }].compactMap { $0 }.joined(separator: ", ")
        default: break
        }
        return HopRow(systemImage: isWireless ? "wifi" : "xserve",
                      title: viewModel.connectedDeviceName ?? client.associatedDeviceSerial ?? "Unknown", detail: detail)
    }

    /// Both the port and the switch lead to the switch's ports with this client's port outlined.
    @ViewBuilder
    private func hopLink(_ hop: HopRow, to device: SearchResult?) -> some View {
        switch device {
        case .ap(let ap):
            NavigationLink(value: ap) { hop.withChevron }
        case .switch_(let sw):
            PageLink(id: "switch-\(sw.serial)-port-\(client.port ?? "")") {
                SwitchDetailView(sw: sw, apiClient: apiClient, highlightedPort: client.port)
            } label: { hop.withChevron }
        default:
            hop
        }
    }
}

extension CentralClient {
    /// A symbol for the kind of device it is.
    var symbol: String {
        let kind = [clientFunction, clientCategory, clientOperatingSystem].compactMap { $0?.lowercased() }.joined(separator: " ")
        if kind.contains("print") { return "printer" }
        if kind.contains("phone") || kind.contains("mobile") || kind.contains("ios") { return "iphone" }
        if kind.contains("tablet") || kind.contains("ipad") { return "ipad" }
        if kind.contains("camera") { return "video" }
        if kind.contains("chrome") || kind.contains("computer") || kind.contains("laptop") || kind.contains("windows")
            || kind.contains("mac") { return "laptopcomputer" }
        return "desktopcomputer"
    }
}

/// One step on the way from a client to its site.
struct HopRow: View {
    let systemImage: String
    let title: String
    let detail: String
    var isCurrent = false
    var isLast = false
    private var showsChevron = false

    init(systemImage: String, title: String, detail: String, isCurrent: Bool = false, isLast: Bool = false) {
        self.systemImage = systemImage
        self.title = title
        self.detail = detail
        self.isCurrent = isCurrent
        self.isLast = isLast
    }

    var withChevron: HopRow {
        var copy = self
        copy.showsChevron = true
        return copy
    }

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            VStack(spacing: 4) {
                Image(systemName: systemImage)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(isCurrent ? Color.onAccent : Color.brandAccent)
                    .frame(width: 42, height: 42)
                    .background(isCurrent ? Color.brandAccent : Color.brandAccent.opacity(0.12), in: Circle())
                if !isLast {
                    Capsule().fill(Color.brandAccent).frame(width: 3, height: 22)
                }
            }
            .padding(.bottom, isLast ? 0 : 4)
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.body.weight(.semibold))
                Text(detail).font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            if showsChevron {
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .padding(.top, 13)
                    .accessibilityHidden(true)
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

private struct SignalCard: View {
    let snr: Int
    let client: CentralClient

    private var quality: SignalQuality { SignalQuality(snr: snr) }
    private var color: Color { .healthColor(for: quality.level) }

    var body: some View {
        VStack(spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(quality.rawValue).font(.title3.bold())
                    if !detail.isEmpty { Text(detail).font(.subheadline).foregroundStyle(.secondary) }
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 0) {
                    Text("\(snr) dB").font(.title2.bold()).monospacedDigit().foregroundStyle(color)
                    Text("SNR").font(.footnote).foregroundStyle(.secondary)
                }
            }
            HStack(spacing: 4) {
                ForEach(0..<20, id: \.self) { index in
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(Double(index) < Double(snr) / 2.5 ? color : Color.cardBorder)
                        .frame(height: 14)
                }
            }
        }
        .padding(18)
        .cardStyle(cornerRadius: 24)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(quality.rawValue), signal to noise \(snr) decibels. \(detail)")
    }

    private var detail: String {
        [client.wirelessBand.map(ClientFacts.band), client.wirelessChannel.map { "channel \($0)" }]
            .compactMap { $0 }.joined(separator: ", ")
    }
}
