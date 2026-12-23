import SwiftUI

struct AlertDetailView: View {
    let alert: CentralAlert
    /// The devices its text names, once found.
    var devices: [SearchResult] = []
    let onAcknowledge: (AlertClearReason) -> Void
    var onDefer: (AlertDeferral) -> Void = { _ in }

    @State private var showingConfirm = false
    @State private var showingDefer = false

    var body: some View {
        List {
            Section {
                HStack(spacing: 12) {
                    Image(systemName: alert.severity.systemImage)
                        .foregroundStyle(alert.severity.color)
                        .font(.title2)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(alert.name)
                            .font(.headline)
                        AlertSeverityBadgeView(severity: alert.severity)
                    }
                }
                .padding(.vertical, 4)
            }
            .listRowBackground(Color.cardBackground)

            if !devices.isEmpty {
                Section(devices.count == 1 ? "Device" : "Devices") {
                    ForEach(devices) { SearchResultLink(result: $0) }
                }
                .listRowBackground(Color.cardBackground)
            }

            Section("Details") {
                if let summary = alert.description {
                    Text(summary).font(.body).foregroundStyle(.secondary)
                }
                if let category = alert.category {
                    LabeledContent("Category", value: category)
                }
                if let deviceType = alert.deviceType {
                    LabeledContent("Device Type", value: deviceType)
                }
                if let priority = alert.priority {
                    LabeledContent("Priority", value: priority)
                }
                if let state = alert.status {
                    LabeledContent("State", value: state)
                }
                LabeledContent("Created", value: alert.createdAt.formatted(date: .abbreviated, time: .shortened))
                if let updated = alert.updatedAt {
                    LabeledContent("Updated", value: updated.formatted(date: .abbreviated, time: .shortened))
                }
                if let reason = alert.clearedReason {
                    LabeledContent("Cleared Reason", value: reason)
                }
            }
            .listRowBackground(Color.cardBackground)

            Section("Status") {
                if alert.isCleared {
                    Label("Cleared", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(Color.healthGood)
                        .listRowBackground(Color.cardBackground)
                } else {
                    Button {
                        showingConfirm = true
                    } label: {
                        Text("Clear Alert")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .foregroundStyle(Color.onAccent)
                            .background(Color.brandAccent, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                    .listRowInsets(.init(top: 8, leading: 16, bottom: 8, trailing: 16))
                    if !alert.isDeferred { deferButton }
                }
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(Color.appBackground)
        .navigationTitle("Alert Detail")
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("Why are you clearing this alert?",
                            isPresented: $showingConfirm,
                            titleVisibility: .visible) {
            ForEach(AlertClearReason.allCases) { reason in
                Button(reason.rawValue) { onAcknowledge(reason) }
            }
        } message: {
            Text("It will also be cleared in Central.")
        }
    }

    private var deferButton: some View {
        Button { showingDefer = true } label: {
            Text("Defer Alert")
                .font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .foregroundStyle(Color.brandAccent)
                .background(Color.brandAccent.opacity(0.12), in: Capsule())
        }
        .buttonStyle(.plain)
        .listRowBackground(Color.clear)
        .listRowInsets(.init(top: 4, leading: 16, bottom: 8, trailing: 16))
        .confirmationDialog("Defer this alert?", isPresented: $showingDefer, titleVisibility: .visible) {
            ForEach(AlertDeferral.allCases) { deferral in
                Button(deferral.rawValue) { onDefer(deferral) }
            }
        } message: {
            Text("It stays open but is set aside in Central, for everyone, until then.")
        }
    }
}

#Preview {
    NavigationStack {
        AlertDetailView(
            alert: CentralAlert(
                id: "a1", name: "Insufficient PoE Received", severity: .critical,
                description: "AP LUHR000001 did not receive the requested PoE power which may limit its functions.",
                createdAt: Date(), isCleared: false,
                category: "System", deviceType: "Access Point",
                priority: "Very High", status: "Active"
            ),
            onAcknowledge: { _ in }
        )
    }
}
