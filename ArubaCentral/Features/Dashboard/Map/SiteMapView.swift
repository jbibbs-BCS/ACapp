import MapKit
import SwiftUI

/// The full-screen map. Selecting a site shows its numbers, directions and a way in.
struct SiteMapView: View {
    let sites: [LocatedSite]
    /// Sites Central has no usable address for.
    let missingCount: Int

    @State private var showsOnlyProblems = false
    @State private var selectedID: String?

    private var shown: [LocatedSite] {
        showsOnlyProblems ? sites.filter { $0.entry.site.healthLevel != .good } : sites
    }

    private var problemCount: Int { sites.filter { $0.entry.site.healthLevel != .good }.count }

    var body: some View {
        SiteMap(sites: shown, selectedID: selectedID) { selectedID = $0.id }
            .ignoresSafeArea(edges: .bottom)
            .safeAreaInset(edge: .bottom) {
                if let selected = shown.first(where: { $0.id == selectedID }) {
                    card(for: selected)
                } else if missingCount > 0 {
                    Text(missingCount == 1 ? "1 site has no usable address in Central."
                                           : "\(missingCount) sites have no usable address in Central.")
                        .font(.footnote)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                        .background(.regularMaterial, in: Capsule())
                        .padding(.bottom, 8)
                }
            }
            .navigationTitle("Sites")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if problemCount > 0 {
                    ToolbarItem(placement: .principal) {
                        Picker("Sites shown", selection: $showsOnlyProblems) {
                            Text("All \(sites.count)").tag(false)
                            Text("Attention \(problemCount)").tag(true)
                        }
                        .pickerStyle(.segmented)
                        .frame(maxWidth: 240)
                    }
                }
            }
            .onAppear {
                if selectedID == nil { selectedID = sites.min { $0.entry.site.healthPct < $1.entry.site.healthPct }?.id }
            }
    }

    private func card(for item: LocatedSite) -> some View {
        let site = item.entry.site
        return VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(site.name).font(.title2.bold())
                    if let street = site.address?.street {
                        Text(street).font(.subheadline).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Text("\(site.healthPct)%")
                    .font(.title2.bold())
                    .monospacedDigit()
                    .foregroundStyle(Color.healthColor(for: site.healthLevel))
                    .accessibilityLabel("Health \(site.healthPct) percent")
            }
            HStack {
                StatText(value: item.entry.down.map(String.init) ?? "\u{2013}", label: "Down",
                         isBad: (item.entry.down ?? 0) > 0)
                StatText(value: "\(site.alertCount)", label: "Alerts", isBad: site.criticalAlertCount > 0)
                StatText(value: site.clientCount.formatted(), label: "Clients")
            }
            HStack(spacing: 10) {
                Button { openDirections(to: item) } label: {
                    Label("Directions", systemImage: "location")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                NavigationLink(value: site) {
                    Label("Open Site", systemImage: "building.2")
                        .frame(maxWidth: .infinity)
                        .foregroundStyle(Color.onAccent)
                }
                .buttonStyle(.borderedProminent)
            }
            .controlSize(.large)
        }
        .padding(20)
        .cardStyle(cornerRadius: 30)
        .shadow(color: .black.opacity(0.18), radius: 20, y: 8)
        .padding(.horizontal, 12)
        .padding(.bottom, 8)
        .frame(maxWidth: 520)
    }

    private func openDirections(to item: LocatedSite) {
        let destination = MKMapItem(
            location: CLLocation(latitude: item.coordinate.latitude, longitude: item.coordinate.longitude),
            address: nil
        )
        destination.name = item.entry.site.name
        destination.openInMaps(launchOptions: [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeDriving])
    }
}
