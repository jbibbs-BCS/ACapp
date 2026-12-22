import SwiftUI

extension View {
    /// The app's one card surface. Lift comes from the background contrast, not borders or shadows.
    func cardStyle(cornerRadius: CGFloat = 22) -> some View {
        background(Color.cardBackground)
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }
}
