import AppKit
import ImageIO
import OSLog
import UniformTypeIdentifiers

/// Plays the chosen Music playlist while the screensaver runs and tells the
/// saver what is playing (see `MusicBridge.swift`). The saver can't send
/// Apple Events from its sandbox; the helper can, once the user allows it to
/// control Music (Privacy & Security › Automation).
///
/// Music that was already playing when the screensaver started is left
/// alone: it is reported, never replaced, and not paused afterwards. Only
/// playback the helper started is paused when the screensaver stops.
final class MusicService: NSObject {
    enum Order: String {
        case inOrder = "repeat"
        case shuffle

        var title: String { self == .shuffle ? "Shuffle and Repeat" : "Repeat" }
    }

    enum Access {
        case unknown, granted, denied
    }

    struct Playlist: Equatable {
        var identifier: String
        var name: String
    }

    private enum Keys {
        static let playlistID = "MusicPlaylistID"
        static let playlistName = "MusicPlaylistName"
        static let order = "MusicOrder"
        static let granted = "MusicAccessGranted"
        static let playlists = "MusicPlaylists"
    }

    /// What Music's transport is doing, read apart from the track.
    private enum Transport {
        case notRunning, playing, idle, unknown
    }

    private static let musicBundleIdentifier = "com.apple.Music"
    /// Music's own broadcast of each track change, pause and resume.
    private static let playerInfoNotification = "com.apple.Music.playerInfo"
    /// Posted by macOS when any screensaver ends. The host doesn't always
    /// tell a saver it stopped, so this backs up the saver's own notification.
    private static let screenSaverStoppedNotification = "com.apple.screensaver.didstop"
    /// Apple Events: the user declined to let this app control Music.
    private static let notPermittedError = -1743
    /// Sides of the artwork sent to the saver, tried in turn until one fits.
    private static let artworkSides = [200, 144, 96]
    private static let log = Logger(subsystem: PhotosBridge.helperBundleIdentifier, category: "music")

    private let defaults = UserDefaults.standard
    /// The screensaver is running.
    private var active = false
    private var startedPlayback = false
    /// The artwork the saver already has.
    private var sentArtKey: String?
    /// A track found to have no artwork to send, so it isn't asked for again.
    private var artlessKey: String?
    private(set) var access: Access
    /// The user's playlists, as last read from Music (kept across launches).
    private(set) var playlists: [Playlist] = []

    override init() {
        access = UserDefaults.standard.bool(forKey: Keys.granted) ? .granted : .unknown
        let saved = UserDefaults.standard.array(forKey: Keys.playlists) as? [[String]] ?? []
        playlists = saved.compactMap { pair -> Playlist? in
            guard pair.count == 2, Self.isPersistentID(pair[0]), !pair[1].isEmpty else { return nil }
            return Playlist(identifier: pair[0], name: pair[1])
        }
        super.init()
    }

    deinit {
        DistributedNotificationCenter.default().removeObserver(self)
    }

    // MARK: Settings

    var playlistIdentifier: String? { defaults.string(forKey: Keys.playlistID) }
    var playlistName: String? { defaults.string(forKey: Keys.playlistName) }

    var order: Order {
        get { defaults.string(forKey: Keys.order).flatMap(Order.init(rawValue:)) ?? .inOrder }
        set { defaults.set(newValue.rawValue, forKey: Keys.order) }
    }

    func choose(_ playlist: Playlist?) {
        defaults.set(playlist?.identifier, forKey: Keys.playlistID)
        defaults.set(playlist?.name, forKey: Keys.playlistName)
    }

    /// One line for the helper's menu.
    var statusText: String {
        if access == .denied { return "Allow Music under Privacy & Security › Automation" }
        guard let name = playlistName, playlistIdentifier != nil else {
            return "Choose a playlist to play with the screensaver"
        }
        return "Plays “\(name)” when the screensaver starts"
    }

    var isMusicRunning: Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: Self.musicBundleIdentifier).isEmpty
    }

    // MARK: Lifecycle

    /// Follows the screensaver and Music.
    func start() {
        let center = DistributedNotificationCenter.default()
        // A menu bar app is never the active app, so don't let delivery wait for that.
        for (name, selector) in [(MusicBridge.startNotification, #selector(screenSaverStarted(_:))),
                                 (MusicBridge.stopNotification, #selector(screenSaverStopped(_:))),
                                 (Self.screenSaverStoppedNotification, #selector(screenSaverStopped(_:))),
                                 (Self.playerInfoNotification, #selector(playerChanged(_:)))] {
            center.addObserver(self, selector: selector, name: Notification.Name(name),
                               object: nil, suspensionBehavior: .deliverImmediately)
        }
    }

    /// Each display's view posts this, so a second one only gets the report again.
    @objc private func screenSaverStarted(_ note: Notification) {
        // Until the user has allowed Music from the menu, send it nothing: the
        // Automation prompt must never come up under the screensaver.
        guard access == .granted else { return }
        sentArtKey = nil   // a view that just started listening has no artwork yet
        artlessKey = nil
        if !active {
            active = true
            startedPlayback = false
            // Play only when Music is known to be silent. Anything already
            // playing, or a state that couldn't be read, is left alone.
            switch transport() {
            case .notRunning, .idle:
                if let identifier = playlistIdentifier, Self.isPersistentID(identifier) {
                    startedPlayback = play(playlist: identifier)
                }
            case .playing, .unknown:
                break
            }
        }
        report()
    }

    @objc private func screenSaverStopped(_ note: Notification) {
        guard active else { return }
        active = false
        sentArtKey = nil
        artlessKey = nil
        guard startedPlayback else { return }
        startedPlayback = false
        if isMusicRunning {
            _ = run("with timeout of 10 seconds\ntell application \"Music\" to pause\nend timeout")
        }
    }

    @objc private func playerChanged(_ note: Notification) {
        guard active else { return }
        report()
    }

    // MARK: Music

    /// Reads the user's playlists, opening Music if it isn't running. Only
    /// ever called from the menu's own action: it waits on Music, and the
    /// first time macOS asks whether the helper may control it.
    func loadPlaylists() {
        let script = """
        with timeout of 20 seconds
            tell application "Music"
                return {persistent ID of every user playlist, name of every user playlist}
            end tell
        end timeout
        """
        guard let result = run(script), result.numberOfItems == 2,
              let identifiers = result.atIndex(1), let names = result.atIndex(2),
              identifiers.numberOfItems == names.numberOfItems else { return }
        var found: [Playlist] = []
        if identifiers.numberOfItems > 0 {
            for index in 1...identifiers.numberOfItems {
                guard let identifier = identifiers.atIndex(index)?.stringValue, Self.isPersistentID(identifier),
                      let name = names.atIndex(index)?.stringValue, !name.isEmpty else { continue }
                found.append(Playlist(identifier: identifier, name: name))
            }
        }
        playlists = found
        defaults.set(found.map { [$0.identifier, $0.name] }, forKey: Keys.playlists)
        // Follow a rename of the chosen playlist.
        if let chosen = found.first(where: { $0.identifier == playlistIdentifier }) {
            defaults.set(chosen.name, forKey: Keys.playlistName)
        }
    }

    /// Music's persistent IDs are hex. Anything else never reaches a script.
    private static func isPersistentID(_ text: String) -> Bool {
        !text.isEmpty && text.utf8.count <= 32 && text.unicodeScalars.allSatisfy {
            CharacterSet(charactersIn: "0123456789ABCDEFabcdef").contains($0)
        }
    }

    private func play(playlist identifier: String) -> Bool {
        let script = """
        with timeout of 20 seconds
            tell application "Music"
                set shuffle enabled to \(order == .shuffle ? "true" : "false")
                set song repeat to all
                play (first user playlist whose persistent ID is "\(identifier)")
            end tell
        end timeout
        """
        return run(script) != nil
    }

    /// Whether Music is playing, without touching the track (a stream may have none to read).
    private func transport() -> Transport {
        guard isMusicRunning else { return .notRunning }
        let script = """
        with timeout of 10 seconds
            tell application "Music"
                if player state is playing then return "playing"
                if player state is paused or player state is stopped then return "idle"
                return "other"
            end tell
        end timeout
        """
        switch run(script)?.stringValue {
        case "playing": return .playing
        case "idle": return .idle
        default: return .unknown   // fast forwarding, rewinding, or the script failed
        }
    }

    /// What Music is doing, or nil when it isn't running (asking would open it).
    private func playerState() -> NowPlaying? {
        guard isMusicRunning else { return nil }
        let script = """
        with timeout of 10 seconds
            tell application "Music"
                set theState to "stopped"
                if player state is playing then set theState to "playing"
                if player state is paused then set theState to "paused"
                try
                    set theTrack to current track
                    return {theState, name of theTrack, artist of theTrack, album of theTrack, duration of theTrack, player position}
                on error
                    return {theState, "", "", "", 0, 0}
                end try
            end tell
        end timeout
        """
        guard let result = run(script), result.numberOfItems == 6 else { return nil }
        func text(_ index: Int) -> String { MusicBridge.clean(result.atIndex(index)?.stringValue ?? "") }
        func seconds(_ index: Int) -> Double {
            let value = result.atIndex(index)?.doubleValue ?? 0
            return value.isFinite ? min(max(0, value), MusicBridge.maxSeconds) : 0
        }
        let title = text(2), artist = text(3), album = text(4)
        var state: NowPlaying.State
        switch result.atIndex(1)?.stringValue ?? "" {
        case "playing": state = .playing
        case "paused": state = .paused
        default: state = .stopped   // fast forwarding and rewinding included
        }
        if title.isEmpty { state = .stopped }
        return NowPlaying(state: state, title: title, artist: artist, album: album,
                          duration: seconds(5), position: seconds(6),
                          artKey: title.isEmpty ? "" : MusicBridge.artKey(album: album, artist: artist, title: title))
    }

    /// Tells the saver what is playing, then sends the artwork it doesn't have.
    /// The track goes first, so its position is fresh when it arrives: the
    /// artwork can take Music a while.
    private func report() {
        let stopped = NowPlaying(state: .stopped, title: "", artist: "", album: "",
                                 duration: 0, position: 0, artKey: "")
        let track = playerState() ?? stopped
        guard let update = track.encoded() else { return }
        let center = DistributedNotificationCenter.default()
        center.postNotificationName(Notification.Name(MusicBridge.updateNotification),
                                    object: update, userInfo: nil, deliverImmediately: true)

        let key = track.artKey
        guard track.state == .playing, !key.isEmpty, key != sentArtKey, key != artlessKey else { return }
        let artwork = currentArtwork(key: key)
        // Music may have moved on while it was asked: this image then belongs
        // to another track. Its own broadcast brings the next report.
        guard playerState()?.artKey == key else { return }
        guard let artwork, let encoded = artwork.encoded() else {
            artlessKey = key   // the saver shows its placeholder
            return
        }
        center.postNotificationName(Notification.Name(MusicBridge.artworkNotification),
                                    object: encoded, userInfo: nil, deliverImmediately: true)
        sentArtKey = key
    }

    /// The current track's artwork as a small JPEG that fits the bridge.
    private func currentArtwork(key: String) -> MusicArtwork? {
        let script = """
        with timeout of 10 seconds
            tell application "Music"
                try
                    return raw data of artwork 1 of current track
                on error
                    return missing value
                end try
            end tell
        end timeout
        """
        guard let data = run(script)?.data, !data.isEmpty,
              let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        for side in Self.artworkSides {
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: side,
            ]
            guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
            let jpeg = NSMutableData()
            guard let destination = CGImageDestinationCreateWithData(
                jpeg, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
            CGImageDestinationAddImage(destination, image,
                                       [kCGImageDestinationLossyCompressionQuality: 0.7] as CFDictionary)
            guard CGImageDestinationFinalize(destination) else { return nil }
            let artwork = MusicArtwork(key: key, jpeg: jpeg as Data)
            if artwork.encoded() != nil { return artwork }
        }
        return nil
    }

    /// Asks macOS for permission to control Music by sending it one harmless
    /// event (which opens Music). Once declined, macOS doesn't ask again.
    func requestAccess() {
        _ = run("with timeout of 20 seconds\ntell application \"Music\" to get player state\nend timeout")
    }

    /// Runs an AppleScript on the main thread, as NSAppleScript requires.
    /// Scripts carry their own timeouts, so a busy Music can't hang the menu.
    private func run(_ source: String) -> NSAppleEventDescriptor? {
        dispatchPrecondition(condition: .onQueue(.main))
        var error: NSDictionary?
        let result = NSAppleScript(source: source)?.executeAndReturnError(&error)
        if let error {
            let number = error[NSAppleScript.errorNumber] as? Int ?? 0
            if number == Self.notPermittedError {
                access = .denied
                defaults.set(false, forKey: Keys.granted)
            }
            Self.log.error("Music script failed: \(number, privacy: .public)")
            return nil
        }
        if access != .granted {
            access = .granted
            defaults.set(true, forKey: Keys.granted)
        }
        return result
    }
}
