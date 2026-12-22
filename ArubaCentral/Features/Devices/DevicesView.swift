import SwiftUI

struct DevicesView: View {
    private let apiClient: CentralAPIClientProtocol
    @StateObject private var viewModel: DevicesViewModel
    /// Set in split layouts, where a selection fills the detail column instead of pushing.
    private let onSelect: ((SearchResult) -> Void)?

    init(client: CentralAPIClientProtocol,
         onSelect: ((SearchResult) -> Void)? = nil) {
        self.apiClient = client
        _viewModel = StateObject(wrappedValue: DevicesViewModel(apiClient: client))
        self.onSelect = onSelect
    }

    var body: some View {
        LoadStateView(
            state: viewModel.devicesState,
            content: { items in deviceList(items) },
            retry: { Task { await viewModel.load() } }
        )
        .background(Color.appBackground)
        .navigationTitle("Devices")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Picker("Type", selection: $viewModel.filterType) {
                    ForEach(DeviceFilterType.allCases) { type in
                        Text(type.rawValue).tag(type)
                    }
                }
                .pickerStyle(.segmented)
                .frame(width: 200)
            }
        }
        .task { await viewModel.load() }
        .refreshable { await viewModel.refresh() }
    }

    @ViewBuilder
    private func deviceList(_ items: [DeviceItem]) -> some View {
        if items.isEmpty {
            ContentUnavailableView("No devices", systemImage: "wifi.slash",
                                   description: Text("Central has no devices of this type."))
        } else {
            List(items) { item in
                switch item {
                case .ap(let ap):
                    deviceLink(.ap(ap)) {
                        DeviceRowView(name: item.name, model: item.model,
                                     status: item.status, uptime: item.uptime)
                    }
                    .listRowBackground(Color.cardBackground)
                case .switch_(let sw):
                    deviceLink(.switch_(sw)) {
                        DeviceRowView(name: item.name, model: item.model,
                                     status: item.status, uptime: item.uptime)
                    }
                    .listRowBackground(Color.cardBackground)
                case .stack(let stack):
                    deviceLink(.switch_(stack.representative)) {
                        StackRowView(stack: stack)
                    }
                    .listRowBackground(Color.cardBackground)
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(Color.appBackground)
        }
    }

    @ViewBuilder
    private func deviceLink<Row: View>(
        _ target: SearchResult,
        @ViewBuilder row: () -> Row
    ) -> some View {
        if let onSelect {
            Button { onSelect(target) } label: {
                row().contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        } else {
            switch target {
            case .ap(let ap):         NavigationLink(value: ap) { row() }
            case .switch_(let sw):    NavigationLink(value: sw) { row() }
            case .client(let client): NavigationLink(value: client) { row() }
            case .site(let site):     NavigationLink(value: site) { row() }
            }
        }
    }
}

#Preview {
    NavigationStack {
        DevicesView(client: PreviewMockClient())
    }
}
