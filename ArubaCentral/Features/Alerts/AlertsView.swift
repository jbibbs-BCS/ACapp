import SwiftUI

struct AlertsView: View {
    @ObservedObject var viewModel: AlertsViewModel
    /// Sites where the Overview counts critical alerts, to notice when this list disagrees.
    var criticalSites: [Site] = []
    var apiClient: CentralAPIClientProtocol?

    var body: some View {
        NavigationStack {
            AlertList(viewModel: viewModel, expected: criticalSites.reduce(0) { $0 + $1.criticalAlertCount },
                      expectedSeverity: .critical, report: report)
        }
        .task { await viewModel.load() }
    }

    private var report: (() async -> String)? {
        guard let apiClient, let site = criticalSites.first else { return nil }
        return { await apiClient.alertReport(siteId: site.id) }
    }
}

/// Open alerts at one site, reached from its page.
struct SiteAlertsView: View {
    @StateObject private var viewModel: AlertsViewModel
    private let site: Site
    private let apiClient: CentralAPIClientProtocol

    init(site: Site, apiClient: CentralAPIClientProtocol) {
        self.site = site
        self.apiClient = apiClient
        _viewModel = StateObject(wrappedValue: AlertsViewModel(apiClient: apiClient, siteId: site.id))
    }

    var body: some View {
        AlertList(viewModel: viewModel, expected: site.alertCount, expectedSeverity: nil,
                  report: { await apiClient.alertReport(siteId: site.id) })
            .navigationBarTitleDisplayMode(.inline)
            .task { await viewModel.load() }
    }
}

private struct AlertList: View {
    @ObservedObject var viewModel: AlertsViewModel
    /// How many alerts Central's site summary counts, of one severity or of all.
    let expected: Int
    let expectedSeverity: AlertSeverity?
    let report: (() async -> String)?

    @State private var reportState = ReportState.idle
    private enum ReportState { case idle, working, copied }
    @State private var severityFilter: AlertSeverity?
    @State private var alertToClear: CentralAlert?

    var body: some View {
        LoadStateView(
            state: viewModel.alertsState,
            content: { alerts in alertList(alerts.filter { !$0.isCleared }) },
            retry: { Task { await viewModel.load() } }
        )
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.appBackground)
        .navigationTitle("Alerts")
        .navigationDestination(for: CentralAlert.self) { alert in
            LiveAlertDetailView(viewModel: viewModel, alert: alert)
        }
        .confirmationDialog("Why are you clearing this alert?",
                            isPresented: Binding(get: { alertToClear != nil }, set: { if !$0 { alertToClear = nil } }),
                            titleVisibility: .visible, presenting: alertToClear) { alert in
            ForEach(AlertClearReason.allCases) { reason in
                Button(reason.rawValue) {
                    Task { await viewModel.acknowledge(alertId: alert.id, reason: reason) }
                }
            }
        } message: { alert in
            Text("\(alert.name) will also be cleared in Central.")
        }
        .alert("Action Failed", isPresented: Binding(
            get: { viewModel.actionError != nil },
            set: { if !$0 { viewModel.actionError = nil } }
        )) {
            Button("OK") { viewModel.actionError = nil }
        } message: { Text(viewModel.actionError?.userMessage ?? "") }
    }

    private func alertList(_ openAlerts: [CentralAlert]) -> some View {
        let shown = severityFilter.map { severity in openAlerts.filter { $0.severity == severity } } ?? openAlerts
        let missing = severityFilter == nil ? viewModel.missingCount(expected: expected, severity: expectedSeverity) : 0
        return List {
            if missing > 0 { mismatchSection }
            ForEach(AlertSeverity.byImportance, id: \.self) { severity in
                let group = shown.filter { $0.severity == severity }
                if !group.isEmpty {
                    Section {
                        ForEach(group) { alert in row(alert) }
                    } header: {
                        HStack {
                            Text(severity.rawValue)
                            Spacer()
                            Text("\(group.count)").monospacedDigit()
                        }
                    }
                    .listRowBackground(Color.cardBackground)
                }
            }
            if viewModel.canLoadMore {
                HStack { Spacer(); ProgressView(); Spacer() }
                    .listRowBackground(Color.clear)
                    // Tied to the count so a page with nothing to show still leads to the next one.
                    .task(id: openAlerts.count) { await viewModel.loadNextPage() }
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .refreshable { await viewModel.refresh() }
        .safeAreaInset(edge: .top, spacing: 0) { filterBar(openAlerts) }
        .overlay {
            if shown.isEmpty, !viewModel.canLoadMore, missing == 0 {
                ContentUnavailableView(
                    severityFilter.map { "No \($0.rawValue.lowercased()) alerts" } ?? "No open alerts",
                    systemImage: "checkmark.circle",
                    description: Text(severityFilter == nil ? "Your network has nothing to report." : "Try another severity.")
                )
            }
        }
    }

    /// Never lets a short list pass for good news when Central's own numbers disagree.
    private var mismatchSection: some View {
        Section {
            VStack(alignment: .leading, spacing: 10) {
                Label("Central\u{2019}s numbers disagree", systemImage: "exclamationmark.triangle.fill")
                    .font(.headline)
                    .foregroundStyle(Color.healthWarning)
                Text(mismatchText)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                if let report {
                    Button {
                        reportState = .working
                        Task {
                            UIPasteboard.general.string = await report()
                            reportState = .copied
                        }
                    } label: {
                        switch reportState {
                        case .idle:    Text("Copy Details")
                        case .working: ProgressView()
                        case .copied:  Label("Copied", systemImage: "checkmark")
                        }
                    }
                    .buttonStyle(.bordered)
                    .disabled(reportState == .working)
                }
            }
            .padding(.vertical, 6)
        }
        .listRowBackground(Color.cardBackground)
    }

    private var mismatchText: String {
        let kind = expectedSeverity.map { "\($0.rawValue.lowercased()) " } ?? ""
        return "Its site summary counts \(expected) \(kind)alert\(expected == 1 ? "" : "s"), more than it lists as open. "
            + "Check Central before assuming all is well."
    }

    private func row(_ alert: CentralAlert) -> some View {
        NavigationLink(value: alert) { AlertRowView(alert: alert) }
            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                Button("Clear", systemImage: "checkmark") { alertToClear = alert }
                    .tint(Color.brandAccent)
            }
            .contextMenu {
                Button("Clear Alert", systemImage: "checkmark") { alertToClear = alert }
            }
    }

    private func filterBar(_ openAlerts: [CentralAlert]) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                FilterChip(label: "All", count: countText(openAlerts.count), isSelected: severityFilter == nil) {
                    severityFilter = nil
                }
                ForEach(AlertSeverity.byImportance, id: \.self) { severity in
                    let total = openAlerts.filter { $0.severity == severity }.count
                    if total > 0 || severityFilter == severity {
                        FilterChip(label: severity.rawValue, count: countText(total), isSelected: severityFilter == severity) {
                            severityFilter = severityFilter == severity ? nil : severity
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
        }
    }

    /// "100+" while more pages remain.
    private func countText(_ loaded: Int) -> String { viewModel.canLoadMore ? "\(loaded)+" : "\(loaded)" }
}

/// Observes the list, so the page shows "Cleared" as soon as Central confirms it.
private struct LiveAlertDetailView: View {
    @ObservedObject var viewModel: AlertsViewModel
    let alert: CentralAlert

    var body: some View {
        AlertDetailView(alert: viewModel.current(alert), onAcknowledge: { reason in
            Task { await viewModel.acknowledge(alertId: alert.id, reason: reason) }
        })
    }
}

struct AlertRowView: View {
    let alert: CentralAlert

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            IconTile(systemImage: alert.severity.rowImage, color: alert.severity.color)
            VStack(alignment: .leading, spacing: 3) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(alert.name).font(.body.weight(.semibold))
                    Spacer(minLength: 0)
                    Text(alert.createdAt, format: .relative(presentation: .numeric, unitsStyle: .narrow))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .layoutPriority(1)
                }
                // Central names the affected device here and nowhere else in the list.
                if let summary = alert.description, !summary.isEmpty {
                    Text(summary)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(3)
                }
                if alert.isDeferred {
                    Label("Deferred", systemImage: "clock")
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(.secondary)
                }
            }
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(alert.severity.rawValue) alert: \(alert.name). \(alert.description ?? "")\(alert.isDeferred ? ", deferred" : "")")
    }
}
