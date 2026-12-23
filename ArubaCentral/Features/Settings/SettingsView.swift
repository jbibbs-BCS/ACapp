import SwiftUI

enum SettingsCredentialField: Hashable {
    case clientID
    case clientSecret

    static func next(after field: SettingsCredentialField) -> SettingsCredentialField? {
        switch field {
        case .clientID: .clientSecret
        case .clientSecret: nil
        }
    }
}

struct SettingsView: View {
    @StateObject private var viewModel: SettingsViewModel
    @AppStorage("appearance") private var appearanceRaw = "system"
    @ObservedObject private var usage = APIUsage.shared
    @ObservedObject private var lock = AppLock.shared
    @State private var lockMessage: String?
    @State private var showingClientSecret = false
    @State private var credentialsError: String? = nil
    @FocusState private var focusedCredentialField: SettingsCredentialField?
    @Environment(\.scenePhase) private var scenePhase

    init(apiClient: CentralAPIClientProtocol) {
        _viewModel = StateObject(wrappedValue: SettingsViewModel(apiClient: apiClient))
    }

    var body: some View {
        Form {
            accountSection
            // notificationsSection stays out until push registration exists; its switches do nothing yet.
            appearanceSection
            lockSection
#if DEBUG
            usageSection        // for whoever maintains the app; released copies leave it out
#endif
            aboutSection
        }
        .scrollContentBackground(.hidden)
        .background(Color.appBackground)
        .navigationTitle("Settings")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { keyboardToolbar }
        .scrollDismissesKeyboard(.interactively)
        // A-11: collapse a revealed secret when leaving the foreground so the
        // app-switcher snapshot never captures the plaintext client secret.
        .onChangeCompat(of: scenePhase) { phase in
            if phase != .active { showingClientSecret = false }
        }
        .alert("Error", isPresented: Binding(
            get: { credentialsError != nil },
            set: { if !$0 { credentialsError = nil } }
        )) {
            Button("OK") { credentialsError = nil }
        } message: { Text(credentialsError ?? "") }
    }

    // MARK: - Account Section

    private var accountSection: some View {
        Section {
            TextField("Client ID", text: $viewModel.clientId)
                .textContentType(.username)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .focused($focusedCredentialField, equals: .clientID)
                .submitLabel(.next)
                .onSubmit { advanceCredentialFocus() }

            HStack {
                Group {
                    if showingClientSecret {
                        TextField("Client Secret", text: $viewModel.clientSecret)
                    } else {
                        SecureField("Client Secret", text: $viewModel.clientSecret)
                    }
                }
                .textContentType(.password)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .focused($focusedCredentialField, equals: .clientSecret)
                .submitLabel(.done)
                .onSubmit { advanceCredentialFocus() }

                Button {
                    showingClientSecret.toggle()
                } label: {
                    Image(systemName: showingClientSecret ? "eye.slash" : "eye")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(showingClientSecret ? "Hide secret" : "Show secret")
            }

            Picker("Region", selection: $viewModel.selectedRegion) {
                ForEach(CentralRegion.all) { region in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(region.label)
                        Text(region.baseURL.host ?? "")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .tag(region)
                }
            }

            Button("Save Credentials") {
                dismissKeyboard()
                do {
                    try viewModel.saveCredentials()
                    viewModel.saveRegion()
                } catch let error as SettingsError {
                    credentialsError = error.userMessage
                } catch {
                    credentialsError = "Failed to save credentials."
                }
            }
            .disabled(viewModel.clientId.isEmpty || viewModel.clientSecret.isEmpty)

            testConnectionRow

        } header: {
            Text("Account")
        } footer: {
            Text("Credentials are stored securely in the iOS Keychain.")
        }
        .listRowBackground(Color.cardBackground)
    }

    @ViewBuilder
    private var testConnectionRow: some View {
        HStack {
            Button("Test Connection") {
                dismissKeyboard()
                Task { await viewModel.testConnection() }
            }
            .disabled({
                if case .testing = viewModel.connectionTestResult { return true }
                return false
            }())

            Spacer()

            switch viewModel.connectionTestResult {
            case .idle:
                EmptyView()
            case .testing:
                ProgressView().controlSize(.small)
            case .success(let expiry):
                VStack(alignment: .trailing, spacing: 2) {
                    Label("Connected", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(Color.healthGood)
                        .font(.caption.bold())
                    Text("Token valid until \(expiry.formatted(date: .omitted, time: .shortened))")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            case .failure(let error):
                Label(error.userMessage, systemImage: "xmark.circle.fill")
                    .foregroundStyle(Color.healthCritical)
                    .font(.caption)
                    .multilineTextAlignment(.trailing)
            }
        }
    }

    // MARK: - Notifications Section

    private var notificationsSection: some View {
        Section {
            Toggle("Critical", isOn: $viewModel.notificationPrefs.critical)
                .onChangeCompat(of: viewModel.notificationPrefs.critical) { _ in viewModel.saveNotificationPrefs() }
            Toggle("Major", isOn: $viewModel.notificationPrefs.major)
                .onChangeCompat(of: viewModel.notificationPrefs.major) { _ in viewModel.saveNotificationPrefs() }
            Toggle("Minor", isOn: $viewModel.notificationPrefs.minor)
                .onChangeCompat(of: viewModel.notificationPrefs.minor) { _ in viewModel.saveNotificationPrefs() }
            Toggle("Info", isOn: $viewModel.notificationPrefs.info)
                .onChangeCompat(of: viewModel.notificationPrefs.info) { _ in viewModel.saveNotificationPrefs() }
        } header: {
            Text("Notifications")
        } footer: {
            Text("Choose which alert severities trigger push notifications.")
        }
        .listRowBackground(Color.cardBackground)
    }

    // MARK: - Appearance Section

    private var appearanceSection: some View {
        Section("Appearance") {
            Picker("Theme", selection: $appearanceRaw) {
                Text("System").tag("system")
                Text("Light").tag("light")
                Text("Dark").tag("dark")
            }
            .pickerStyle(.segmented)
        }
        .listRowBackground(Color.cardBackground)
    }

    // MARK: - Lock Section

    private var lockSection: some View {
        Section {
            Toggle("Lock with Face ID or passcode", isOn: Binding(get: { lock.isEnabled }, set: { enabled in
                Task { lockMessage = await lock.setEnabled(enabled) }
            }))
        } header: {
            Text("Security")
        } footer: {
            Text(lockMessage ?? "Asks when the app opens and after a minute away.")
        }
        .listRowBackground(Color.cardBackground)
    }

    // MARK: - Usage Section

    private var usageSection: some View {
        Section {
            DisclosureGroup {
                ForEach(usage.callsByKind.keys.sorted { usage.callsByKind[$0, default: 0] > usage.callsByKind[$1, default: 0] },
                        id: \.self) { kind in
                    LabeledContent(kind, value: usage.callsByKind[kind, default: 0].formatted())
                }
            } label: {
                LabeledContent("Calls today", value: usage.calls.formatted())
            }
            LabeledContent("Calls saved", value: usage.saved.formatted())
            if let left = usage.remaining {
                LabeledContent("Left, says Central", value: usage.limit.map { "\(left.formatted()) of \($0.formatted())" }
                    ?? left.formatted())
            }
            Button("Start Count Over") { usage.reset() }
        } header: {
            Text("API usage")
        } footer: {
            Text("From this device. A call is saved when the app reuses an answer that is a minute or two old. Pull down on a page to ask Central again.")
        }
        .listRowBackground(Color.cardBackground)
        .onAppear { usage.startNewDayIfNeeded() }
    }

    // MARK: - About Section

    private var aboutSection: some View {
        Section("About") {
            BrandLogoView(height: 96)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
            LabeledContent("Version", value: appVersion)
            LabeledContent("Build",   value: buildNumber)
        }
        .listRowBackground(Color.cardBackground)
    }

    private var appVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "—"
    }

    private var buildNumber: String {
        Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "—"
    }

    @ToolbarContentBuilder
    private var keyboardToolbar: some ToolbarContent {
        ToolbarItemGroup(placement: .keyboard) {
            Spacer()
            Button("Done") { dismissKeyboard() }
        }
    }

    private func advanceCredentialFocus() {
        guard let focusedCredentialField else { return }
        self.focusedCredentialField = SettingsCredentialField.next(after: focusedCredentialField)
    }

    private func dismissKeyboard() {
        focusedCredentialField = nil
    }
}

private extension SettingsError {
    var userMessage: String {
        switch self {
        case .emptyClientId:     return "Client ID cannot be empty."
        case .emptyClientSecret: return "Client Secret cannot be empty."
        }
    }
}
