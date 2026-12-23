import SwiftUI

/// One choice in a row of filters.
struct FilterChip: View {
    let label: String
    var count: String?
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Text(label)
                if let count { Text(count).monospacedDigit().opacity(0.75) }
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(isSelected ? Color.onAccent : Color.primary)
            .padding(.horizontal, 15)
            .frame(minHeight: 44)
            .background(isSelected ? Color.brandAccent : Color.cardBackground, in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
