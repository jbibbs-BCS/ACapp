import SwiftUI

struct DashboardView: View {
    @StateObject private var viewModel: DashboardViewModel
    let onAlertsTapped: () -> Void
    let onSettingsTapped: () -> Void
    /// Changes when settings close, so new credentials take effect right away.
    private let reloadToken: Int

    init(client: CentralAPIClientProtocol,
         reloadToken: Int = 0,
         onAlertsTapped: @escaping () -> Void = {},
         onSettingsTapped: @escaping () -> Void = {}) {
        self.onAlertsTapped = onAlertsTapped
        self.onSettingsTapped = onSettingsTapped
        self.reloadToken = reloadToken
        _viewModel = StateObject(wrappedValue: DashboardViewModel(apiClient: client))
    }

    var body: some View {
        Group {
            if viewModel.needsCredentials {
                credentialsPrompt
            } else {
                LoadStateView(
                    state: viewModel.sitesState,
                    content: { sites in siteScrollView(sites) },
                    retry: { Task { await viewModel.load() } }
                )
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.appBackground)
        .navigationTitle("Overview")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                BrandMarkView(size: 34)
            }
            .sharedBackgroundVisibility(.hidden)
            ToolbarItem(placement: .topBarTrailing) {
                Button("Settings", systemImage: "gearshape", action: onSettingsTapped)
            }
        }
        .task(id: reloadToken) { await viewModel.load() }
    }

    private var credentialsPrompt: some View {
        ContentUnavailableView {
            Label("Connect to Central", systemImage: "key")
        } description: {
            Text("Add a working Client ID and Secret to see your network.")
        } actions: {
            Button("Open Settings", action: onSettingsTapped)
                .buttonStyle(.borderedProminent)
                .foregroundStyle(Color.onAccent)
        }
    }

    @ViewBuilder
    private func siteScrollView(_ sites: [Site]) -> some View {
        if sites.isEmpty {
            VStack(spacing: 16) {
                Image(systemName: "building.2")
                    .font(.system(size: 48))
                    .foregroundStyle(Color.brandAccent.opacity(0.6))
                Text("No Sites")
                    .font(.headline)
                Text("No sites found in your Central account.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .padding()
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                LazyVStack(spacing: 12) {
                    if viewModel.alertCounts.hasAny {
                        AlertSummaryCardView(counts: viewModel.alertCounts, onTap: onAlertsTapped)
                    }
                    ForEach(sites) { site in
                        NavigationLink(value: site) {
                            SiteCardView(site: site)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
            }
            .background(Color.appBackground)
            .refreshable { await viewModel.refresh() }
        }
    }
}

// MARK: - Alert Summary Card

struct AlertSummaryCardView: View {
    let counts: AlertSummaryCounts
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 0) {
                HStack {
                    Image(systemName: "bell.fill")
                        .foregroundStyle(Color.brandAccent)
                        .font(.title3)
                        .padding(.leading, 10)
                    Text("Active Alerts")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                    Spacer()
                    Text("\(counts.total)")
                        .font(.title2.bold())
                        .monospacedDigit()
                        .foregroundStyle(Color.brandAccent)
                    Image(systemName: "chevron.right")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                        .padding(.trailing, 14)
                }
                .padding(.vertical, 14)
            }
            .frame(maxWidth: .infinity, minHeight: 52)
            .cardStyle()
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Site Card

struct SiteCardView: View {
    let site: Site

    private var statusColor: Color { Color.healthColor(for: site.healthLevel) }

    var body: some View {
        ZStack(alignment: .leading) {
            // Card body
            VStack(alignment: .leading, spacing: 0) {
                // Header row
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(site.name)
                            .font(.headline)
                            .foregroundStyle(.primary)
                        HealthBadgePillView(size: .standard, level: site.healthLevel)
                    }
                    Spacer()
                    Text("\(site.healthPct)%")
                        .font(.title2.bold())
                        .monospacedDigit()
                        .foregroundStyle(statusColor)
                }
                .padding(.leading, 16)
                .padding(.trailing, 16)
                .padding(.top, 14)
                .padding(.bottom, 12)

                // Divider
                Rectangle()
                    .fill(Color.cardBorder)
                    .frame(height: 0.5)

                // Stat row
                HStack(spacing: 0) {
                    statCell(
                        value: devicesValue,
                        label: "DEVICES",
                        icon: "network"
                    )
                    Rectangle().fill(Color.cardBorder).frame(width: 0.5, height: 40)
                    statCell(
                        value: Text("\(site.clientCount)").foregroundStyle(Color.primary),
                        label: "CLIENTS",
                        icon: "person.2.fill"
                    )
                    Rectangle().fill(Color.cardBorder).frame(width: 0.5, height: 40)
                    statCell(
                        value: Text("\(site.alertCount)")
                            .foregroundStyle(site.alertCount == 0 ? Color.healthGood : Color.healthCritical),
                        label: "ALERTS",
                        icon: "bell.fill"
                    )
                }
                .padding(.vertical, 10)
            }
            .cardStyle()

        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(site.name), health \(site.healthPct) percent, \(site.upDeviceCount) of \(site.deviceCount) devices up, \(site.clientCount) clients, \(site.alertCount) alerts")
    }

    private var devicesValue: Text {
        let up = Text("\(site.upDeviceCount)").foregroundStyle(Color.healthGood)
        let total = Text("/\(site.deviceCount)").foregroundStyle(Color.primary)
        return Text("\(up)\(total)")
    }

    private func statCell(value: Text, label: String, icon: String) -> some View {
        VStack(spacing: 3) {
            Image(systemName: icon)
                .font(.caption)
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            value
                .font(.title3.bold())
                .monospacedDigit()
            Text(label)
                .font(.caption2.weight(.medium))
                .tracking(0.5)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }
}

#Preview {
    NavigationStack {
        DashboardView(client: PreviewMockClient())
    }
}
