import SwiftUI

struct DashboardView: View {
    @StateObject private var viewModel: DashboardViewModel
    @ObservedObject private var locator = SiteLocator.shared
    @State private var showsHealthySites = false
    @State private var width: CGFloat = 0
    @Environment(\.horizontalSizeClass) private var sizeClass
    let onSelectTab: (AppTab) -> Void
    let onSettingsTapped: () -> Void
    /// Called with fresh numbers for the widget.
    let onSnapshot: (StatusSnapshot) -> Void
    /// Changes when settings close, so new credentials take effect right away.
    private let reloadToken: Int

    init(client: CentralAPIClientProtocol,
         reloadToken: Int = 0,
         onSelectTab: @escaping (AppTab) -> Void = { _ in },
         onSettingsTapped: @escaping () -> Void = {},
         onSnapshot: @escaping (StatusSnapshot) -> Void = { _ in }) {
        self.onSelectTab = onSelectTab
        self.onSettingsTapped = onSettingsTapped
        self.onSnapshot = onSnapshot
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
                    content: { sites in overview(of: sites) },
                    retry: { Task { await viewModel.load() } }
                )
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.appBackground)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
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
        .onChange(of: viewModel.snapshot) { _, snapshot in
            if let snapshot { onSnapshot(snapshot) }
        }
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
    private func overview(of sites: [Site]) -> some View {
        if sites.isEmpty {
            ContentUnavailableView("No sites", systemImage: "building.2",
                                   description: Text("No sites were found in your Central account."))
        } else {
            let summary = viewModel.summary
            let located = summary.located(by: locator)
            Group {
                if isWide, !located.isEmpty {
                    wideLayout(summary, located)
                } else {
                    tallLayout(summary, located)
                }
            }
            .animation(.easeInOut(duration: 0.35), value: located.isEmpty)
            .task(id: sites.map(\.address)) { await locator.locate(sites) }
        }
    }

    /// Room for the list and a map side by side: an iPad in landscape.
    private var isWide: Bool { sizeClass == .regular && width >= 1_000 }

    private func wideLayout(_ summary: NetworkSummary, _ located: [LocatedSite]) -> some View {
        HStack(spacing: 0) {
            ScrollView {
                VStack(spacing: 24) {
                    summaryCard(summary)
                    attentionSection(summary)
                    healthySection(summary)
                }
                .padding(16)
            }
            .refreshable { await viewModel.refresh() }
            .frame(width: 420)
            SiteMapPane(sites: located, missingCount: summary.entries.count - located.count)
        }
    }

    private func tallLayout(_ summary: NetworkSummary, _ located: [LocatedSite]) -> some View {
        ScrollView {
            VStack(spacing: 0) {
                if !located.isEmpty {
                    mapHeader(located)
                }
                VStack(spacing: 24) {
                    summaryCard(summary)
                    attentionSection(summary)
                    healthySection(summary)
                }
                .frame(maxWidth: 700)
                .padding(.horizontal, 16)
                .padding(.top, located.isEmpty ? 12 : -Self.mapOverlap)
                .padding(.bottom, 24)
            }
            .frame(maxWidth: .infinity)
        }
        .ignoresSafeArea(edges: located.isEmpty ? [] : .top)
        .refreshable { await viewModel.refresh() }
    }

    // MARK: - Map

    private static let mapOverlap: CGFloat = 76

    private func mapHeader(_ located: [LocatedSite]) -> some View {
        SiteMap(sites: located, isInteractive: false)
            .accessibilityHidden(true)      // the link over it describes the map
            .safeAreaPadding(.top, 90)
            .safeAreaPadding(.bottom, Self.mapOverlap)
            .frame(height: 390)
            .allowsHitTesting(false)
            .overlay(alignment: .top) {
                // Keeps the title readable over the map.
                LinearGradient(colors: [.appBackground, .appBackground.opacity(0)], startPoint: .top, endPoint: .bottom)
                    .frame(height: 130)
                    .allowsHitTesting(false)
            }
            .overlay {
                PageLink(id: "site-map") {
                    OverviewMapPage(viewModel: viewModel)
                } label: {
                    Color.clear.contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Map of \(located.count) sites")
                .accessibilityHint("Opens the full map")
            }
    }

    // MARK: - Summary

    private func summaryCard(_ summary: NetworkSummary) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 5) {
                Text(summary.headline)
                    .font(.title2.bold())
                    .fixedSize(horizontal: false, vertical: true)
                Text(summary.detail)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Divider()
            HStack(spacing: 12) {
                statButton(summary.criticalAlerts.map(String.init) ?? "\u{2013}", "Critical alerts",
                           isBad: (summary.criticalAlerts ?? 0) > 0, tab: .alerts)
                statButton(summary.down.map(String.init) ?? "\u{2013}", "Devices down",
                           isBad: (summary.down ?? 0) > 0, tab: .devices)
                statButton(summary.clients.formatted(), "Clients", isBad: false, tab: .clients)
            }
        }
        .padding(18)
        .cardStyle(cornerRadius: 26)
        .shadow(color: .black.opacity(0.12), radius: 16, y: 6)
    }

    private func statButton(_ value: String, _ label: String, isBad: Bool, tab: AppTab) -> some View {
        Button { onSelectTab(tab) } label: {
            StatText(value: value, label: label, isBad: isBad)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - Sites

    @ViewBuilder
    private func attentionSection(_ summary: NetworkSummary) -> some View {
        if !summary.needsAttention.isEmpty {
            VStack(alignment: .leading, spacing: 9) {
                HStack(alignment: .firstTextBaseline) {
                    Text("Needs attention").font(.headline)
                    Spacer()
                    updatedText
                }
                .padding(.horizontal, 6)
                SiteRows(entries: summary.needsAttention).cardStyle()
            }
        }
    }

    @ViewBuilder
    private func healthySection(_ summary: NetworkSummary) -> some View {
        if !summary.healthy.isEmpty {
            VStack(alignment: .leading, spacing: 9) {
                if summary.needsAttention.isEmpty { updatedText.padding(.horizontal, 6) }
                VStack(spacing: 0) {
                    Button { withAnimation(.snappy) { showsHealthySites.toggle() } } label: {
                        HStack(spacing: 12) {
                            IconTile(systemImage: "checkmark", color: .healthGood)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(summary.healthy.count == 1 ? "1 healthy site" : "\(summary.healthy.count) healthy sites")
                                    .font(.body.weight(.semibold))
                                Text(healthyDetail(summary)).font(.subheadline).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: "chevron.down")
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(.secondary)
                                .rotationEffect(.degrees(showsHealthySites ? 180 : 0))
                                .accessibilityHidden(true)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 12)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint(showsHealthySites ? "Hides the list" : "Shows the list")
                    if showsHealthySites {
                        Divider().padding(.leading, 60)
                        SiteRows(entries: summary.healthy)
                    }
                }
                .cardStyle()
            }
        }
    }

    private func healthyDetail(_ summary: NetworkSummary) -> String {
        let down = summary.healthy.compactMap(\.down).reduce(0, +)
        if summary.down == nil { return "Tap to see them" }
        return down == 0 ? "All devices up" : "\(down) device\(down == 1 ? "" : "s") down"
    }

    @ViewBuilder
    private var updatedText: some View {
        if let updatedAt = viewModel.updatedAt {
            Text("Updated \(updatedAt.formatted(date: .omitted, time: .shortened))")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }
}

/// The full map, reading the Overview's own model so its numbers stay current.
private struct OverviewMapPage: View {
    @ObservedObject var viewModel: DashboardViewModel
    @ObservedObject private var locator = SiteLocator.shared

    init(viewModel: DashboardViewModel) { self.viewModel = viewModel }

    var body: some View {
        let summary = viewModel.summary
        let located = summary.located(by: locator)
        SiteMapView(sites: located, missingCount: summary.entries.count - located.count)
    }
}

private extension NetworkSummary {
    func located(by locator: SiteLocator) -> [LocatedSite] {
        entries.compactMap { entry in
            locator.coordinate(for: entry.site).map { LocatedSite(entry: entry, coordinate: $0) }
        }
    }
}

/// Site rows divided by hairlines, for use inside a card.
private struct SiteRows: View {
    let entries: [NetworkSummary.Entry]

    var body: some View {
        VStack(spacing: 0) {
            ForEach(entries) { entry in
                if entry.id != entries.first?.id { Divider().padding(.leading, 60) }
                NavigationLink(value: entry.site) { row(entry) }
                    .buttonStyle(.plain)
            }
        }
    }

    private func row(_ entry: NetworkSummary.Entry) -> some View {
        let color = Color.healthColor(for: entry.site.healthLevel)
        return HStack(spacing: 12) {
            IconTile(systemImage: entry.site.healthLevel.rowImage, color: color)
            VStack(alignment: .leading, spacing: 1) {
                Text(entry.site.name).font(.body.weight(.semibold))
                Text(entry.detail).font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            Text("\(entry.site.healthPct)%")
                .font(.body.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(color)
            Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(entry.site.name), \(entry.site.healthLevel.accessibilityLabel), health \(entry.site.healthPct) percent, \(entry.detail)")
        .accessibilityAddTraits(.isButton)
    }
}

private extension HealthLevel {
    var rowImage: String {
        switch self {
        case .good:     return "checkmark"
        case .warning:  return "exclamationmark.triangle"
        case .critical: return "xmark"
        }
    }
}

#Preview {
    NavigationStack {
        DashboardView(client: PreviewMockClient())
            .networkDestinations(apiClient: PreviewMockClient())
    }
}
