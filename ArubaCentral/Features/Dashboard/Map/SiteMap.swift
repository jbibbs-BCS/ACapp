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
            ForEach(sites.sorted(by: isDrawnFirst)) { item in
                Annotation(item.entry.site.name, coordinate: item.coordinate) {
                    Button { onSelect(item) } label: {
                        SitePin(entry: item.entry, isSelected: item.id == selectedID)
                    }
                    .buttonStyle(.plain)
                }
                .annotationTitles(!item.entry.needsAttention && item.id != selectedID ? .hidden : .automatic)
            }
        }
        .mapStyle(.standard(elevation: .flat, emphasis: .muted, pointsOfInterest: .excludingAll))
        .onAppear(perform: showAll)
        .onChange(of: sites.map(\.id)) { showAll() }
    }

    private func isDrawnFirst(_ one: LocatedSite, _ other: LocatedSite) -> Bool {
        if one.entry.hasDown != other.entry.hasDown { return other.entry.hasDown }
        return one.entry.site.healthPct > other.entry.site.healthPct
    }

    private func showAll() {
        if let region = LocatedSite.region(for: sites) { position = .region(region) }
    }
}

struct SitePin: View {
    let entry: NetworkSummary.Entry
    var isSelected = false

    private var level: HealthLevel { entry.site.healthLevel }
    /// Red whenever a device is down, whatever the health score says.
    private var color: Color { entry.hasDown ? .healthCritical : .healthColor(for: level) }

    private var size: CGFloat {
        let base: CGFloat = switch level {
        case .good:     entry.hasDown ? 32 : 17
        case .warning:  entry.hasDown ? 36 : 32
        case .critical: 42
        }
        return isSelected ? base + 12 : base
    }

    var body: some View {
        ZStack {
            Circle().fill(color)
            if entry.needsAttention {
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
        .background { if entry.hasDown { PulseRing(color: color) } }
        .frame(minWidth: 44, minHeight: 44)     // comfortable to tap even when small
        .contentShape(Circle())
        .accessibilityElement()
        .accessibilityLabel("\(entry.site.name), \(level.accessibilityLabel), \(entry.detail)")
        .accessibilityAddTraits(.isButton)
    }
}

/// A soft ring that spreads and fades. It holds still when Reduce Motion is on.
private struct PulseRing: View {
    let color: Color
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isSpread = false

    var body: some View {
        Circle()
            .fill(color.opacity(0.4))
            .scaleEffect(reduceMotion ? 1.35 : isSpread ? 1.9 : 1)
            .opacity(reduceMotion ? 0.6 : isSpread ? 0 : 1)
            .allowsHitTesting(false)
            .onAppear {
                guard !reduceMotion else { return }
                withAnimation(.easeOut(duration: 2).repeatForever(autoreverses: false)) { isSpread = true }
            }
    }
}

extension NetworkSummary.Entry {
    var hasDown: Bool { (down ?? 0) > 0 }
    /// Worth a look on the map: poor health, or a device down.
    var needsAttention: Bool { hasDown || site.healthLevel != .good }
}
