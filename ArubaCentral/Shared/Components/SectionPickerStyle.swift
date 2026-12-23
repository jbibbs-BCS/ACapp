import SwiftUI

extension View {
    /// The tabs at the top of a device page, for a `Picker` in a top safe area inset.
    func sectionPickerStyle() -> some View {
        pickerStyle(.segmented)
            .controlSize(.large)
            // Nearly solid, so content scrolling underneath doesn't show through the labels.
            .background(Color.appBackground.opacity(0.94), in: Capsule())
            .frame(maxWidth: 700)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
    }
}
