import SwiftUI

struct SwitchPortsView: View {
    let ports: [SwitchInterface]
    let bounceTarget: PortBounceTarget?
    let apiClient: CentralAPIClientProtocol
    /// The port someone came here for, as their client reports it.
    let highlightedPort: String?

    @State private var selectedID: String?
    @State private var bounceKind: PortBounceKind?
    @State private var isTestingCable = false
    @State private var showsPower = false
    let switchId: String
    let power: LoadState<[String: PortPower]>
    let loadPower: () async -> Void

    private var selected: SwitchInterface? { ports.first { $0.id == selectedID } }

    var body: some View {
        let faceplate = PortFaceplate(ports)
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    if let highlightedPort, PortFaceplate.port(matching: highlightedPort, in: ports) == nil {
                        Label("Port \(SwitchInterface.plainPort(highlightedPort)) isn\u{2019}t in this switch\u{2019}s list.",
                              systemImage: "questionmark.circle")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    if bounceTarget?.platform.hasPortReadings ?? true { powerBar }
                    ForEach(faceplate.sections) { section in
                        sectionCard(section, showsTitle: faceplate.sections.count > 1)
                    }
                    legend
                    if !faceplate.others.isEmpty { othersCard(faceplate.others) }
                    if let selected {
                        PortPanel(port: selected, isUplink: isUplink(selected), bounceTarget: bounceTarget,
                                  apiClient: apiClient, switchId: switchId, power: watts(selected),
                                  onStep: { step($0, in: faceplate.ordered) },
                                  onBounce: { bounceKind = $0 }, onCableTest: { isTestingCable = true })
                            .id(Self.panelID)
                    }
                }
                .frame(maxWidth: 900)
                .padding(16)
                .frame(maxWidth: .infinity)
            }
            .onAppear {
                if selectedID == nil { selectedID = PortFaceplate.port(matching: highlightedPort, in: ports)?.id }
            }
            .onChange(of: selectedID) {
                guard selectedID != nil else { return }
                withAnimation(.snappy) { proxy.scrollTo(Self.panelID, anchor: .bottom) }
            }
        }
        .sheet(isPresented: $isTestingCable) {
            if let selected, let bounceTarget {
                DeviceTestView(kind: .cable, target: DeviceTestTarget(bounceTarget), port: selected,
                               warning: bounceTarget.warning(for: selected), apiClient: apiClient)
            }
        }
        .sheet(item: $bounceKind) { kind in
            if let selected, let bounceTarget {
                PortBounceView(port: selected, kind: kind, target: bounceTarget, apiClient: apiClient)
            }
        }
    }

    private static let panelID = "panel"

    private func watts(_ port: SwitchInterface) -> PortPower? { power.value?[port.portId.lowercased()] }

    /// Switches the faceplate between port numbers alone and what each port supplies.
    private var powerBar: some View {
        HStack(spacing: 12) {
            FilterChip(label: "Show power", isSelected: showsPower) {
                showsPower.toggle()
                if showsPower { Task { await loadPower() } }
            }
            if showsPower {
                switch power {
                case .idle, .loading:
                    ProgressView()
                case .loaded(let readings):
                    let total = readings.values.reduce(0) { $0 + $1.watts }
                    Text(readings.isEmpty ? "Central has no readings" : "\(Int(total.rounded())) W in use")
                        .font(.subheadline).foregroundStyle(.secondary)
                case .error(let error):
                    Text(error.userMessage).font(.subheadline).foregroundStyle(Color.healthCritical)
                }
            }
            Spacer(minLength: 0)
        }
    }

    /// Watts for a jack while power is showing, or nil.
    private func caption(_ port: SwitchInterface) -> String? {
        guard showsPower, power.value?.isEmpty == false else { return nil }
        guard let reading = watts(port), reading.watts > 0 else { return "\u{2013}" }
        return reading.watts.formatted(.number.precision(.fractionLength(reading.watts < 10 ? 1 : 0)))
    }

    private func isUplink(_ port: SwitchInterface) -> Bool {
        port.isUplink || bounceTarget?.uplinks.contains(port.portId) == true
    }

    private func sectionCard(_ section: PortFaceplate.Section, showsTitle: Bool) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            if showsTitle, !section.prefix.isEmpty {
                Text("Ports \(section.prefix)").font(.subheadline.weight(.semibold))
            }
            // One block per line on a phone; side by side, like a 48-port switch, where there is room.
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 320), spacing: 16)], spacing: 16) {
                ForEach(section.blocks) { block in blockView(block) }
            }
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 14)
        .cardStyle()
    }

    /// Two rows of twelve with a gap in the middle, as the jacks are grouped on the switch.
    private func blockView(_ block: PortFaceplate.Block) -> some View {
        let columns = PortFaceplate.columns
        return VStack(spacing: 4) {
            ForEach(0..<2, id: \.self) { row in
                HStack(spacing: 3) {
                    ForEach(0..<columns, id: \.self) { column in
                        // A spacer of its own, so every jack keeps the same width.
                        if column == columns / 2 { Color.clear.frame(width: 3, height: 1) }
                        jack(block, at: row * columns + column)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func jack(_ block: PortFaceplate.Block, at index: Int) -> some View {
        if index < block.cells.count, let port = block.cells[index].port {
            PortCell(port: port, caption: caption(port), isSelected: port.id == selectedID, isUplink: isUplink(port)) { selectedID = port.id }
        } else {
            Color.clear.frame(maxWidth: .infinity).frame(height: PortCell.jackHeight)
        }
    }

    /// Steps to a neighbouring port, since the jacks are small to tap.
    private func step(_ offset: Int, in ordered: [SwitchInterface]) {
        guard let index = ordered.firstIndex(where: { $0.id == selectedID }),
              ordered.indices.contains(index + offset) else { return }
        selectedID = ordered[index + offset].id
    }

    private var legend: some View {
        let up = ports.filter { $0.status == .up }.count
        let down = ports.filter { $0.status == .down }.count
        let disabled = ports.count - up - down
        return HStack(spacing: 16) {
            Text("\(up) up").foregroundStyle(Color.healthGood)
            Text("\(down) down, dashed").foregroundStyle(.secondary)
            if disabled > 0 { Text("\(disabled) off, struck out").foregroundStyle(.secondary) }
        }
        .font(.footnote.weight(.medium))
        .padding(.horizontal, 6)
    }

    private func othersCard(_ others: [SwitchInterface]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Other interfaces").font(.subheadline.weight(.semibold))
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 92), spacing: 7)], spacing: 7) {
                ForEach(others) { port in
                    PortCell(port: port, name: port.portId, isSelected: port.id == selectedID, isUplink: isUplink(port)) {
                        selectedID = port.id
                    }
                }
            }
        }
        .padding(14)
        .cardStyle()
    }
}

private struct PortCell: View {
    let port: SwitchInterface
    var name: String?
    /// Shown under the port number, in place of the uplink arrow.
    var caption: String?
    let isSelected: Bool
    let isUplink: Bool
    let action: () -> Void

    static let jackHeight: CGFloat = 34
    private var isJack: Bool { name == nil }

    var body: some View {
        Button(action: action) {
            VStack(spacing: 0) {
                if isUplink, caption == nil { Image(systemName: "arrow.up").font(.system(size: 8, weight: .heavy)) }
                Text(name ?? PortFaceplate.shortName(port.portId))
                    .strikethrough(port.status == .disabled)
                    .font(caption == nil ? nil : .system(size: 9, weight: .medium))
                if let caption { Text(caption) }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .font(isJack ? .caption.weight(.semibold) : .subheadline.weight(.semibold))
            .monospacedDigit()
            .foregroundStyle(foreground)
            .frame(maxWidth: .infinity)
            .frame(height: isJack ? Self.jackHeight : 44)
            .background(background, in: shape)
            .overlay {
                if port.status == .down {
                    shape.strokeBorder(Color.statusNeutral.opacity(0.7), style: StrokeStyle(lineWidth: isJack ? 1 : 1.5, dash: [3, 2]))
                }
            }
            .overlay {
                if isSelected { shape.inset(by: isJack ? -2.5 : -4).stroke(Color.brandAccent, lineWidth: isJack ? 2.5 : 3) }
            }
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(spokenLabel)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var spokenLabel: String {
        var parts = ["Port \(port.portId)", port.status.rawValue.lowercased()]
        if isUplink { parts.append("uplink") }
        if let caption { parts.append("\(caption) watts") }
        return parts.joined(separator: ", ")
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: isJack ? 6 : 10, style: .continuous) }

    private var foreground: Color {
        guard port.status == .up else { return .statusNeutral }
        return isUplink ? .brandAccent : .healthGood
    }

    private var background: Color {
        switch port.status {
        case .up:       return foreground.opacity(0.14)
        case .down:     return .clear
        case .disabled: return .statusNeutral.opacity(0.14)
        }
    }
}

/// What is on the selected port and what can be done to it.
private struct PortPanel: View {
    let port: SwitchInterface
    let isUplink: Bool
    let bounceTarget: PortBounceTarget?
    let apiClient: CentralAPIClientProtocol
    let switchId: String
    /// Nil until power has been shown, or if Central has no reading.
    let power: PortPower?
    /// Moves the selection by this many ports.
    let onStep: (Int) -> Void
    let onBounce: (PortBounceKind) -> Void
    let onCableTest: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text("Port \(port.portId)").font(.title3.bold())
                    Spacer()
                    if isUplink { Text("Uplink").font(.subheadline.weight(.semibold)).foregroundStyle(Color.brandAccent) }
                    stepButton("Previous port", "chevron.left", -1)
                    stepButton("Next port", "chevron.right", 1)
                }
                Text(summary).font(.subheadline).foregroundStyle(.secondary)
                if let description = port.description { Text(description).font(.subheadline) }
            }
            if let neighbour = port.neighbour { neighbourRow(neighbour) }
            if let vlans = port.allowedVlanIds, vlans.count > 1 {
                LabeledContent("Allowed VLANs") {
                    Text(vlans.sorted().map(String.init).joined(separator: ", ")).multilineTextAlignment(.trailing)
                }
                .font(.subheadline)
            }
            if let sent = port.txBytes, let received = port.rxBytes {
                LabeledContent("Traffic", value: "\(bytes(sent)) out, \(bytes(received)) in")
                    .font(.subheadline)
            }
            if let poe = port.poeText { LabeledContent("PoE", value: poe).font(.subheadline) }
            if let reason = port.errorReason { LabeledContent("Problem", value: reason).font(.subheadline) }
            if let power {
                LabeledContent("Power", value: power.deniedCount > 0 ? "\(power.text), denied \(power.deniedCount) times" : power.text)
                    .font(.subheadline)
            }
            if bounceTarget?.platform.hasPortReadings ?? true { trendsLink }
            if bounceTarget != nil {
                HStack(spacing: 10) {
                    actionButton("Bounce Port", "arrow.trianglehead.2.clockwise") { onBounce(.link) }
                    actionButton("Bounce PoE", "bolt") { onBounce(.power) }
                }
                actionButton("Test Cable", "cable.connector", action: onCableTest)
            }
        }
        .padding(18)
        .cardStyle()
    }

    private var trendsLink: some View {
        let source = TrendSource.port(switchId: switchId, port: port.portId)
        return PageLink(id: "trends-\(switchId)-\(port.portId)") {
            TrendsView(source: source, charts: source.charts, name: "Port \(port.portId)", apiClient: apiClient)
        } label: {
            HStack {
                Label("Traffic and errors over time", systemImage: "chart.xyaxis.line")
                Spacer()
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
            }
            .font(.subheadline)
            .frame(minHeight: 32)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func stepButton(_ label: String, _ image: String, _ offset: Int) -> some View {
        Button { onStep(offset) } label: {
            Image(systemName: image)
                .font(.subheadline.weight(.bold))
                .foregroundStyle(Color.brandAccent)
                .frame(width: 44, height: 44)
                .background(Color.brandAccent.opacity(0.12), in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private func bytes(_ count: Int) -> String { Int64(count).formatted(.byteCount(style: .binary)) }

    private var summary: String {
        [port.status.rawValue, port.speedText, port.vlan.map { "VLAN \($0)" }].compactMap { $0 }.joined(separator: ", ")
    }

    @ViewBuilder
    private func neighbourRow(_ neighbour: String) -> some View {
        let label = LabeledContent("Connected") {
            Text(neighbour).fontWeight(.medium)
        }
        .font(.subheadline)
        if NeighbourDestinationResolver.isActionable(neighbour: neighbour, role: port.neighbourRole) {
            PageLink(id: "neighbour-\(neighbour)") {
                NeighbourResolutionView(neighbour: neighbour, role: port.neighbourRole, apiClient: apiClient)
            } label: {
                HStack(spacing: 8) {
                    label
                    Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                }
                .frame(minHeight: 32)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        } else {
            label
        }
    }

    private func actionButton(_ title: String, _ image: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: image)
                .font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity, minHeight: 48)
                .foregroundStyle(Color.brandAccent)
                .background(Color.brandAccent.opacity(0.12), in: Capsule())
        }
        .buttonStyle(.plain)
    }
}
