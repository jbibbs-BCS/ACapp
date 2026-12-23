import SwiftUI

struct APDetailView: View {
    private enum Tab: String, CaseIterable, Identifiable {
        case overview = "Overview", radios = "Radios", clients = "Clients"
        var id: String { rawValue }
    }

    @StateObject private var viewModel: APDetailViewModel
    @State private var tab = Tab.overview
    @State private var testKind: DeviceTestKind?
    private let apiClient: CentralAPIClientProtocol

    init(ap: AccessPoint, apiClient: CentralAPIClientProtocol) {
        _viewModel = StateObject(wrappedValue: APDetailViewModel(ap: ap, apiClient: apiClient))
        self.apiClient = apiClient
    }

    var body: some View {
        Group {
            switch tab {
            case .overview:
                LoadStateView(state: viewModel.detailState, content: { ap in
                    APOverviewTab(ap: ap, clientCount: ap.clientCount ?? viewModel.ap.clientCount,
                                  site: viewModel.site, history: history, apiClient: apiClient)
                }, retry: { Task { await viewModel.load() } })
            case .radios:
                LoadStateView(state: viewModel.radiosState, content: { radios in
                    APRadiosTab(radios: radios)
                }, retry: { Task { await viewModel.load() } })
            case .clients:
                LoadStateView(state: viewModel.clientsState, content: { clients in
                    APClientsTab(clients: clients, reportedCount: viewModel.ap.clientCount ?? 0)
                }, retry: { Task { await viewModel.load() } })
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.appBackground)
        .safeAreaInset(edge: .top, spacing: 0) {
            Picker("Section", selection: $tab) {
                ForEach(Tab.allCases) { Text($0.rawValue).tag($0) }
            }
            .sectionPickerStyle()
        }
        .navigationTitle(viewModel.ap.name)
        .navigationSubtitle([viewModel.ap.model, viewModel.ap.siteName].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", "))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { actionMenu }
        .sheet(item: $testKind) { kind in
            DeviceTestView(kind: kind, target: DeviceTestTarget(viewModel.ap), apiClient: apiClient)
        }
        .task { await viewModel.load() }
        .task { await viewModel.loadSite() }
        .refreshable { await viewModel.refresh() }
        .alert("Action Failed", isPresented: Binding(
            get: { viewModel.actionError != nil },
            set: { if !$0 { viewModel.actionError = nil } }
        )) {
            Button("OK") { viewModel.actionError = nil }
        } message: {
            Text(viewModel.actionError?.userMessage ?? "")
        }
        .alert("Request Sent", isPresented: Binding(
            get: { viewModel.actionNotice != nil },
            set: { if !$0 { viewModel.actionNotice = nil } }
        )) {
            Button("OK") { viewModel.actionNotice = nil }
        } message: {
            Text(viewModel.actionNotice ?? "")
        }
        .confirmationDialog("Reboot \(viewModel.ap.name)?",
                            isPresented: $viewModel.showingRebootConfirm,
                            titleVisibility: .visible) {
            Button("Reboot", role: .destructive) { Task { await viewModel.rebootAP() } }
        } message: { Text("The AP will disconnect all clients briefly.") }
        .confirmationDialog("Blink LED on \(viewModel.ap.name)?",
                            isPresented: $viewModel.showingBlinkConfirm,
                            titleVisibility: .visible) {
            Button("Blink LED") { Task { await viewModel.blinkLED() } }
        }
    }

    private var history: HistorySubject {
        HistorySubject(context: .accessPoint, id: viewModel.ap.serial, name: viewModel.ap.name, siteName: viewModel.ap.siteName)
    }

    @ToolbarContentBuilder
    private var actionMenu: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            Menu("Actions", systemImage: "ellipsis") {
                Section {
                    Button("Ping", systemImage: "dot.radiowaves.right") { testKind = .ping }
                    Button("Traceroute", systemImage: "point.topleft.down.to.point.bottomright.curvepath") { testKind = .traceroute }
                    Button("Speed Test", systemImage: "gauge.with.needle") { testKind = .speedTest }
                }
                Button("Blink LED", systemImage: "light.beacon.max") { viewModel.showingBlinkConfirm = true }
                Button("Reboot AP", systemImage: "arrow.clockwise", role: .destructive) {
                    viewModel.showingRebootConfirm = true
                }
            }
        }
    }
}

// MARK: - Overview

private struct APOverviewTab: View {
    let ap: AccessPoint
    let clientCount: Int?
    let site: Site?
    let history: HistorySubject
    let apiClient: CentralAPIClientProtocol

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                statusCard
                if !ap.enabledWLANs.isEmpty {
                    CardSection(title: "Networks", items: ap.enabledWLANs, id: \.id) { wlan in networkRow(wlan) }
                }
                FactCard(title: "Details", facts: facts)
                TrendsLinkCard(source: .accessPoint(serial: ap.serial), name: ap.name, apiClient: apiClient)
                HistoryLinkCard(subject: history, apiClient: apiClient)
                if let site { SiteLinkCard(site: site) }
            }
            .frame(maxWidth: 700)
            .padding(16)
            .frame(maxWidth: .infinity)
        }
    }

    private var statusCard: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 12) {
                IconTile(systemImage: ap.status.systemImage, color: ap.status.color)
                VStack(alignment: .leading, spacing: 1) {
                    Text(statusTitle).font(.title3.bold())
                    if ap.status == .up, let uptime = ap.uptime {
                        Text("Up \(UptimeText.short(uptime))").font(.subheadline).foregroundStyle(.secondary)
                    }
                }
            }
            .accessibilityElement(children: .combine)
            HStack(spacing: 12) {
                StatText(value: clientCount?.formatted() ?? "\u{2013}", label: "Clients")
                StatText(value: networkCount.formatted(), label: networkCount == 1 ? "Network" : "Networks")
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardStyle(cornerRadius: 26)
    }

    /// One network can be on several bands, each with its own row.
    private var networkCount: Int { Set(ap.enabledWLANs.map(\.wlanName)).count }

    private var statusTitle: String {
        switch ap.status {
        case .up:      return "Online"
        case .down:    return "Offline"
        case .unknown: return "Status unknown"
        }
    }

    private func networkRow(_ wlan: WLAN) -> some View {
        let band = wlan.band.map { ClientFacts.band($0) }
        let vlan = wlan.vlan.map { "VLAN \($0)" }
        return HStack(spacing: 12) {
            IconTile(systemImage: "wifi", color: .brandAccent)
            VStack(alignment: .leading, spacing: 1) {
                Text(wlan.wlanName).font(.body.weight(.semibold))
                Text([band, vlan].compactMap { $0 }.joined(separator: ", "))
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .accessibilityElement(children: .combine)
    }

    private var facts: [Fact] {
        [
            fact("IP", ap.ipAddress, copy: true),
            fact("MAC", ap.macAddress, copy: true),
            fact("Serial", ap.serial, copy: true),
            fact("Model", ap.model),
            fact("Firmware", ap.firmware),
        ].compactMap { $0 }
    }

    private func fact(_ label: String, _ value: String?, copy: Bool = false) -> Fact? {
        value.flatMap(ClientDetails.meaningful).map { Fact(label: label, value: $0, isCopyable: copy) }
    }
}

// MARK: - Radios

private struct APRadiosTab: View {
    let radios: [Radio]

    var body: some View {
        if radios.isEmpty {
            ContentUnavailableView("No radios", systemImage: "antenna.radiowaves.left.and.right.slash",
                                   description: Text("Central has no radio details for this access point."))
        } else {
            ScrollView {
                VStack(spacing: 14) {
                    ForEach(radios) { radio in card(radio) }
                }
                .frame(maxWidth: 700)
                .padding(16)
                .frame(maxWidth: .infinity)
            }
        }
    }

    private func card(_ radio: Radio) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 12) {
                IconTile(systemImage: "antenna.radiowaves.left.and.right", color: .brandAccent)
                VStack(alignment: .leading, spacing: 1) {
                    Text(radio.band.isEmpty ? "Radio \(radio.index)" : ClientFacts.band(radio.band)).font(.title3.bold())
                    if let ssid = radio.ssid { Text(ssid).font(.subheadline).foregroundStyle(.secondary) }
                }
            }
            .accessibilityElement(children: .combine)
            HStack(spacing: 12) {
                StatText(value: radio.channel.map { "\($0)" } ?? "\u{2013}", label: "Channel")
                StatText(value: radio.clientCount.formatted(), label: "Clients")
                if let throughput = radio.throughput {
                    StatText(value: throughput.formatted(.number.precision(.fractionLength(0))), label: "Mbps")
                }
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardStyle(cornerRadius: 24)
    }
}

// MARK: - Clients

private struct APClientsTab: View {
    let clients: [CentralClient]
    /// Clients Central counts on this access point, whether or not it lists them.
    let reportedCount: Int

    var body: some View {
        List {
            ForEach(clients) { client in
                NavigationLink(value: client) {
                    ClientRowView(client: client)
                }
                .listRowBackground(Color.cardBackground)
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .overlay {
            if clients.isEmpty {
                if reportedCount > 0 {
                    ContentUnavailableView("Clients not listed", systemImage: "person.2.slash",
                                           description: Text("Central counts \(reportedCount) here but didn\u{2019}t list them."))
                } else {
                    ContentUnavailableView("No clients", systemImage: "person.2.slash",
                                           description: Text("Nobody is connected to this access point."))
                }
            }
        }
    }
}

#Preview {
    NavigationStack {
        APDetailView(ap: AccessPoint(serial: "AP001", name: "AP-Lobby", model: "AP-515", status: .up,
                                     ipAddress: "10.0.1.10", macAddress: "AA:BB:CC:DD:EE:01", firmware: "10.4.1.0",
                                     uptime: 864_000, site: "HQ Campus", clientCount: 24),
                     apiClient: PreviewMockClient())
            .networkDestinations(apiClient: PreviewMockClient())
    }
}
