import Combine
import SwiftUI

/// Whose history a page shows.
struct HistorySubject {
    let context: EventContext
    /// Serial number, or MAC address for a client.
    let id: String
    let name: String
    let siteName: String?
}

@MainActor
final class HistoryViewModel: ObservableObject {
    @Published private(set) var events: LoadState<[NetworkEvent]> = .idle
    @Published private(set) var roams: LoadState<[ClientRoam]> = .idle

    private let subject: HistorySubject
    private let apiClient: CentralAPIClientProtocol

    init(subject: HistorySubject, apiClient: CentralAPIClientProtocol) {
        self.subject = subject
        self.apiClient = apiClient
    }

    func loadEvents(days: Int) async {
        events = .loading
        do {
            // Central wants the site's ID along with the device.
            guard let site = try await apiClient.fetchSiteHealth().first(where: { $0.name == subject.siteName }) else {
                events = .error(.actionFailed("Central needs a site to look up history, and it doesn\u{2019}t list one for \(subject.name)."))
                return
            }
            events = .loaded(try await apiClient.fetchEvents(subject.context, id: subject.id, siteId: site.id, days: days))
        } catch {
            events = .error(error as? APIError ?? .networkError)
        }
    }

    func loadRoams(days: Int) async {
        roams = .loading
        do {
            roams = .loaded(try await apiClient.fetchRoams(macAddress: subject.id, days: days))
        } catch {
            roams = .error(error as? APIError ?? .networkError)
        }
    }
}

/// What Central recorded about one device or client. Loads only what is being looked at.
struct HistoryView: View {
    private enum Tab: String, CaseIterable, Identifiable {
        case events = "Events", roaming = "Roaming"
        var id: String { rawValue }
    }

    @StateObject private var viewModel: HistoryViewModel
    @State private var tab = Tab.events
    @State private var days = 1
    private let subject: HistorySubject

    init(subject: HistorySubject, apiClient: CentralAPIClientProtocol) {
        self.subject = subject
        _viewModel = StateObject(wrappedValue: HistoryViewModel(subject: subject, apiClient: apiClient))
    }

    var body: some View {
        Group {
            switch tab {
            case .events:
                LoadStateView(state: viewModel.events, content: { eventList($0) }, retry: { Task { await load() } })
            case .roaming:
                LoadStateView(state: viewModel.roams, content: { roamList($0) }, retry: { Task { await load() } })
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.appBackground)
        .safeAreaInset(edge: .top, spacing: 0) {
            if subject.context == .wirelessClient {
                Picker("Section", selection: $tab) {
                    ForEach(Tab.allCases) { Text($0.rawValue).tag($0) }
                }
                .sectionPickerStyle()
            }
        }
        .navigationTitle("History")
        .navigationSubtitle(subject.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Picker("Period", selection: $days) {
                    Text("24 hours").tag(1)
                    Text("7 days").tag(7)
                }
                .pickerStyle(.menu)
            }
        }
        .task(id: "\(tab.rawValue)-\(days)") { await load() }
    }

    private func load() async {
        switch tab {
        case .events:  await viewModel.loadEvents(days: days)
        case .roaming: await viewModel.loadRoams(days: days)
        }
    }

    private var period: String { days == 1 ? "the last 24 hours" : "the last \(days) days" }

    private func eventList(_ events: [NetworkEvent]) -> some View {
        List {
            Section {
                ForEach(events) { event in
                    row(event.name, event.detail, event.date, image(event.tone), color(event.tone))
                }
            } footer: {
                if events.count >= 100 { Text("Showing the newest 100.") }
            }
            .listRowBackground(Color.cardBackground)
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .overlay {
            if events.isEmpty {
                ContentUnavailableView("No events", systemImage: "clock",
                                       description: Text("Central lists none for \(period)."))
            }
        }
    }

    private func roamList(_ roams: [ClientRoam]) -> some View {
        List {
            Section {
                ForEach(roams) { roam in
                    row(roam.to ?? "Unknown access point", detail(of: roam), roam.date, "arrow.right", .brandAccent)
                }
            } footer: {
                if roams.count >= 100 { Text("Showing the newest 100.") }
            }
            .listRowBackground(Color.cardBackground)
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .overlay {
            if roams.isEmpty {
                ContentUnavailableView("No roaming", systemImage: "wifi",
                                       description: Text("Central lists no moves between access points for \(period)."))
            }
        }
    }

    private func detail(of roam: ClientRoam) -> String {
        let parts: [String?] = [
            roam.from.map { "From \($0)" },
            roam.band.map { ClientFacts.band($0) },
            roam.milliseconds.map { "took \($0) ms" },
        ]
        return parts.compactMap { $0 }.joined(separator: ", ")
    }

    private func row(_ title: String, _ detail: String?, _ date: Date, _ image: String, _ color: Color) -> some View {
        HStack(alignment: .top, spacing: 12) {
            IconTile(systemImage: image, color: color)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.body.weight(.semibold))
                if let detail, !detail.isEmpty { Text(detail).font(.subheadline).foregroundStyle(.secondary) }
                Text(date.formatted(date: .abbreviated, time: .standard))
                    .font(.footnote).monospacedDigit().foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }

    private func image(_ tone: NetworkEvent.Tone) -> String {
        switch tone {
        case .positive: return "checkmark"
        case .negative: return "exclamationmark.triangle"
        case .neutral:  return "info"
        }
    }

    private func color(_ tone: NetworkEvent.Tone) -> Color {
        switch tone {
        case .positive: return .healthGood
        case .negative: return .healthWarning
        case .neutral:  return .statusNeutral
        }
    }
}

/// The way from a device or client to its history.
struct HistoryLinkCard: View {
    let subject: HistorySubject
    let apiClient: CentralAPIClientProtocol

    var body: some View {
        PageLink(id: "history-\(subject.id)") {
            HistoryView(subject: subject, apiClient: apiClient)
        } label: {
            CardRow {
                HStack(spacing: 12) {
                    IconTile(systemImage: "clock.arrow.circlepath", color: .brandAccent)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("History").font(.body.weight(.semibold))
                        Text(subject.context == .wirelessClient ? "Events and roaming" : "Recent events")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                }
            }
            .cardStyle()
        }
        .buttonStyle(.plain)
    }
}
