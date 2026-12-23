import SwiftUI
import Combine

@MainActor
final class PortBounceViewModel: ObservableObject {
    enum State: Equatable {
        case ready
        case running
        case finished(PortBounceOutcome)
        case failed(String)
    }

    @Published private(set) var state: State = .ready
    @Published var typedPort = ""

    let port: SwitchInterface
    let kind: PortBounceKind
    let target: PortBounceTarget
    private let apiClient: CentralAPIClientProtocol

    init(port: SwitchInterface, kind: PortBounceKind, target: PortBounceTarget,
         apiClient: CentralAPIClientProtocol) {
        self.port = port
        self.kind = kind
        self.target = target
        self.apiClient = apiClient
    }

    var warning: String? { target.warning(for: port) }

    /// Risky ports need their number typed first.
    var canBounce: Bool {
        guard state == .ready else { return false }
        return warning == nil
            || typedPort.trimmingCharacters(in: .whitespacesAndNewlines)
                .caseInsensitiveCompare(port.portId) == .orderedSame
    }

    func bounce() async {
        guard canBounce else { return }
        state = .running
        do {
            state = .finished(try await apiClient.bouncePort(port.portId, kind: kind, on: target))
        } catch let error as APIError {
            state = .failed(error.userMessage)
        } catch {
            state = .failed(APIError.networkError.userMessage)
        }
    }
}

/// Confirms, runs and reports one bounce.
struct PortBounceView: View {
    @StateObject private var viewModel: PortBounceViewModel
    @Environment(\.dismiss) private var dismiss

    init(port: SwitchInterface, kind: PortBounceKind, target: PortBounceTarget,
         apiClient: CentralAPIClientProtocol) {
        _viewModel = StateObject(wrappedValue: PortBounceViewModel(
            port: port, kind: kind, target: target, apiClient: apiClient))
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent("Switch", value: viewModel.target.switchName)
                    LabeledContent("Port", value: viewModel.port.portId)
                    if let description = viewModel.port.description {
                        LabeledContent("Description", value: description)
                    }
                    LabeledContent("Connected", value: viewModel.port.neighbour ?? "Unknown")
                } footer: {
                    Text(viewModel.kind.effect)
                }

                if let warning = viewModel.warning {
                    Section {
                        Label(warning, systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(Color.healthCritical)
                        if viewModel.state == .ready {
                            TextField("Type \(viewModel.port.portId) to continue", text: $viewModel.typedPort)
                                .autocorrectionDisabled()
                                .textInputAutocapitalization(.never)
                                .keyboardType(.numbersAndPunctuation)
                        }
                    }
                }

                actionSection
            }
            .navigationTitle(viewModel.kind.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(viewModel.state == .ready ? "Cancel" : "Close") { dismiss() }
                        .disabled(viewModel.state == .running)
                }
            }
        }
        .interactiveDismissDisabled(viewModel.state == .running)
    }

    private var actionSection: some View {
        Section {
            switch viewModel.state {
            case .ready:
                Button(viewModel.kind.title, role: .destructive) {
                    Task { await viewModel.bounce() }
                }
                .disabled(!viewModel.canBounce)
            case .running:
                HStack(spacing: 12) {
                    ProgressView()
                    Text("Waiting for Central…").foregroundStyle(.secondary)
                }
            case .finished(.bounced):
                Label("Central reports the port was bounced.", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(Color.healthGood)
            case .finished(.unconfirmed):
                Label("Central accepted the request but hasn't confirmed it. Check the port before trying again.",
                      systemImage: "clock")
                    .foregroundStyle(.secondary)
            case .failed(let message):
                Label(message, systemImage: "xmark.circle.fill")
                    .foregroundStyle(Color.healthCritical)
            }
        }
    }
}
