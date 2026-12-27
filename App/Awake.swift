// Keeps the app awake during a shift, so it can ask the box for new transfers with the phone locked.
// iOS lets an app run on while it uses the location in the background. The location itself is not read, saved or sent.
import CoreLocation

final class Awake: NSObject, CLLocationManagerDelegate {
    static let shared = Awake()
    private let manager = CLLocationManager()
    private(set) var on = false
    var woke: (() -> Void)?

    private override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters // coarser than this and iOS puts the app to sleep
        manager.distanceFilter = kCLDistanceFilterNone
        manager.pausesLocationUpdatesAutomatically = false
        manager.activityType = .other
    }

    var allowed: Bool { [.authorizedWhenInUse, .authorizedAlways].contains(manager.authorizationStatus) }
    var refused: Bool { [.denied, .restricted].contains(manager.authorizationStatus) }

    func start() {
        on = true
        if manager.authorizationStatus == .notDetermined { manager.requestWhenInUseAuthorization(); return }
        guard allowed else { return }
        manager.allowsBackgroundLocationUpdates = true
        manager.showsBackgroundLocationIndicator = true
        manager.startUpdatingLocation()
    }

    func stop() {
        on = false
        manager.stopUpdatingLocation()
        manager.allowsBackgroundLocationUpdates = false
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) { if on { start() } }
    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) { woke?() }
    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {}
}
