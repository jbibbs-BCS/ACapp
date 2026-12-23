import SwiftUI

/// A heading over a card of rows divided by hairlines.
struct CardSection<Item, ID: Hashable, Row: View>: View {
    let title: String
    let items: [Item]
    let id: KeyPath<Item, ID>
    @ViewBuilder let row: (Item) -> Row

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text(title).font(.headline).padding(.horizontal, 6)
            VStack(spacing: 0) {
                ForEach(items, id: id) { item in
                    if item[keyPath: id] != items.first?[keyPath: id] { Divider().padding(.leading, 60) }
                    row(item)
                }
            }
            .cardStyle()
        }
    }
}

/// Padding and a chevron for a row that leads somewhere.
struct CardRow<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        HStack(spacing: 8) {
            content()
            Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.tertiary)
                .accessibilityHidden(true)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .contentShape(Rectangle())
    }
}
