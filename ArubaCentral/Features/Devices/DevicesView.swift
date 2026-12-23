import SwiftUI

struct DevicesView: View {
    @StateObject private var viewModel: DevicesViewModel
    @Binding private var filter: DeviceFilter
    @State private var isChoosingSite = false
    /// Set in split layouts, where a selection fills the detail column instead of pushing.
    private let onSelect: ((SearchResult) -> Void)?
    private let selected: SearchResult?

    init(client: CentralAPIClientProtocol,
         filter: Binding<DeviceFilter> = .constant(DeviceFilter()),
         selected: SearchResult? = nil,
         onSelect: ((SearchResult) -> Void)? = nil) {
        _viewModel = StateObject(wrappedValue: DevicesViewModel(apiClient: client))
        _filter = filter
        self.onSelect = onSelect
        self.selected = selected
    }

    var body: some View {
        LoadStateView(
            state: viewModel.devicesState,
            content: { items in deviceList(items) },
            retry: { Task { await viewModel.load() } }
        )
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.appBackground)
        .navigationTitle("Devices")
        .sheet(isPresented: $isChoosingSite) {
            SitePicker(options: viewModel.siteOptions(type: filter.type), selected: filter.site) { filter.site = $0 }
        }
        .task { await viewModel.load() }
    }

    private func deviceList(_ items: [DeviceItem]) -> some View {
        let shown = items.filter(filter.includes)
        return List {
            ForEach(shown.groupedByStatus) { group in
                Section {
                    ForEach(group.items) { item in
                        DeviceLink(item: item, onSelect: onSelect) {
                            DeviceRow(item: item, showsSite: filter.site == nil)
                        }
                        .selectableRow(isSelected: item.target.id == selected?.id)
                    }
                } header: {
                    HStack {
                        Text(group.status.label)
                        Spacer()
                        Text(group.items.count.formatted()).monospacedDigit()
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .refreshable { await viewModel.refresh() }
        .safeAreaInset(edge: .top, spacing: 0) { filterBar(items) }
        .overlay { if shown.isEmpty { emptyMessage } }
        .animation(.default, value: filter)
    }

    private func filterBar(_ items: [DeviceItem]) -> some View {
        var scope = filter
        scope.onlyDown = false
        let down = items.filter(scope.includes).downCount
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                SiteChip(site: filter.site) { isChoosingSite = true }
                FilterChip(label: "Down", count: down.formatted(), isSelected: filter.onlyDown) {
                    filter.onlyDown.toggle()
                }
                FilterChip(label: "Access points", isSelected: filter.type == .ap) {
                    filter.type = filter.type == .ap ? .all : .ap
                }
                FilterChip(label: "Switches", isSelected: filter.type == .switch_) {
                    filter.type = filter.type == .switch_ ? .all : .switch_
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
        }
    }

    private var emptyMessage: some View {
        ContentUnavailableView {
            Label(filter.onlyDown ? "Nothing is down" : "No devices", systemImage: filter.onlyDown ? "checkmark.circle" : "wifi.slash")
        } description: {
            Text(filter.site.map { "At \($0), with these filters." } ?? "With these filters.")
        } actions: {
            if filter != DeviceFilter() {
                Button("Clear Filters") { filter = DeviceFilter() }
                    .buttonStyle(.bordered)
            }
        }
    }
}

#Preview {
    @Previewable @State var filter = DeviceFilter()
    NavigationStack {
        DevicesView(client: PreviewMockClient(), filter: $filter)
    }
}
