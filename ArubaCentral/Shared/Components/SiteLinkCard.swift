import SwiftUI

/// The way from a device to its site.
struct SiteLinkCard: View {
    let site: Site
    let apiClient: CentralAPIClientProtocol

    var body: some View {
        NavigationLink { SiteDetailView(site: site, apiClient: apiClient) } label: {
            CardRow {
                HStack(spacing: 12) {
                    IconTile(systemImage: "building.2", color: .healthColor(for: site.healthLevel))
                    VStack(alignment: .leading, spacing: 1) {
                        Text(site.name).font(.body.weight(.semibold))
                        Text("\(site.healthLevel.accessibilityLabel), \(site.healthPct)% health")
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
