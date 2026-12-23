import SwiftUI

struct SwitchDetailView: View {
    private enum Tab: String, CaseIterable, Identifiable {
        case overview = "Overview", ports = "Ports", vlans = "VLANs"
        var id: String { rawValue }
    }

    @StateObject private var viewModel: SwitchDetailViewModel
    @State private var tab: Tab
    @State private var testKind: DeviceTestKind?
    @State private var isConfirmingLocate = false
    private let apiClient: CentralAPIClientProtocol
    private let highlightedPort: String?

    /// With a port to highlight, the page opens on Ports with it selected.
    init(sw: CentralSwitch, apiClient: CentralAPIClientProtocol, highlightedPort: String? = nil) {
        _viewModel = StateObject(wrappedValue: SwitchDetailViewModel(sw: sw, apiClient: apiClient))
        _tab = State(initialValue: highlightedPort == nil ? .overview : .ports)
        self.apiClient = apiClient
        self.highlightedPort = highlightedPort
    }

    private var sw: CentralSwitch { viewModel.sw }
    /// Nil for a model the app doesn't recognise, which hides the actions.
    private var target: PortBounceTarget? { PortBounceTarget(sw, vitals: viewModel.vitals) }

    var body: some View {
        Group {
            switch tab {
            case .overview:
                SwitchOverviewTab(sw: sw, vitals: viewModel.vitals, site: viewModel.site, apiClient: apiClient)
            case .ports:
                LoadStateView(state: viewModel.portsState, content: { ports in
                    SwitchPortsView(ports: ports, bounceTarget: target, apiClient: apiClient, highlightedPort: highlightedPort,
                                    switchId: sw.stackId ?? sw.serial, power: viewModel.power,
                                    loadPower: { await viewModel.loadPower() })
                }, retry: { Task { await viewModel.load() } })
            case .vlans:
                LoadStateView(state: viewModel.vlansState, content: { vlans in
                    SwitchVLANsView(vlans: vlans, highlightedPort: highlightedPort)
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
        .navigationTitle(sw.name)
        .navigationSubtitle([sw.model, sw.siteName].compactMap { $0 }.joined(separator: ", "))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { if target != nil { actionMenu } }
        .sheet(item: $testKind) { kind in
            if let target { DeviceTestView(kind: kind, target: DeviceTestTarget(target), apiClient: apiClient) }
        }
        .confirmationDialog("Blink the locator light on \(sw.name)?", isPresented: $isConfirmingLocate, titleVisibility: .visible) {
            Button("Blink Light") { if let target { Task { await viewModel.locate(target) } } }
        }
        .alert(viewModel.actionMessage?.title ?? "", isPresented: Binding(
            get: { viewModel.actionMessage != nil },
            set: { if !$0 { viewModel.actionMessage = nil } }
        )) {
            Button("OK") { viewModel.actionMessage = nil }
        } message: { Text(viewModel.actionMessage?.text ?? "") }
        .refreshable { await viewModel.refresh() }
        .task { await viewModel.load() }
    }
}

private extension SwitchDetailView {
    @ToolbarContentBuilder
    var actionMenu: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            Menu("Actions", systemImage: "ellipsis") {
                Button("Ping", systemImage: "dot.radiowaves.right") { testKind = .ping }
                Button("Traceroute", systemImage: "point.topleft.down.to.point.bottomright.curvepath") { testKind = .traceroute }
                Button("Blink Locator Light", systemImage: "light.beacon.max") { isConfirmingLocate = true }
                Button("Copy Diagnostics", systemImage: "doc.on.clipboard") { Task { await viewModel.copyReport() } }
            }
        }
    }
}

// MARK: - Overview

private struct SwitchOverviewTab: View {
    let sw: CentralSwitch
    let vitals: SwitchVitals?
    let site: Site?
    let apiClient: CentralAPIClientProtocol

    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                statusCard
                FactCard(title: "Details", facts: facts)
                TrendsLinkCard(source: .networkSwitch(id: sw.stackId ?? sw.serial),
                               hasPortReadings: PortBounceTarget(sw, vitals: vitals)?.platform.hasPortReadings ?? true,
                               name: sw.name, apiClient: apiClient)
                HistoryLinkCard(subject: HistorySubject(context: .networkSwitch, id: sw.serial, name: sw.name, siteName: sw.siteName),
                                apiClient: apiClient)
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
                IconTile(systemImage: statusImage, color: statusColor)
                VStack(alignment: .leading, spacing: 1) {
                    Text(statusTitle).font(.title3.bold())
                    if sw.status == .up, let uptime = sw.uptime {
                        Text("Up \(UptimeText.short(uptime))").font(.subheadline).foregroundStyle(.secondary)
                    }
                }
            }
            .accessibilityElement(children: .combine)
            if let vitals {
                if !vitals.reasons.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(vitals.reasons, id: \.self) { Label(SwitchVitals.plain($0), systemImage: "exclamationmark.triangle") }
                    }
                    .font(.subheadline)
                    .foregroundStyle(statusColor)
                }
                gauges(vitals)
                if let used = vitals.poeUsed, let available = vitals.poeAvailable, available > 0 {
                    Text("PoE is supplying \(Int(used.rounded())) of \(Int(available.rounded())) watts.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardStyle(cornerRadius: 26)
    }

    @ViewBuilder
    private func gauges(_ vitals: SwitchVitals) -> some View {
        if vitals.cpu != nil || vitals.memory != nil || vitals.poePercent != nil || vitals.temperature != nil {
            HStack(alignment: .top, spacing: 8) {
                if let cpu = vitals.cpu { gauge("CPU", percent: cpu, color: load(cpu)) }
                if let memory = vitals.memory { gauge("Memory", percent: memory, color: load(memory)) }
                if let poe = vitals.poePercent { gauge("PoE", percent: poe, color: load(poe)) }
                if let temperature = vitals.temperature {
                    // Safe temperatures differ by model, so this one isn't judged.
                    gauge("Temp", percent: temperature, color: .brandAccent, text: "\(Int(temperature.rounded()))\u{B0}C")
                }
            }
        }
    }

    private func gauge(_ name: String, percent: Double, color: Color, text: String? = nil) -> some View {
        let value = Int(percent.rounded())
        return VStack(spacing: 6) {
            HealthRing(percent: value, color: color, text: text, size: 70)
            Text(name).font(.footnote).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(name): \(text ?? "\(value) percent")")
    }

    private func load(_ percent: Double) -> Color {
        percent >= 95 ? .healthCritical : percent >= 80 ? .healthWarning : .healthGood
    }

    private var isUnwell: Bool {
        guard let health = vitals?.health?.lowercased() else { return false }
        return health == "poor" || health == "fair"
    }

    private var statusTitle: String {
        switch sw.status {
        case .down:    return "Offline"
        case .unknown: return "Status unknown"
        case .up:
            if isUnwell { return "Online, \(vitals?.health?.lowercased() ?? "") health" }
            return vitals?.health == nil ? "Online" : "Online and healthy"
        }
    }

    private var statusColor: Color {
        guard sw.status == .up, isUnwell else { return sw.status.color }
        return vitals?.health?.lowercased() == "poor" ? .healthCritical : .healthWarning
    }

    private var statusImage: String { sw.status == .up && isUnwell ? "exclamationmark.triangle" : sw.status.systemImage }

    private var facts: [Fact] {
        [
            fact("IP", sw.ipAddress, copy: true),
            fact("MAC", sw.macAddress, copy: true),
            fact(sw.isStacked ? "Conductor" : "Serial", sw.serial, copy: true),
            fact("Model", sw.model),
            fact("Part number", vitals?.partNumber),
            fact("Firmware", sw.firmware),
            fact("Config", vitals?.configStatus),
            fact("Changed", vitals?.lastConfigChange?.formatted(.relative(presentation: .named))),
            fact("Last restart", vitals?.lastRestartReason),
        ].compactMap { $0 }
    }

    private func fact(_ label: String, _ value: String?, copy: Bool = false) -> Fact? {
        value.flatMap(ClientDetails.meaningful).map { Fact(label: label, value: $0, isCopyable: copy) }
    }
}

// MARK: - VLANs

private struct SwitchVLANsView: View {
    let vlans: [VLAN]
    let highlightedPort: String?

    @State private var openID: Int?

    var body: some View {
        if vlans.isEmpty {
            ContentUnavailableView("No VLANs", systemImage: "point.3.connected.trianglepath.dotted",
                                   description: Text("Central has no VLAN list for this switch."))
        } else {
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(vlans.sorted { $0.vlanId < $1.vlanId }) { vlan in
                        if vlan.id != vlans.map(\.vlanId).min() { Divider().padding(.leading, 78) }
                        row(vlan)
                    }
                }
                .cardStyle()
                .frame(maxWidth: 700)
                .padding(16)
                .frame(maxWidth: .infinity)
            }
            .onAppear {
                if openID == nil, let highlightedPort {
                    openID = vlans.first { $0.untaggedPorts.contains { matches($0, highlightedPort) } }?.id
                }
            }
        }
    }

    private func row(_ vlan: VLAN) -> some View {
        let isOpen = openID == vlan.id
        return VStack(alignment: .leading, spacing: 0) {
            Button { withAnimation(.snappy) { openID = isOpen ? nil : vlan.id } } label: {
                HStack(spacing: 14) {
                    Text(verbatim: "\(vlan.vlanId)")
                        .font(.body.bold())
                        .monospacedDigit()
                        .foregroundStyle(Color.brandAccent)
                        .frame(minWidth: 50, minHeight: 36)
                        .background(Color.brandAccent.opacity(0.12), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                    VStack(alignment: .leading, spacing: 1) {
                        Text(vlan.name ?? "VLAN \(vlan.vlanId)").font(.body.weight(.semibold))
                        Text("\(vlan.untaggedPorts.count) untagged, \(vlan.taggedPorts.count) tagged")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.down")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .rotationEffect(.degrees(isOpen ? 180 : 0))
                        .accessibilityHidden(true)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint(isOpen ? "Hides its ports" : "Shows its ports")
            if isOpen {
                VStack(alignment: .leading, spacing: 12) {
                    portChips("Untagged", vlan.untaggedPorts)
                    portChips("Tagged", vlan.taggedPorts)
                    if vlan.untaggedPorts.isEmpty, vlan.taggedPorts.isEmpty {
                        Text("No ports use this VLAN.").font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 16)
            }
        }
    }

    @ViewBuilder
    private func portChips(_ title: String, _ ports: [String]) -> some View {
        if !ports.isEmpty {
            VStack(alignment: .leading, spacing: 7) {
                Text(title).font(.footnote).foregroundStyle(.secondary)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 62), spacing: 6)], alignment: .leading, spacing: 6) {
                    ForEach(ports.map(SwitchInterface.plainPort).sorted { $0.localizedStandardCompare($1) == .orderedAscending }, id: \.self) { port in
                        let isHighlighted = highlightedPort.map { matches(port, $0) } ?? false
                        Text(port)
                            .font(.footnote.weight(.semibold))
                            .monospacedDigit()
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                            .foregroundStyle(isHighlighted ? Color.onAccent : Color.brandAccent)
                            .frame(maxWidth: .infinity, minHeight: 28)
                            .background(isHighlighted ? Color.brandAccent : Color.brandAccent.opacity(0.12),
                                        in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                    }
                }
            }
        }
    }

    private func matches(_ a: String, _ b: String) -> Bool {
        SwitchInterface.plainPort(a).caseInsensitiveCompare(SwitchInterface.plainPort(b)) == .orderedSame
    }
}

#Preview {
    NavigationStack {
        SwitchDetailView(
            sw: CentralSwitch(serial: "SW001", name: "SW-Core-1", model: "CX 6300M", status: .up, ipAddress: "10.0.0.1",
                              macAddress: "BB:CC:DD:EE:FF:01", firmware: "10.10.1040", uptime: 2_592_000, site: "HQ Campus",
                              stackId: nil),
            apiClient: PreviewMockClient(), highlightedPort: "1/1/14"
        )
        .networkDestinations(apiClient: PreviewMockClient())
    }
}
