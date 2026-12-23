import Combine
import SwiftUI

@MainActor
final class DeviceTestViewModel: ObservableObject {
    enum State: Equatable {
        case ready, running
        case finished(DeviceTestResult)
        case unfinished
        case failed(String)
    }

    @Published private(set) var state = State.ready
    /// Where to ping, or the speed test's server. Remembered between tests.
    @Published var destination: String
    @Published var typedPort = ""

    let kind: DeviceTestKind
    let target: DeviceTestTarget
    let port: SwitchInterface?
    /// Why testing this port needs care.
    let warning: String?
    private let apiClient: CentralAPIClientProtocol
    private let defaults: UserDefaults

    init(kind: DeviceTestKind, target: DeviceTestTarget, port: SwitchInterface? = nil, warning: String? = nil,
         apiClient: CentralAPIClientProtocol, defaults: UserDefaults = .standard) {
        self.kind = kind
        self.target = target
        self.port = port
        self.warning = warning
        self.apiClient = apiClient
        self.defaults = defaults
        destination = defaults.string(forKey: Self.key(kind)) ?? ""
    }

    private static func key(_ kind: DeviceTestKind) -> String { "deviceTest.\(kind.rawValue)" }

    private var input: String? { kind == .cable ? port?.portId : TestDestination.clean(destination) }

    /// Risky ports need their number typed first, as for a bounce.
    var canRun: Bool {
        guard state != .running, input != nil else { return false }
        return warning == nil || typedPort.trimmingCharacters(in: .whitespacesAndNewlines)
            .caseInsensitiveCompare(port?.portId ?? "") == .orderedSame
    }

    func run() async {
        guard canRun, let input else { return }
        if kind != .cable { defaults.set(input, forKey: Self.key(kind)) }
        state = .running
        do {
            if let result = try await apiClient.runTest(kind, on: target, input: input) {
                state = .finished(result)
            } else {
                state = .unfinished
            }
        } catch let error as APIError {
            state = .failed(error.userMessage)
        } catch {
            state = .failed(APIError.networkError.userMessage)
        }
    }
}

/// Sets up, runs and reports one test.
struct DeviceTestView: View {
    @StateObject private var viewModel: DeviceTestViewModel
    @State private var runCount = 0
    @Environment(\.dismiss) private var dismiss

    init(kind: DeviceTestKind, target: DeviceTestTarget, port: SwitchInterface? = nil, warning: String? = nil,
         apiClient: CentralAPIClientProtocol) {
        _viewModel = StateObject(wrappedValue: DeviceTestViewModel(kind: kind, target: target, port: port,
                                                                   warning: warning, apiClient: apiClient))
    }

    var body: some View {
        NavigationStack {
            Form {
                setupSection
                if let warning = viewModel.warning { warningSection(warning) }
                Section {
                    Button(buttonTitle) { runCount += 1 }
                        .disabled(!viewModel.canRun)
                }
                resultSection
            }
            .navigationTitle(viewModel.kind.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } }
            }
            // Tied to the page, so closing it stops the checks.
            .task(id: runCount) { if runCount > 0 { await viewModel.run() } }
        }
    }

    private var buttonTitle: String {
        viewModel.state == .ready || viewModel.state == .running ? "Start \(viewModel.kind.title)" : "Run Again"
    }

    private var setupSection: some View {
        Section {
            LabeledContent("From", value: viewModel.target.name)
            if let port = viewModel.port {
                LabeledContent("Port", value: port.portId)
                LabeledContent("Connected", value: port.neighbour ?? "Unknown")
            } else {
                TextField(viewModel.kind == .speedTest ? "iperf server address" : "Name or address", text: $viewModel.destination)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .keyboardType(.URL)
                    .disabled(viewModel.state == .running)
            }
        } footer: {
            Text(footer)
        }
    }

    private var footer: String {
        switch viewModel.kind {
        case .ping:       return "The device sends the pings, not this phone."
        case .traceroute: return "The path is traced from the device. It can take over two minutes if some hops don\u{2019}t answer."
        case .speedTest:  return "Measures between the access point and an iperf server, which must already be running."
        case .cable:      return "The link can drop while the switch measures the cable, so whatever is connected may go offline briefly."
        }
    }

    private func warningSection(_ warning: String) -> some View {
        Section {
            Label(warning, systemImage: "exclamationmark.triangle.fill").foregroundStyle(Color.healthCritical)
            TextField("Type \(viewModel.port?.portId ?? "") to continue", text: $viewModel.typedPort)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .keyboardType(.numbersAndPunctuation)
        }
    }

    @ViewBuilder
    private var resultSection: some View {
        switch viewModel.state {
        case .ready:
            EmptyView()
        case .running:
            Section {
                HStack(spacing: 12) {
                    ProgressView()
                    Text("Waiting for the result\u{2026}").foregroundStyle(.secondary)
                }
            }
        case .finished(let result):
            Section {
                Label(result.headline, systemImage: image(result.verdict))
                    .font(.headline)
                    .foregroundStyle(color(result.verdict))
                ForEach(result.facts) { LabeledContent($0.label, value: $0.value).monospacedDigit() }
            } footer: {
                if let note = result.note { Text(note) }
            }
        case .unfinished:
            Section {
                Label("Central hadn\u{2019}t finished when the app stopped checking. The device may be offline or slow to answer.",
                      systemImage: "clock")
                    .foregroundStyle(.secondary)
            }
        case .failed(let message):
            Section {
                Label(message, systemImage: "xmark.circle.fill").foregroundStyle(Color.healthCritical)
            }
        }
    }

    private func image(_ verdict: DeviceTestResult.Verdict) -> String {
        switch verdict {
        case .good:    return "checkmark.circle.fill"
        case .bad:     return "exclamationmark.triangle.fill"
        case .neutral: return "info.circle.fill"
        }
    }

    private func color(_ verdict: DeviceTestResult.Verdict) -> Color {
        switch verdict {
        case .good:    return .healthGood
        case .bad:     return .healthCritical
        case .neutral: return .primary
        }
    }
}
