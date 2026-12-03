import CoreLocation
import Observation

/// When-in-use location for "where am I" and the nearby list.
@Observable @MainActor
final class LocationController: NSObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    var location: CLLocationCoordinate2D?
    var authorization: CLAuthorizationStatus = .notDetermined
    /// Set when the user asked to be located, so the first fix moves the map.
    var pendingRecentre = false

    override init() {
        super.init()
        manager.delegate = self
        authorization = manager.authorizationStatus
    }

    func locate() {
        pendingRecentre = true
        switch manager.authorizationStatus {
        case .notDetermined: manager.requestWhenInUseAuthorization()
        case .authorizedWhenInUse, .authorizedAlways: manager.requestLocation()
        default: break
        }
    }

    var denied: Bool { authorization == .denied || authorization == .restricted }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        MainActor.assumeIsolated {
            authorization = status
            if pendingRecentre, status == .authorizedWhenInUse || status == .authorizedAlways { self.manager.requestLocation() }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let c = locations.last?.coordinate else { return }
        MainActor.assumeIsolated { location = c }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {}
}
