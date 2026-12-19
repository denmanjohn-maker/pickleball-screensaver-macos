import Foundation
import CoreGraphics
import ImageIO

/// Tells the Pickleball Screensaver Helper that the screensaver started or
/// stopped, and keeps what the helper says Music is playing for the Now
/// Playing card (see `MusicBridge.swift`). Runs sandboxed, in the saver.
final class HelperMusicClient: NSObject {
    struct Snapshot {
        var track: NowPlaying
        /// System uptime when the track arrived; nil holds the position still (previews).
        var receivedAt: TimeInterval?
        var art: CGImage?

        /// Seconds into the track at system uptime `now`.
        func position(at now: TimeInterval) -> Double {
            guard track.state == .playing, let receivedAt else { return track.position }
            let position = track.position + max(0, now - receivedAt)
            return track.duration > 0 ? min(track.duration, position) : position
        }
    }

    /// Longest side of decoded artwork, whatever the sender claims.
    private static let maxArtPixels = 512

    /// The latest track, or nil before the helper answers and after `stop`.
    private(set) var snapshot: Snapshot?
    /// Bumped when the card would draw differently (not for the position alone).
    private(set) var revision = 0
    /// Art that arrived before its track did.
    private var spareArt: (key: String, image: CGImage)?
    private var observing = false

    deinit {
        if observing { DistributedNotificationCenter.default().removeObserver(self) }
    }

    /// Starts listening (once) and tells the helper the screensaver started.
    func start() {
        let center = DistributedNotificationCenter.default()
        if !observing {
            observing = true
            // The host is never the active app, so don't let delivery wait for that.
            for (name, selector) in [(MusicBridge.updateNotification, #selector(updateReceived(_:))),
                                     (MusicBridge.artworkNotification, #selector(artworkReceived(_:)))] {
                center.addObserver(self, selector: selector, name: Notification.Name(name),
                                   object: nil, suspensionBehavior: .deliverImmediately)
            }
        }
        center.postNotificationName(Notification.Name(MusicBridge.startNotification),
                                    object: nil, userInfo: nil, deliverImmediately: true)
    }

    /// Tells the helper the screensaver stopped, and forgets the track.
    func stop() {
        DistributedNotificationCenter.default().postNotificationName(
            Notification.Name(MusicBridge.stopNotification),
            object: nil, userInfo: nil, deliverImmediately: true)
        guard snapshot != nil else { return }
        snapshot = nil
        revision &+= 1
    }

    @objc private func updateReceived(_ note: Notification) {
        guard let text = note.object as? String, let track = NowPlaying.decode(text) else { return }
        onMain { self.apply(track, at: ProcessInfo.processInfo.systemUptime) }
    }

    @objc private func artworkReceived(_ note: Notification) {
        guard let text = note.object as? String, let artwork = MusicArtwork.decode(text) else { return }
        // Decoding stays off the render thread.
        DispatchQueue.global(qos: .utility).async {
            guard let image = Self.decodeImage(artwork.jpeg) else { return }
            DispatchQueue.main.async { self.apply(artKey: artwork.key, image: image) }
        }
    }

    private func onMain(_ body: @escaping () -> Void) {
        if Thread.isMainThread { body() } else { DispatchQueue.main.async(execute: body) }
    }

    /// Takes a track from the helper. Main thread.
    func apply(_ track: NowPlaying, at now: TimeInterval?) {
        let sameCard = snapshot?.track.sameCard(as: track) ?? false
        var art = snapshot?.track.artKey == track.artKey ? snapshot?.art : nil
        if art == nil, let spare = spareArt, spare.key == track.artKey { art = spare.image }
        snapshot = Snapshot(track: track, receivedAt: now, art: art)
        if !sameCard { revision &+= 1 }
    }

    /// Takes decoded artwork: shown when it is the current track's, kept for
    /// the next update otherwise. Main thread.
    func apply(artKey: String, image: CGImage) {
        spareArt = (artKey, image)
        guard var current = snapshot, current.track.artKey == artKey else { return }
        current.art = image
        snapshot = current
        revision &+= 1
    }

    /// The image in `data`, downsized, or nil when it isn't one.
    static func decodeImage(_ data: Data) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxArtPixels,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }
}
