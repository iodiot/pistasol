import CoreLocation
import Observation
import PistaSolKit

/// When-in-use location for "where am I" and the nearby list.
@Observable @MainActor
final class LocationController: NSObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    var location: CLLocationCoordinate2D?
    private var lastFix: Fix?
    var authorization: CLAuthorizationStatus = .notDetermined
    /// Set while a press waits for permission, so granting it asks for a fix.
    private var pendingRecentre = false
    private var recentre = Recentre()
    /// Where the map should go for the user's press, with a count bumped on every move so the map
    /// recentres even when the point did not change.
    private(set) var recentreTarget: GeoPoint?
    private(set) var recentreCount = 0
    /// One-off message for the user (permission refused, no fix).
    var notice: String?

    override init() {
        super.init()
        manager.delegate = self
        authorization = manager.authorizationStatus
    }

    func locate() {
        pendingRecentre = true
        if let now = recentre.pressed(lastFix: denied ? nil : lastFix, at: .now) { show(now) }
        switch manager.authorizationStatus {
        case .notDetermined: manager.requestWhenInUseAuthorization()
        case .authorizedWhenInUse, .authorizedAlways: manager.requestLocation()
        default: break
        }
    }

    private func show(_ p: GeoPoint) {
        recentreTarget = p
        recentreCount += 1
    }

    var denied: Bool { authorization == .denied || authorization == .restricted }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        MainActor.assumeIsolated {
            authorization = status
            if pendingRecentre, status == .authorizedWhenInUse || status == .authorizedAlways { self.manager.requestLocation() }
            if pendingRecentre, status == .denied || status == .restricted {
                pendingRecentre = false
                _ = recentre.failed()
                notice = "Location is off for Pista Sol in Settings"
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let last = locations.last else { return }
        MainActor.assumeIsolated {
            location = last.coordinate
            let p = GeoPoint(lon: last.coordinate.longitude, lat: last.coordinate.latitude)
            lastFix = Fix(point: p, time: last.timestamp)
            pendingRecentre = false
            if let target = recentre.fixArrived(p) { show(target) }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        MainActor.assumeIsolated {
            pendingRecentre = false
            switch recentre.failed() {
            case .show(let p): show(p)
            case .notice: notice = "Can't find your location right now"
            case .nothing: break
            }
        }
    }
}
