import Foundation
import ScreenSaver

/// Persisted toggle for music: whether the screensaver asks the Pickleball
/// Screensaver Helper to play its playlist and shows the Now Playing card.
/// The playlist and play order are the helper's own settings.
struct MusicSettings {
    var showNowPlaying = true

    private static let moduleName = "com.pickleball.screensaver"
    private static var defaults: ScreenSaverDefaults? {
        ScreenSaverDefaults(forModuleWithName: moduleName)
    }

    static func load() -> MusicSettings {
        var s = MusicSettings()
        if let d = defaults, d.object(forKey: "ShowNowPlaying") != nil {
            s.showNowPlaying = d.bool(forKey: "ShowNowPlaying")
        }
        return s
    }

    func save() {
        guard let d = Self.defaults else { return }
        d.set(showNowPlaying, forKey: "ShowNowPlaying")
        d.synchronize()
    }
}
