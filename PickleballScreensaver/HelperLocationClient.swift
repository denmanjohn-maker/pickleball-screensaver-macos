import Foundation

/// Asks the Pickleball Screensaver Helper for the weather city and listens
/// for its answer (see `LocationBridge.swift`). Used by the saver's view and
/// the Options sheet, both of which run sandboxed.
final class HelperLocationClient: NSObject {
    private let onLocation: (HelperLocation) -> Void
    private var observing = false

    /// `onLocation` is called on the main thread with each valid place.
    init(onLocation: @escaping (HelperLocation) -> Void) {
        self.onLocation = onLocation
        super.init()
    }

    deinit {
        if observing { DistributedNotificationCenter.default().removeObserver(self) }
    }

    /// Starts listening (once) and asks the helper for its current place.
    func start() {
        let center = DistributedNotificationCenter.default()
        if !observing {
            observing = true
            // The host is never the active app, so don't let delivery wait for that.
            center.addObserver(self, selector: #selector(received(_:)),
                               name: Notification.Name(HelperLocation.updateNotification),
                               object: nil, suspensionBehavior: .deliverImmediately)
        }
        center.postNotificationName(Notification.Name(HelperLocation.requestNotification),
                                    object: nil, userInfo: nil, deliverImmediately: true)
    }

    @objc private func received(_ note: Notification) {
        guard let text = note.object as? String, let place = HelperLocation.decode(text) else { return }
        if Thread.isMainThread {
            onLocation(place)
        } else {
            DispatchQueue.main.async { self.onLocation(place) }
        }
    }
}
