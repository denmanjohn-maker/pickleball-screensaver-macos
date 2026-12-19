import Foundation

/// Shared between the screensaver and the Pickleball Screensaver Helper
/// (compiled into both; Foundation only).
///
/// The saver runs inside Apple's sandboxed `legacyScreenSaver` host, which
/// can't send Apple Events, so it can neither start Music nor ask it what is
/// playing. The helper can. The saver posts `startNotification` when it
/// starts and `stopNotification` when it stops (no object or userInfo, the
/// only form a sandboxed process may post). In between the helper plays the
/// chosen playlist and reports the track with `updateNotification` and its
/// album art with `artworkNotification`, each carried in the notification's
/// `object`.
enum MusicBridge {
    static let startNotification = "com.pickleball.screensaver.music.start"
    static let stopNotification = "com.pickleball.screensaver.music.stop"
    static let updateNotification = "com.pickleball.screensaver.music.update"
    static let artworkNotification = "com.pickleball.screensaver.music.artwork"

    static let version = "1"
    static let separator: Character = "|"
    static let maxFieldLength = 120
    /// A field's UTF-8 size too, so three full ones always fit an update.
    static let maxFieldBytes = 480
    static let maxKeyLength = 32
    /// Longest track the bridge describes, in seconds.
    static let maxSeconds = 24.0 * 60 * 60
    static let maxUpdateBytes = 2048
    static let maxArtworkBytes = 64 * 1024

    /// Drops the separator and control characters and bounds the length.
    static func clean(_ text: String) -> String {
        var scalars = String.UnicodeScalarView()
        for scalar in text.unicodeScalars
        where scalar != "|" && !CharacterSet.controlCharacters.contains(scalar) {
            scalars.append(scalar)
        }
        var text = String(String(scalars).trimmingCharacters(in: .whitespaces).prefix(maxFieldLength))
        while text.utf8.count > maxFieldBytes { text.removeLast() }
        // The cut may have landed after a space; cleaning twice must change nothing.
        return text.trimmingCharacters(in: .whitespaces)
    }

    /// Names one album's art: lowercase hex, or empty for no art.
    static func isValidKey(_ key: String) -> Bool {
        key.utf8.count <= maxKeyLength && key.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
    }

    /// A stable key for a track's album art (FNV-1a, so it is the same in every process).
    static func artKey(album: String, artist: String, title: String) -> String {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        // Tracks of one album share its art; a track without an album gets its own.
        let source = album.isEmpty ? "\(artist)\n\(title)" : "\(artist)\n\(album)"
        for byte in source.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x0000_0100_0000_01b3
        }
        return String(format: "%016llx", hash)
    }
}

/// What Music is playing, as the helper tells the saver.
struct NowPlaying: Equatable {
    enum State: String {
        case playing, paused, stopped
    }

    var state: State
    var title: String
    var artist: String
    var album: String
    /// Seconds; 0 when the track has no length (a radio stream).
    var duration: Double
    /// Seconds into the track when the helper posted this.
    var position: Double
    /// Which artwork goes with the track; empty for none.
    var artKey: String

    /// Whether two updates show the same card (the position aside).
    func sameCard(as other: NowPlaying) -> Bool {
        state == other.state && title == other.title && artist == other.artist
            && album == other.album && artKey == other.artKey && duration == other.duration
    }

    private var isValid: Bool {
        guard title == MusicBridge.clean(title), artist == MusicBridge.clean(artist),
              album == MusicBridge.clean(album), MusicBridge.isValidKey(artKey),
              duration.isFinite, position.isFinite,
              (0...MusicBridge.maxSeconds).contains(duration),
              (0...MusicBridge.maxSeconds).contains(position) else { return false }
        // Something playing or paused has a name; stopped may have none.
        return state == .stopped || !title.isEmpty
    }

    /// "1|playing|Title|Artist|Album|215.0|12.5|9f3c…", or nil for a track that wouldn't decode.
    func encoded() -> String? {
        guard isValid else { return nil }
        let posix = Locale(identifier: "en_US_POSIX")
        let text = [MusicBridge.version, state.rawValue, title, artist, album,
                    String(format: "%.1f", locale: posix, duration),
                    String(format: "%.1f", locale: posix, position),
                    artKey]
            .joined(separator: String(MusicBridge.separator))
        return text.utf8.count <= MusicBridge.maxUpdateBytes ? text : nil
    }

    /// Any local process can post the notification, so accept only a
    /// well-formed track. The worst a forged one can do is show another title.
    static func decode(_ text: String) -> NowPlaying? {
        guard text.utf8.count <= MusicBridge.maxUpdateBytes else { return nil }
        let parts = text.split(separator: MusicBridge.separator, omittingEmptySubsequences: false).map(String.init)
        guard parts.count == 8, parts[0] == MusicBridge.version,
              let state = State(rawValue: parts[1]),
              let duration = Double(parts[5]), let position = Double(parts[6]) else { return nil }
        let track = NowPlaying(state: state, title: parts[2], artist: parts[3], album: parts[4],
                               duration: duration, position: position, artKey: parts[7])
        return track.isValid ? track : nil
    }
}

/// One album's art, as a small JPEG.
struct MusicArtwork: Equatable {
    var key: String
    var jpeg: Data

    /// "1|9f3c…|<base64>", or nil when the image is missing or too large to send.
    func encoded() -> String? {
        guard !key.isEmpty, MusicBridge.isValidKey(key), !jpeg.isEmpty else { return nil }
        let text = [MusicBridge.version, key, jpeg.base64EncodedString()]
            .joined(separator: String(MusicBridge.separator))
        return text.utf8.count <= MusicBridge.maxArtworkBytes ? text : nil
    }

    /// Bounded and well-formed only; the bytes are checked again when decoded as an image.
    static func decode(_ text: String) -> MusicArtwork? {
        guard text.utf8.count <= MusicBridge.maxArtworkBytes else { return nil }
        let parts = text.split(separator: MusicBridge.separator, omittingEmptySubsequences: false).map(String.init)
        guard parts.count == 3, parts[0] == MusicBridge.version,
              !parts[1].isEmpty, MusicBridge.isValidKey(parts[1]),
              let jpeg = Data(base64Encoded: parts[2]), !jpeg.isEmpty else { return nil }
        return MusicArtwork(key: parts[1], jpeg: jpeg)
    }
}
