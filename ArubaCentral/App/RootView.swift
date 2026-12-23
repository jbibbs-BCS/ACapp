import SwiftUI
import WidgetKit

enum AppTab: Hashable {
    case overview, alerts, devices, clients, search
}

struct RootView: View {
    @EnvironmentObject private var networkMonitor: NetworkMonitor
    @EnvironmentObject private var apiClient: CentralAPIClient
    @EnvironmentObject private var alertsViewModel: AlertsViewModel
    @EnvironmentObject private var searchViewModel: SearchViewModel
    @AppStorage("appearance") private var appearanceRaw: String = "system"
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.scenePhase) private var scenePhase
    @State private var selectedTab = AppTab.overview
    @State private var isShowingSettings = false
    @State private var settingsClosedCount = 0
    @State private var selectedClient: CentralClient?
    @State private var selectedDevice: SearchResult?
    @State private var deviceFilter = DeviceFilter()

    var body: some View {
        ZStack(alignment: .top) {
            TabView(selection: $selectedTab) {
                Tab("Overview", systemImage: "square.grid.2x2", value: AppTab.overview) { overviewTab }
                Tab("Alerts", systemImage: "bell", value: AppTab.alerts) {
                    AlertsView(viewModel: alertsViewModel, apiClient: apiClient)
                }
                .badge(alertsViewModel.unacknowledgedCount)
                Tab("Devices", systemImage: "wifi", value: AppTab.devices) { devicesTab }
                Tab("Clients", systemImage: "person.2", value: AppTab.clients) { clientsTab }
                Tab(value: AppTab.search, role: .search) {
                    NavigationStack {
                        SearchView(viewModel: searchViewModel)
                            .networkDestinations(apiClient: apiClient)
                    }
                }
            }
            .tabViewStyle(.tabBarOnly)
            .tabBarMinimizeBehavior(.onScrollDown)
            .tint(Color.brandAccent)

            if !networkMonitor.isConnected || apiClient.savedCopyDate != nil {
                OfflineBannerView(savedCopyDate: apiClient.savedCopyDate)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .zIndex(1)
            }
        }
        .animation(.easeInOut(duration: 0.3), value: networkMonitor.isConnected)
        .sheet(isPresented: $isShowingSettings, onDismiss: { settingsClosedCount += 1 }) { settingsSheet }
        .preferredColorScheme(colorScheme(for: appearanceRaw))
        // Back in touch: replace the saved copies on screen.
        .onChange(of: apiClient.savedCopyDate == nil) { _, isLive in
            guard isLive else { return }
            settingsClosedCount += 1
            Task { await alertsViewModel.load() }
        }
        // Keeps the Alerts badge current without opening that tab: at launch and on each return.
        .task(id: scenePhase) {
            if scenePhase == .active { await alertsViewModel.load() }
        }
    }

    private var overviewTab: some View {
        NavigationStack {
            DashboardView(client: apiClient,
                          reloadToken: settingsClosedCount,
                          onSelectTab: { tab in
                              // "Devices down" should lead to those devices.
                              if tab == .devices { deviceFilter = DeviceFilter(onlyDown: true) }
                              selectedTab = tab
                          },
                          onSettingsTapped: { isShowingSettings = true },
                          onSnapshot: { snapshot in
                              StatusStore.save(snapshot)
                              WidgetCenter.shared.reloadAllTimelines()
                          })
                .networkDestinations(apiClient: apiClient)
        }
    }

    private var settingsSheet: some View {
        NavigationStack {
            SettingsView(apiClient: apiClient)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { isShowingSettings = false }
                    }
                }
        }
        .tint(Color.brandAccent)
        .preferredColorScheme(colorScheme(for: appearanceRaw))
    }

    @ViewBuilder
    private var devicesTab: some View {
        if sizeClass == .regular {
            SplitTabView {
                DevicesView(client: apiClient, filter: $deviceFilter, selected: selectedDevice,
                            onSelect: { selectedDevice = $0 })
            } content: {
                if let selectedDevice {
                    // The id gives each selection its own view model.
                    NavigationStack {
                        deviceDetail(selectedDevice)
                            .networkDestinations(apiClient: apiClient)
                    }
                    .id(selectedDevice.id)
                } else {
                    placeholder("Choose a device", "wifi", "Its details will show here.")
                }
            }
        } else {
            NavigationStack {
                DevicesView(client: apiClient, filter: $deviceFilter)
                    .networkDestinations(apiClient: apiClient)
            }
        }
    }

    @ViewBuilder
    private func deviceDetail(_ device: SearchResult) -> some View {
        switch device {
        case .ap(let ap):         APDetailView(ap: ap, apiClient: apiClient)
        case .switch_(let sw):    SwitchDetailView(sw: sw, apiClient: apiClient)
        case .client(let client): ClientDetailView(client: client, apiClient: apiClient)
        case .site(let site):     SiteDetailView(site: site, apiClient: apiClient)
        }
    }

    @ViewBuilder
    private var clientsTab: some View {
        if sizeClass == .regular {
            SplitTabView {
                ClientsView(apiClient: apiClient, selected: selectedClient, onClientSelected: { selectedClient = $0 })
            } content: {
                if let selectedClient {
                    NavigationStack {
                        ClientDetailView(client: selectedClient, apiClient: apiClient)
                            .networkDestinations(apiClient: apiClient)
                    }
                    .id(selectedClient.id)
                } else {
                    placeholder("Choose a client", "person.2", "Pick a site first, then a client.")
                }
            }
        } else {
            NavigationStack {
                ClientsView(apiClient: apiClient)
                    .networkDestinations(apiClient: apiClient)
            }
        }
    }

    private func placeholder(_ title: String, _ image: String, _ hint: String) -> some View {
        ContentUnavailableView(title, systemImage: image, description: Text(hint))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.appBackground)
    }

    private func colorScheme(for raw: String) -> ColorScheme? {
        switch raw {
        case "light": return .light
        case "dark":  return .dark
        default:      return nil
        }
    }
}

#Preview {
    let client = CentralAPIClient(authManager: AuthTokenManager())
    RootView()
        .environmentObject(NetworkMonitor())
        .environmentObject(client)
        .environmentObject(AlertsViewModel(apiClient: client))
        .environmentObject(SearchViewModel(apiClient: client))
}

// MARK: - Preview Mode (launched with -PreviewMode / -PreviewSiteDetail / -PreviewAPDetail / -PreviewSwitchDetail)

#if DEBUG
struct PreviewRootView: View {
    private let mock = PreviewMockClient()
    @StateObject private var alertsVM: AlertsViewModel

    private static let args = ProcessInfo.processInfo.arguments

    init() {
        let m = PreviewMockClient()
        _alertsVM = StateObject(wrappedValue: AlertsViewModel(apiClient: m))
    }

    var body: some View {
        if Self.args.contains("-PreviewSiteDetail") {
            NavigationStack {
                SiteDetailView(
                    site: Site(id: "s1", name: "HQ Campus", healthPct: 95,
                               deviceCount: 28, clientCount: 310, alertCount: 0),
                    apiClient: mock
                )
                .networkDestinations(apiClient: mock)
            }
        } else if Self.args.contains("-PreviewAPDetail") {
            NavigationStack {
                APDetailView(
                    ap: AccessPoint(serial: "AP001", name: "AP-Lobby", model: "AP-515",
                                    status: .up, ipAddress: "10.0.1.10",
                                    macAddress: "AA:BB:CC:DD:EE:01", firmware: "10.4.1.0-dev",
                                    uptime: 864000, site: "HQ Campus", clientCount: 24),
                    apiClient: mock
                )
                .networkDestinations(apiClient: mock)
            }
        } else if Self.args.contains("-PreviewSwitchDetail") {
            NavigationStack {
                SwitchDetailView(
                    sw: CentralSwitch(serial: "SW001", name: "SW-Core-1",
                                      model: "CX 6300M 24-port", status: .up,
                                      ipAddress: "10.0.0.1", macAddress: "BB:CC:DD:EE:FF:01",
                                      firmware: "10.10.1040", uptime: 2592000,
                                      site: "HQ Campus", stackId: nil),
                    apiClient: mock
                )
                .networkDestinations(apiClient: mock)
            }
        } else if Self.args.contains("-PreviewAlerts") {
            AlertsView(viewModel: alertsVM, apiClient: mock)
        } else {
            // Default: -PreviewMode shows the Overview inside a TabView so the tab bar is visible
            TabView {
                NavigationStack {
                    DashboardView(client: mock)
                        .networkDestinations(apiClient: mock)
                }
                .tabItem { Label("Overview", systemImage: "square.grid.2x2") }

                NavigationStack { DevicesView(client: mock).networkDestinations(apiClient: mock) }
                    .tabItem { Label("Devices", systemImage: "wifi") }

                AlertsView(viewModel: alertsVM, apiClient: mock)
                    .tabItem { Label("Alerts", systemImage: "bell") }

                NavigationStack { SettingsView(apiClient: mock) }
                    .tabItem { Label("Settings", systemImage: "gear") }
            }
            .tabViewStyle(.tabBarOnly)
            .tint(Color.brandAccent)
        }
    }
}
#endif
