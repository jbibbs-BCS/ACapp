import SwiftUI

/// A list beside the page it opens, for iPad. Both stay visible in portrait too.
struct SplitTabView<Sidebar: View, Content: View>: View {
    @ViewBuilder let sidebar: () -> Sidebar
    @ViewBuilder let content: () -> Content

    @State private var visibility = NavigationSplitViewVisibility.all

    var body: some View {
        NavigationSplitView(columnVisibility: $visibility) {
            sidebar()
                .navigationSplitViewColumnWidth(min: 300, ideal: 380, max: 440)
        } detail: {
            content()
        }
        .navigationSplitViewStyle(.balanced)
    }
}
