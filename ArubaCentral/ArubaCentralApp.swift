import SwiftUI

@main
struct ArubaCentralApp: App {
    @StateObject private var networkMonitor  = NetworkMonitor()
    @StateObject private var authManager     = AuthTokenManager()
    @StateObject private var apiClient: CentralAPIClient
    @StateObject private var alertsViewModel: AlertsViewModel
    @StateObject private var searchViewModel: SearchViewModel
    @Environment(\.scenePhase) private var scenePhase

    init() {
        // Before anything reads the keychain, so the widget can too.
        KeychainManager.shared.shareExistingItems()
        let auth = AuthTokenManager()
        let regionId = UserDefaults.standard.string(forKey: "selectedRegionId") ?? "us1"
        let region   = CentralRegion.all.first { $0.id == regionId } ?? CentralRegion.defaultRegion
        StatusStore.setRegion(region)
        let client   = CentralAPIClient(authManager: auth, baseURL: region.baseURL, offline: .shared)
        _authManager     = StateObject(wrappedValue: auth)
        _apiClient       = StateObject(wrappedValue: client)
        _alertsViewModel = StateObject(wrappedValue: AlertsViewModel(apiClient: client))
        _searchViewModel = StateObject(wrappedValue: SearchViewModel(apiClient: client))
    }

    var body: some Scene {
        WindowGroup {
#if DEBUG
            let previewArgs = ["-PreviewMode", "-PreviewSiteDetail", "-PreviewAPDetail", "-PreviewSwitchDetail", "-PreviewAlerts"]
            if ProcessInfo.processInfo.arguments.contains(where: { previewArgs.contains($0) }) {
                PreviewRootView()
            } else {
                rootView
            }
#else
            rootView
#endif
        }
    }

    private var rootView: some View {
        SplashGate { RootView() }
            .environmentObject(networkMonitor)
            .environmentObject(authManager)
            .environmentObject(apiClient)
            .environmentObject(alertsViewModel)
            .environmentObject(searchViewModel)
            .onChange(of: scenePhase, initial: true) { AppLock.shared.phaseChanged(to: scenePhase) }
    }
}
