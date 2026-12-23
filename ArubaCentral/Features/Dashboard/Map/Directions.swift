import CoreLocation
import MapKit

enum Directions {
    /// Opens driving directions in Apple Maps.
    static func open(to coordinate: CLLocationCoordinate2D, name: String) {
        let destination = MKMapItem(
            location: CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude),
            address: nil
        )
        destination.name = name
        destination.openInMaps(launchOptions: [MKLaunchOptionsDirectionsModeKey: MKLaunchOptionsDirectionsModeDriving])
    }
}
