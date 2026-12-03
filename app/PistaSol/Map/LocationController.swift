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
    /// Bumped on every fix the user asked for, so the map recentres even when the position did not change.
    var fixCount = 0
    /// One-off message for the user (permission refused, no fix).
    var notice: String?

    override init() {
        super.init()
        manager.delegate = self
        authorization = manager.authorizationStatus
    }

    func locate() {
        pendingRecentre = true
        if location != nil, !denied { fixCount += 1 }     // recentre right away on the last fix, then refresh it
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
            if pendingRecentre, status == .denied || status == .restricted {
                pendingRecentre = false
                notice = "Location is off for Pista Sol in Settings"
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let c = locations.last?.coordinate else { return }
        MainActor.assumeIsolated {
            location = c
            if pendingRecentre { fixCount += 1 }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        MainActor.assumeIsolated {
            if pendingRecentre, location == nil {
                pendingRecentre = false
                notice = "Can't find your location right now"
            }
        }
    }
}
