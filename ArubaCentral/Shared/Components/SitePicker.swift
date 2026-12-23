import SwiftUI

struct SiteOption: Identifiable, Equatable {
    let name: String
    var count: Int?
    var down = 0

    var id: String { name }
}

/// A searchable list of sites with "All sites" at the top.
struct SitePicker: View {
    let options: [SiteOption]
    let selected: String?
    var allLabel = "All sites"
    let onSelect: (String?) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    private var shown: [SiteOption] {
        query.isEmpty ? options : options.filter { $0.name.localizedCaseInsensitiveContains(query) }
    }

    var body: some View {
        NavigationStack {
            List {
                if query.isEmpty {
                    row(allLabel, count: options.compactMap(\.count).reduce(0, +), down: 0, isSelected: selected == nil) {
                        onSelect(nil)
                    }
                }
                ForEach(shown) { option in
                    row(option.name, count: option.count, down: option.down, isSelected: option.name == selected) {
                        onSelect(option.name)
                    }
                }
            }
            .listStyle(.insetGrouped)
            .overlay {
                if shown.isEmpty, !query.isEmpty { ContentUnavailableView.search(text: query) }
            }
            .navigationTitle("Choose a site")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Find a site")
            .autocorrectionDisabled()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func row(_ name: String, count: Int?, down: Int, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button {
            action()
            dismiss()
        } label: {
            HStack(spacing: 8) {
                Text(name).foregroundStyle(Color.primary).fontWeight(isSelected ? .semibold : .regular)
                if let count, count > 0 {
                    Text(count.formatted()).foregroundStyle(.secondary).monospacedDigit()
                }
                Spacer()
                if down > 0 {
                    Text("\(down) down").font(.subheadline.weight(.semibold)).foregroundStyle(Color.healthCritical)
                }
                if isSelected {
                    Image(systemName: "checkmark").fontWeight(.semibold).foregroundStyle(Color.brandAccent)
                }
            }
        }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// A filter chip that opens the site picker.
struct SiteChip: View {
    let site: String?
    var allLabel = "All sites"
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: "building.2").font(.footnote.weight(.semibold))
                Text(site ?? allLabel)
                Image(systemName: "chevron.down").font(.caption2.weight(.bold))
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(site == nil ? Color.primary : Color.onAccent)
            .padding(.horizontal, 14)
            .frame(minHeight: 44)
            .background(site == nil ? Color.cardBackground : Color.brandAccent, in: Capsule())
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Site: \(site ?? allLabel)")
        .accessibilityHint("Opens the list of sites")
    }
}
