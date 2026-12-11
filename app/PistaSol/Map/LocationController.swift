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
    /// Location updates run while the app is open, so a press has the position at hand instead of waiting
    /// seconds for a one-off fix.
    private var tracking = false

    override init() {
        super.init()
        manager.delegate = self
        // a court is tens of metres across: that is close enough, and such a fix comes far sooner than the best one
        manager.desiredAccuracy = kCLLocationAccuracyNearestTenMeters
        manager.distanceFilter = 10
        authorization = manager.authorizationStatus
        startTracking()
    }

    private var authorized: Bool { authorization == .authorizedWhenInUse || authorization == .authorizedAlways }

    private func startTracking() {
        guard authorized, !tracking else { return }
        tracking = true
        manager.startUpdatingLocation()
    }

    func locate() {
        pendingRecentre = true
        let live = tracking && lastFix != nil
        if let now = recentre.pressed(lastFix: denied ? nil : lastFix, at: .now, tracking: live) { show(now) }
        if live { pendingRecentre = false; return }
        switch manager.authorizationStatus {
        case .notDetermined: manager.requestWhenInUseAuthorization()
        case .authorizedWhenInUse, .authorizedAlways: startTracking(); manager.requestLocation()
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
            startTracking()
            if pendingRecentre, status == .authorizedWhenInUse || status == .authorizedAlways { self.manager.requestLocation() }
            if status == .denied || status == .restricted, tracking { tracking = false; self.manager.stopUpdatingLocation() }
            if pendingRecentre, status == .denied || status == .restricted {
                pendingRecentre = false
                _ = recentre.failed()
                notice = "Location is off for Pista Sol in Settings"
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        // the first fix may be the phone's last one from before a flight
        guard let last = locations.last, -last.timestamp.timeIntervalSinceNow < 300 else { return }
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
