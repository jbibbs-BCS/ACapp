import MapKit
import SwiftUI

struct SiteDetailView: View {
    @StateObject private var viewModel: SiteDetailViewModel
    @ObservedObject private var locator = SiteLocator.shared
    private let apiClient: CentralAPIClientProtocol

    init(site: Site, apiClient: CentralAPIClientProtocol) {
        _viewModel = StateObject(wrappedValue: SiteDetailViewModel(site: site, apiClient: apiClient))
        self.apiClient = apiClient
    }

    private var site: Site { viewModel.site }

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                hero
                VStack(spacing: 24) {
                    facts
                    reasonsSection
                    downSection
                    everythingSection
                    TrendsLinkCard(source: .site(id: site.id), name: site.name, apiClient: apiClient)
                }
                .frame(maxWidth: 700)
                .padding(.horizontal, 16)
                .padding(.top, -Self.overlap)
                .padding(.bottom, 24)
            }
            .frame(maxWidth: .infinity)
        }
        .ignoresSafeArea(edges: .top)
        .background(Color.appBackground)
        .navigationTitle(site.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            // The name is already large in the picture below.
            ToolbarItem(placement: .principal) { Color.clear.frame(width: 1, height: 1).accessibilityHidden(true) }
            if let coordinate = locator.coordinate(for: site) {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Directions", systemImage: "location") { Directions.open(to: coordinate, name: site.name) }
                }
            }
        }
        .refreshable { await viewModel.refresh() }
        .task { await viewModel.load() }
        .task { await locator.locate([site]) }
    }

    // MARK: - Hero

    private static let overlap: CGFloat = 40

    private var hero: some View {
        ZStack(alignment: .bottom) {
            if let coordinate = locator.coordinate(for: site) {
                Map(initialPosition: .camera(MapCamera(centerCoordinate: coordinate, distance: 750, heading: 0, pitch: 45)),
                    interactionModes: [])
                    .mapStyle(.imagery(elevation: .realistic))
                    .safeAreaPadding(.bottom, Self.overlap)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                    .transition(.opacity)
            } else {
                LinearGradient(colors: [Color(light: 0x0047B9, dark: 0x0A3A8C), Color(light: 0x03225F, dark: 0x03143A)],
                               startPoint: .top, endPoint: .bottom)
            }
            LinearGradient(stops: [
                .init(color: .black.opacity(0.35), location: 0), .init(color: .black.opacity(0.05), location: 0.3),
                .init(color: .black.opacity(0.55), location: 0.6), .init(color: .black.opacity(0.88), location: 0.85),
            ], startPoint: .top, endPoint: .bottom)
            HStack(alignment: .bottom, spacing: 14) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(site.name)
                        .font(.largeTitle.bold())
                        .fixedSize(horizontal: false, vertical: true)
                    Text([site.healthLevel.accessibilityLabel, site.address?.street].compactMap { $0 }.joined(separator: ", "))
                        .font(.subheadline)
                        .opacity(0.9)
                }
                Spacer(minLength: 0)
                // Always the dark-mode status color, because the picture behind is always dark.
                HealthRing(percent: site.healthPct, color: .healthColor(for: site.healthLevel),
                           track: .white.opacity(0.25), textColor: .white)
                    .environment(\.colorScheme, .dark)
            }
            .foregroundStyle(.white)
            .frame(maxWidth: 700)
            .padding(.horizontal, 20)
            .padding(.bottom, Self.overlap + 22)
        }
        .frame(height: 340)
        .clipped()
        .animation(.easeInOut(duration: 0.35), value: locator.coordinate(for: site) == nil)
    }

    // MARK: - Facts

    private var facts: some View {
        VStack(spacing: 14) {
            HStack(spacing: 12) {
                typeStat("Access points up", "wifi", viewModel.accessPoints)
                typeStat("Switches up", "xserve", viewModel.switches)
            }
            Divider()
            HStack(spacing: 12) {
                StatText(value: viewModel.downCount.map(String.init) ?? "\u{2013}", label: "Devices down",
                         isBad: (viewModel.downCount ?? 0) > 0)
                StatText(value: site.clientCount.formatted(), label: "Clients")
                StatText(value: "\(site.alertCount)", label: "Alerts")
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 15)
        .cardStyle(cornerRadius: 24)
        .shadow(color: .black.opacity(0.12), radius: 16, y: 6)
    }

    /// "23/24", in red with a filled icon when one of them is down.
    private func typeStat(_ label: String, _ image: String, _ items: [DeviceItem]) -> some View {
        let isLoaded = viewModel.devicesState.value != nil
        let isDown = items.downCount > 0
        return HStack(spacing: 10) {
            IconTile(systemImage: isDown ? "exclamationmark.triangle.fill" : image,
                     color: isDown ? .healthCritical : isLoaded && items.deviceCount > 0 ? .healthGood : .statusNeutral)
            StatText(value: isLoaded ? "\(items.upCount)/\(items.deviceCount)" : "\u{2013}", label: label, isBad: isDown)
        }
    }

    // MARK: - Why

    @ViewBuilder
    private var reasonsSection: some View {
        if !site.reasons.isEmpty {
            CardSection(title: reasonsTitle, items: site.reasons, id: \.self) { reason in
                HStack(spacing: 12) {
                    IconTile(systemImage: reason.systemImage, color: .healthColor(for: reason.level))
                    Text(reason.title).font(.body.weight(.semibold))
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .accessibilityElement(children: .combine)
            }
        }
    }

    private var reasonsTitle: String {
        switch site.healthLevel {
        case .critical: return "Why it\u{2019}s critical"
        case .warning:  return "Why it needs attention"
        case .good:     return "Worth watching"
        }
    }

    // MARK: - Devices

    private static let downLimit = 5

    @ViewBuilder
    private var downSection: some View {
        switch viewModel.devicesState {
        case .idle, .loading:
            ProgressView().padding(.vertical, 12)
        case .error(let error):
            VStack(spacing: 10) {
                Text(error.userMessage).font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
                Button("Try Again") { Task { await viewModel.load() } }.buttonStyle(.bordered)
            }
            .padding(18)
            .frame(maxWidth: .infinity)
            .cardStyle()
        case .loaded:
            let down = viewModel.down
            if !down.isEmpty {
                VStack(alignment: .leading, spacing: 9) {
                    CardSection(title: "Down now", items: Array(down.prefix(Self.downLimit)), id: \.id) { item in
                        DeviceLink(item: item, onSelect: nil) {
                            CardRow { DeviceRow(item: item, showsSite: false) }
                        }
                        .buttonStyle(.plain)
                    }
                    if down.count > Self.downLimit {
                        PageLink(id: "site-\(site.id)-down") {
                            SiteDevicesView(title: "Down now", viewModel: viewModel) { $0.down }
                        } label: { Text("Show all \(down.count)") }
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 6)
                        .frame(minHeight: 44)
                    }
                }
            }
        }
    }

    // MARK: - Everything

    private var everythingSection: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text("Everything here").font(.headline).padding(.horizontal, 6)
            VStack(spacing: 0) {
                PageLink(id: "site-\(site.id)-aps") { SiteDevicesView(title: "Access Points", viewModel: viewModel) { $0.accessPoints } } label: {
                    summaryRow("Access Points", "wifi", upText(viewModel.accessPoints), isBad: viewModel.accessPoints.downCount > 0)
                }
                Divider().padding(.leading, 60)
                PageLink(id: "site-\(site.id)-switches") { SiteDevicesView(title: "Switches", viewModel: viewModel) { $0.switches } } label: {
                    summaryRow("Switches", "xserve", upText(viewModel.switches), isBad: viewModel.switches.downCount > 0)
                }
                Divider().padding(.leading, 60)
                PageLink(id: "site-\(site.id)-clients") { ClientsView(apiClient: apiClient, fixedSite: site.name) } label: {
                    summaryRow("Clients", "person.2", "\(site.clientCount.formatted()) connected")
                }
                Divider().padding(.leading, 60)
                PageLink(id: "site-\(site.id)-alerts") { SiteAlertsView(site: site, apiClient: apiClient) } label: {
                    summaryRow("Alerts", "bell", site.alertCount == 0 ? "None open" : "\(site.alertCount) open")
                }
            }
            .buttonStyle(.plain)
            .cardStyle()
        }
    }

    private func upText(_ items: [DeviceItem]) -> String {
        guard viewModel.devicesState.value != nil else { return "\u{2013}" }
        let total = items.deviceCount
        if total == 0 { return "None" }
        let up = "\(items.upCount) of \(total) up"
        return items.downCount > 0 ? "\(items.downCount) down, \(up)" : up
    }

    private func summaryRow(_ title: String, _ image: String, _ detail: String, isBad: Bool = false) -> some View {
        CardRow {
            HStack(spacing: 12) {
                IconTile(systemImage: image, color: isBad ? .healthCritical : .brandAccent)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.body.weight(.semibold))
                    Text(detail).font(.subheadline).foregroundStyle(isBad ? Color.healthCritical : Color.secondary)
                }
                Spacer(minLength: 0)
            }
            .accessibilityElement(children: .combine)
        }
    }
}

private extension SiteHealthReason {
    var systemImage: String {
        switch subject {
        case .clients: return "person.2"
        case .devices: return "wifi.exclamationmark"
        case .alerts:  return "bell"
        case .other:   return "exclamationmark.triangle"
        }
    }
}

/// Some of a site's devices as a full list. It reads the page's own model, so it stays current.
struct SiteDevicesView: View {
    let title: String
    @ObservedObject var viewModel: SiteDetailViewModel
    let items: (SiteDetailViewModel) -> [DeviceItem]

    var body: some View {
        List {
            ForEach(items(viewModel).groupedByStatus) { group in
                Section("\(group.status.label) (\(group.items.count))") {
                    ForEach(group.items) { item in
                        DeviceLink(item: item, onSelect: nil) { DeviceRow(item: item, showsSite: false) }
                    }
                }
                .listRowBackground(Color.cardBackground)
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(Color.appBackground)
        .overlay {
            if items(viewModel).isEmpty { ContentUnavailableView("Nothing to show", systemImage: "wifi.slash") }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await viewModel.refresh() }
    }
}

#Preview {
    NavigationStack {
        SiteDetailView(
            site: Site(id: "s1", name: "HQ Campus", healthPct: 46, deviceCount: 28, clientCount: 310, alertCount: 3,
                       address: SiteAddress(address: "55 Music Concourse Dr", city: "San Francisco", state: "CA",
                                            zipCode: "94118", country: "US"),
                       reasons: [SiteHealthReason(level: .critical, code: "CLIENT_HEALTH_POOR", count: 62)]),
            apiClient: PreviewMockClient()
        )
        .networkDestinations(apiClient: PreviewMockClient())
    }
}
