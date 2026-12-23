import MapKit
import SwiftUI

struct LocatedSite: Identifiable {
    let entry: NetworkSummary.Entry
    let coordinate: CLLocationCoordinate2D

    var id: String { entry.id }

    /// A region that holds every site with some room around them.
    static func region(for sites: [LocatedSite]) -> MKCoordinateRegion? {
        let latitudes = sites.map(\.coordinate.latitude)
        let longitudes = sites.map(\.coordinate.longitude)
        guard let south = latitudes.min(), let north = latitudes.max(),
              let west = longitudes.min(), let east = longitudes.max() else { return nil }
        return MKCoordinateRegion(
            center: .init(latitude: (south + north) / 2, longitude: (west + east) / 2),
            span: .init(latitudeDelta: min(170, max(0.02, (north - south) * 1.4)),
                        longitudeDelta: min(350, max(0.02, (east - west) * 1.4)))
        )
    }
}

/// Every located site on Apple Maps. Problem sites are larger, numbered and named.
struct SiteMap: View {
    let sites: [LocatedSite]
    var selectedID: String?
    var isInteractive = true
    var onSelect: (LocatedSite) -> Void = { _ in }

    @State private var position: MapCameraPosition = .automatic

    var body: some View {
        Map(position: $position, interactionModes: isInteractive ? .all : []) {
            // Later pins draw on top, so problems go last.
            ForEach(sites.sorted { $0.entry.site.healthPct > $1.entry.site.healthPct }) { item in
                Annotation(item.entry.site.name, coordinate: item.coordinate) {
                    Button { onSelect(item) } label: {
                        SitePin(entry: item.entry, isSelected: item.id == selectedID)
                    }
                    .buttonStyle(.plain)
                }
                .annotationTitles(item.entry.site.healthLevel == .good && item.id != selectedID ? .hidden : .automatic)
            }
        }
        .mapStyle(.standard(elevation: .flat, emphasis: .muted, pointsOfInterest: .excludingAll))
        .onAppear(perform: showAll)
        .onChange(of: sites.map(\.id)) { showAll() }
    }

    private func showAll() {
        if let region = LocatedSite.region(for: sites) { position = .region(region) }
    }
}

struct SitePin: View {
    let entry: NetworkSummary.Entry
    var isSelected = false

    private var level: HealthLevel { entry.site.healthLevel }
    private var color: Color { .healthColor(for: level) }

    private var size: CGFloat {
        let base: CGFloat = switch level {
        case .good:     17
        case .warning:  32
        case .critical: 42
        }
        return isSelected ? base + 12 : base
    }

    var body: some View {
        ZStack {
            Circle().fill(color)
            if level != .good {
                if let down = entry.down, down > 0 {
                    Text("\(down)")
                        .font(.system(size: size * 0.44, weight: .bold))
                        .foregroundStyle(Color.onAccent)
                } else {
                    Image(systemName: "exclamationmark")
                        .font(.system(size: size * 0.44, weight: .bold))
                        .foregroundStyle(Color.onAccent)
                }
            }
        }
        .frame(width: size, height: size)
        .overlay(Circle().strokeBorder(Color.cardBackground, lineWidth: 3))
        .shadow(color: .black.opacity(0.3), radius: 5, y: 2)
        .frame(minWidth: 44, minHeight: 44)     // comfortable to tap even when small
        .contentShape(Circle())
        .accessibilityElement()
        .accessibilityLabel("\(entry.site.name), \(level.accessibilityLabel), \(entry.detail)")
        .accessibilityAddTraits(.isButton)
    }
}
