import SwiftUI
import UIKit

/// Labelled values under a heading, with a copy button where one is useful.
struct FactCard: View {
    let title: String
    let facts: [Fact]

    @State private var copiedLabel: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text(title).font(.headline).padding(.horizontal, 6)
            VStack(spacing: 0) {
                ForEach(facts) { fact in
                    if fact.id != facts.first?.id { Divider().padding(.leading, 18) }
                    row(fact)
                }
            }
            .padding(.vertical, 3)
            .cardStyle()
        }
        .sensoryFeedback(.success, trigger: copiedLabel) { _, new in new != nil }
        .task(id: copiedLabel) {
            guard copiedLabel != nil else { return }
            try? await Task.sleep(for: .seconds(1.5))
            if !Task.isCancelled { copiedLabel = nil }
        }
    }

    private func row(_ fact: Fact) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(fact.label)
                .foregroundStyle(.secondary)
                .frame(width: 104, alignment: .leading)
            Text(fact.value)
                .fontWeight(.medium)
                .monospacedDigit()
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
            if fact.isCopyable {
                Button {
                    UIPasteboard.general.string = fact.value
                    copiedLabel = fact.label
                } label: {
                    Image(systemName: copiedLabel == fact.label ? "checkmark" : "square.on.square")
                        .contentTransition(.symbolEffect(.replace))
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(copiedLabel == fact.label ? Color.healthGood : Color.brandAccent)
                .accessibilityLabel("Copy \(fact.label)")
                .padding(.vertical, -8)
            }
        }
        .font(.subheadline)
        .padding(.leading, 18)
        .padding(.trailing, fact.isCopyable ? 6 : 18)
        .padding(.vertical, 14)
    }
}
