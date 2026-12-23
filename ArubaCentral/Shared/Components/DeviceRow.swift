import SwiftUI

/// An access point, switch or stack in a list. The tile shows what it is and how it is doing.
struct DeviceRow: View {
    let item: DeviceItem
    var showsSite = true

    var body: some View {
        HStack(spacing: 12) {
            IconTile(systemImage: item.deviceType == .ap ? "wifi" : "xserve", color: item.status.color)
            VStack(alignment: .leading, spacing: 1) {
                Text(item.name).font(.body.weight(.semibold))
                Text(detail).font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            if item.status != .up { DeviceStatusBadge(status: item.status) }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(item.name), \(item.status.longLabel.lowercased()), \(detail)")
    }

    private var detail: String {
        var parts = [showsSite ? item.siteName : nil, item.model]
        if case .stack(let stack) = item {
            let down = item.downCount
            parts.append(down > 0 && down < stack.memberCount
                         ? "\(down) of \(stack.memberCount) members down" : "stack of \(stack.memberCount)")
        } else if item.status == .up, let uptime = item.uptime {
            parts.append("up \(UptimeText.short(uptime))")
        }
        return parts.compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", ")
    }
}

/// A row that opens its device, or reports the choice in layouts with a detail column.
struct DeviceLink<Label: View>: View {
    let item: DeviceItem
    var onSelect: ((SearchResult) -> Void)?
    @ViewBuilder let label: () -> Label

    var body: some View {
        if let onSelect {
            Button { onSelect(item.target) } label: { label().contentShape(Rectangle()) }
                .buttonStyle(.plain)
        } else {
            switch item {
            case .ap(let ap):       NavigationLink(value: ap, label: label)
            case .switch_(let sw):  NavigationLink(value: sw, label: label)
            case .stack(let stack): NavigationLink(value: stack.representative, label: label)
            }
        }
    }
}
