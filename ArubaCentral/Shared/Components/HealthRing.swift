import SwiftUI

/// A percentage drawn as a ring, labelled with itself unless given other text.
struct HealthRing: View {
    let percent: Int
    let color: Color
    var text: String?
    var track = Color.cardBorder
    var textColor = Color.primary
    var size: CGFloat = 78

    var body: some View {
        ZStack {
            Circle().stroke(track, lineWidth: size * 0.1)
            Circle()
                .trim(from: 0, to: CGFloat(min(100, max(0, percent))) / 100)
                .stroke(color, style: StrokeStyle(lineWidth: size * 0.1, lineCap: .butt))
                .rotationEffect(.degrees(-90))
            Text(text ?? "\(percent)%")
                .font(.system(size: size * 0.26, weight: .bold))
                .monospacedDigit()
                .foregroundStyle(textColor)
        }
        .padding(size * 0.05)
        .frame(width: size, height: size)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Health \(percent) percent")
    }
}
