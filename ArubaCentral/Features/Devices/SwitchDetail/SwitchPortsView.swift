import SwiftUI

struct SwitchPortsView: View {
    let ports: [SwitchInterface]
    let bounceTarget: PortBounceTarget?
    let apiClient: CentralAPIClientProtocol
    /// The port someone came here for, as their client reports it.
    let highlightedPort: String?

    @State private var selectedID: String?
    @State private var bounceKind: PortBounceKind?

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
                    ForEach(faceplate.sections) { section in
                        sectionCard(section, showsTitle: faceplate.sections.count > 1)
                    }
                    legend
                    if !faceplate.others.isEmpty { othersCard(faceplate.others) }
                    if let selected {
                        PortPanel(port: selected, isUplink: isUplink(selected), bounceTarget: bounceTarget,
                                  apiClient: apiClient) { bounceKind = $0 }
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
        .sheet(item: $bounceKind) { kind in
            if let selected, let bounceTarget {
                PortBounceView(port: selected, kind: kind, target: bounceTarget, apiClient: apiClient)
            }
        }
    }

    private static let panelID = "panel"

    private func isUplink(_ port: SwitchInterface) -> Bool {
        port.isUplink || bounceTarget?.uplinks.contains(port.portId) == true
    }

    private func sectionCard(_ section: PortFaceplate.Section, showsTitle: Bool) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            if showsTitle, !section.prefix.isEmpty {
                Text("Ports \(section.prefix)").font(.subheadline.weight(.semibold))
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 290), spacing: 18)], spacing: 16) {
                ForEach(section.blocks) { block in
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 7), count: PortFaceplate.columns), spacing: 7) {
                        ForEach(block.cells) { cell in
                            if let port = cell.port {
                                PortCell(port: port, isSelected: port.id == selectedID, isUplink: isUplink(port)) {
                                    selectedID = port.id
                                }
                            } else {
                                Color.clear.frame(height: 44)
                            }
                        }
                    }
                }
            }
        }
        .padding(14)
        .cardStyle()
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
    let isSelected: Bool
    let isUplink: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 1) {
                if isUplink { Image(systemName: "arrow.up").font(.caption2.weight(.bold)) }
                Text(name ?? PortFaceplate.shortName(port.portId))
                    .strikethrough(port.status == .disabled)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
            .font(.subheadline.weight(.semibold))
            .monospacedDigit()
            .foregroundStyle(foreground)
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(background, in: shape)
            .overlay {
                if port.status == .down {
                    shape.strokeBorder(Color.statusNeutral.opacity(0.7), style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                }
            }
            .overlay {
                if isSelected { shape.inset(by: -4).stroke(Color.brandAccent, lineWidth: 3) }
            }
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Port \(port.portId), \(port.status.rawValue.lowercased())\(isUplink ? ", uplink" : "")")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: 10, style: .continuous) }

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
    let onBounce: (PortBounceKind) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text("Port \(port.portId)").font(.title3.bold())
                    Spacer()
                    if isUplink { Text("Uplink").font(.subheadline.weight(.semibold)).foregroundStyle(Color.brandAccent) }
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
            if bounceTarget != nil {
                HStack(spacing: 10) {
                    bounceButton("Bounce Port", "arrow.trianglehead.2.clockwise", .link)
                    bounceButton("Bounce PoE", "bolt", .power)
                }
            }
        }
        .padding(18)
        .cardStyle()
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
            NavigationLink {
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

    private func bounceButton(_ title: String, _ image: String, _ kind: PortBounceKind) -> some View {
        Button { onBounce(kind) } label: {
            Label(title, systemImage: image)
                .font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity, minHeight: 48)
                .foregroundStyle(Color.brandAccent)
                .background(Color.brandAccent.opacity(0.12), in: Capsule())
        }
        .buttonStyle(.plain)
    }
}
