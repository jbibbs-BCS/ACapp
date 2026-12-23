import SwiftUI

struct OfflineBannerView: View {
    /// When the data on screen was fetched, if it is a saved copy.
    var savedCopyDate: Date?

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "wifi.slash")
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(savedCopyDate == nil ? "No Internet Connection" : "Can\u{2019}t Reach Central")
                    .font(.footnote.bold())
                if let savedText { Text(savedText).font(.footnote) }
            }
            Spacer()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(Color(.systemOrange).opacity(0.15))
        .background(Color.appBackground)
        .overlay(
            Rectangle()
                .frame(height: 1)
                .foregroundStyle(Color(.systemOrange).opacity(0.4)),
            alignment: .bottom
        )
        .accessibilityElement(children: .combine)
        .accessibilityLabel(offlineBannerAccessibilityLabel)
    }

    private var offlineBannerAccessibilityLabel: String {
        return "\(savedCopyDate == nil ? "No Internet Connection" : "Can\u{2019}t reach Central"). \(savedText ?? "")"
    }

    private var savedText: String? {
        savedCopyDate.map { "Showing saved data from \($0.formatted(date: .abbreviated, time: .shortened)). It may have changed." }
    }
}

#Preview {
    VStack(spacing: 0) {
        OfflineBannerView()
        Spacer()
    }
}
