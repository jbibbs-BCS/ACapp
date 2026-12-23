import SwiftUI

extension View {
    /// A list row that can stand for the page shown beside the list.
    func selectableRow(isSelected: Bool) -> some View {
        listRowBackground(ZStack {
            Color.cardBackground
            if isSelected { Color.brandAccent.opacity(0.16) }
        })
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
