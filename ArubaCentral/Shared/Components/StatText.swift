import SwiftUI

/// A large number over a small label.
struct StatText: View {
    let value: String
    let label: String
    var isBad = false

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(value)
                .font(.title2.bold())
                .monospacedDigit()
                .foregroundStyle(isBad ? Color.healthCritical : Color.primary)
                .contentTransition(.numericText())
            Text(label)
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(label): \(value)")
    }
}
