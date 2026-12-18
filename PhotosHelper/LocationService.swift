import AppKit
import CoreLocation
import OSLog

/// Finds the Mac's city for the screensaver's weather and tournament cards
/// and hands it over (see `LocationBridge.swift`). The Mac's coordinates stay
/// here: the saver gets the nearest tracked metro, or beyond 60 miles the
/// town's name with rounded coordinates.
final class LocationService: NSObject, CLLocationManagerDelegate {
    private enum Keys {
        static let place = "LocationPlace"
    }

    /// Requests from the saver arrive on every start; don't locate again for each.
    private static let minimumInterval: TimeInterval = 10 * 60
    private static let log = Logger(subsystem: PhotosBridge.helperBundleIdentifier, category: "location")

    private let manager = CLLocationManager()
    private let geocoder = CLGeocoder()
    private let defaults = UserDefaults.standard
    private var locating = false
    private var lastFix: Date?
    private(set) var failed = false
    /// The last place found, kept across launches.
    private(set) var place: HelperLocation?
    /// Called on the main thread when the place or the permission changes.
    var onChange: (() -> Void)?

    override init() {
        place = UserDefaults.standard.string(forKey: Keys.place).flatMap(HelperLocation.decode)
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyKilometer
    }

    deinit {
        DistributedNotificationCenter.default().removeObserver(self)
        NSWorkspace.shared.notificationCenter.removeObserver(self)
    }

    /// Answers the saver's requests and follows the Mac after sleep.
    func start() {
        // A menu bar app is never the active app, so don't let delivery wait for that.
        DistributedNotificationCenter.default().addObserver(
            self, selector: #selector(requested(_:)),
            name: Notification.Name(HelperLocation.requestNotification),
            object: nil, suspensionBehavior: .deliverImmediately)
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(requested(_:)),
            name: NSWorkspace.didWakeNotification, object: nil)
        post()
        refresh()
    }

    var status: CLAuthorizationStatus { manager.authorizationStatus }

    var isAuthorized: Bool {
        switch status {
        case .notDetermined, .restricted, .denied: return false
        default: return true
        }
    }

    /// Shows the Location Services prompt if macOS hasn't asked yet.
    func requestAccessIfNeeded() {
        guard status == .notDetermined else { return }
        NSApp.activate(ignoringOtherApps: true)
        manager.requestWhenInUseAuthorization()
    }

    /// Locates again, unless a recent fix is still good.
    func refresh(force: Bool = false) {
        guard isAuthorized, !locating else { return }
        if !force, let lastFix, Date().timeIntervalSince(lastFix) < Self.minimumInterval { return }
        locating = true
        manager.requestLocation()
    }

    @objc private func requested(_ note: Notification) {
        post()
        refresh()
    }

    /// Sends the current place to the saver and the Options sheet.
    private func post() {
        guard let text = place?.encoded() else { return }
        DistributedNotificationCenter.default().postNotificationName(
            Notification.Name(HelperLocation.updateNotification),
            object: text, userInfo: nil, deliverImmediately: true)
    }

    private func found(_ newPlace: HelperLocation?) {
        locating = false
        guard let newPlace, let text = newPlace.encoded() else {
            failed = true
            onChange?()
            return
        }
        failed = false
        lastFix = Date()
        place = newPlace
        defaults.set(text, forKey: Keys.place)
        post()
        onChange?()
    }

    // MARK: CLLocationManagerDelegate

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        onChange?()
        refresh(force: true)
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let location = locations.last else {
            found(nil)
            return
        }
        let coordinate = location.coordinate
        guard HelperLocation.needsTown(latitude: coordinate.latitude, longitude: coordinate.longitude) else {
            found(HelperLocation.resolve(latitude: coordinate.latitude, longitude: coordinate.longitude,
                                         town: nil, region: nil))
            return
        }
        // Too far from every tracked metro: name the town for the weather card.
        geocoder.reverseGeocodeLocation(location) { [weak self] placemarks, error in
            DispatchQueue.main.async {
                if let error { Self.log.error("Reverse geocoding failed: \(error.localizedDescription, privacy: .public)") }
                let mark = placemarks?.first
                self?.found(HelperLocation.resolve(
                    latitude: coordinate.latitude, longitude: coordinate.longitude,
                    town: mark?.locality ?? mark?.subAdministrativeArea ?? mark?.administrativeArea,
                    region: mark?.locality == nil ? mark?.country : (mark?.administrativeArea ?? mark?.country)))
            }
        }
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Self.log.error("Location failed: \(error.localizedDescription, privacy: .public)")
        locating = false
        failed = true
        onChange?()
    }
}
