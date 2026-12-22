import SwiftUI

struct DeviceStatusBadge: View {
    let status: DeviceStatus

    var body: some View {
        // The symbol carries the meaning too, so status never depends on color alone.
        Label(status.label, systemImage: status.systemImage)
            .labelStyle(.titleAndIcon)
            .imageScale(.small)
            .font(.caption.weight(.semibold))
            .foregroundStyle(status.color)
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(status.color.opacity(0.12), in: Capsule())
            .accessibilityHidden(true) // parent row provides combined accessibility label
    }
}

#Preview {
    HStack(spacing: 10) {
        DeviceStatusBadge(status: .up)
        DeviceStatusBadge(status: .down)
        DeviceStatusBadge(status: .unknown)
    }
    .padding()
}
