import AppKit
import CoreLocation
import Photos
import ServiceManagement

final class HelperAppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate, PHPhotoLibraryChangeObserver {
    private enum Keys {
        static let album = "AlbumIdentifier"
        static let configuredLoginItem = "ConfiguredLoginItem"
        static let loginItemPath = "LoginItemPath"
        static let loginItemWanted = "LoginItemWanted"
    }

    private static let photosPrivacyURL = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Photos")!
    private static let locationPrivacyURL = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_LocationServices")!
    private static let screenSaverSettingsURL = URL(string: "x-apple.systempreferences:com.apple.ScreenSaver-Settings.extension")!
    /// Catches iCloud downloads and edits Photos doesn't report as album changes.
    private static let periodicSync: TimeInterval = 6 * 60 * 60

    private let defaults = UserDefaults.standard
    private let exporter = AlbumExporter()
    private let location = LocationService()
    private var statusItem: NSStatusItem!
    private var statusText = "Starting…"
    private var syncing = false
    private var observingLibrary = false
    private var periodicTimer: Timer?

    private var albumIdentifier: String? {
        get { defaults.string(forKey: Keys.album) }
        set { defaults.set(newValue, forKey: Keys.album) }
    }

    // MARK: Lifecycle

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = statusItem.button {
            let image = NSImage(systemSymbolName: "figure.pickleball",
                                accessibilityDescription: PhotosBridge.helperAppName)
                ?? NSImage(systemSymbolName: "photo.on.rectangle.angled",
                           accessibilityDescription: PhotosBridge.helperAppName)
            image?.isTemplate = true
            button.image = image
            button.toolTip = PhotosBridge.helperAppName
        }
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu

        configureLoginItem()
        periodicTimer = Timer.scheduledTimer(timeInterval: Self.periodicSync, target: self,
                                             selector: #selector(periodicRefresh(_:)), userInfo: nil, repeats: true)
        location.start()

        switch PHPhotoLibrary.authorizationStatus(for: .readWrite) {
        case .notDetermined:
            statusText = "Photos access needed"
            // Location is asked once the Photos prompt is answered, so the two don't stack.
            requestAccess()
        default:
            startObservingIfAuthorized()
            sync()
            location.requestAccessIfNeeded()
        }
    }

    @objc private func periodicRefresh(_ sender: Any?) {
        sync()
        location.refresh()
    }

    func applicationWillTerminate(_ notification: Notification) {
        if observingLibrary { PHPhotoLibrary.shared().unregisterChangeObserver(self) }
    }

    /// Opening the app again (from Finder, Options or the installer) shows the menu.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showMenu()
        return false
    }

    private func showMenu() {
        DispatchQueue.main.async { self.statusItem.button?.performClick(nil) }
    }

    // MARK: Photos

    private func requestAccess() {
        NSApp.activate(ignoringOtherApps: true)
        PHPhotoLibrary.requestAuthorization(for: .readWrite) { status in
            DispatchQueue.main.async {
                self.startObservingIfAuthorized()
                self.sync()
                self.location.requestAccessIfNeeded()
                if AlbumExporter.isAuthorized(status), self.albumIdentifier == nil {
                    // First run: open the menu so the album choice is obvious.
                    self.showMenu()
                }
            }
        }
    }

    private func startObservingIfAuthorized() {
        guard !observingLibrary, AlbumExporter.isAuthorized() else { return }
        PHPhotoLibrary.shared().register(self)
        observingLibrary = true
    }

    /// Called on a background queue. Hop to the main thread, then let a burst
    /// of changes settle into one sync.
    nonisolated func photoLibraryDidChange(_ changeInstance: PHChange) {
        performSelector(onMainThread: #selector(libraryChanged), with: nil, waitUntilDone: false)
    }

    @objc private func libraryChanged() {
        NSObject.cancelPreviousPerformRequests(withTarget: self, selector: #selector(syncNow(_:)), object: nil)
        perform(#selector(syncNow(_:)), with: nil, afterDelay: 5)
    }

    private func sync() {
        // Access may have been granted in System Settings since launch.
        startObservingIfAuthorized()
        syncing = true
        if AlbumExporter.isAuthorized(), albumIdentifier != nil { statusText = "Syncing…" }
        exporter.sync(albumIdentifier: albumIdentifier) { [weak self] outcome in
            guard let self else { return }
            self.syncing = false
            self.statusText = self.describe(outcome)
        }
    }

    private func describe(_ outcome: AlbumExporter.Outcome) -> String {
        let title = albumIdentifier.flatMap { AlbumExporter.album(withIdentifier: $0)?.localizedTitle } ?? "Album"
        switch outcome {
        case .synced(let count):
            let capped = count >= PhotosBridge.maxPhotos ? " (newest \(PhotosBridge.maxPhotos))" : ""
            return "\(title): \(count) photo\(count == 1 ? "" : "s") ready\(capped). In Screen Saver Options, choose this folder once: Pictures › Pickleball Photos."
        case .noAccess: return "Photos access needed"
        case .noAlbum: return "Choose an album below"
        case .albumMissing: return "The chosen album was deleted. Choose another."
        case .empty: return "\(title) has no photos"
        case .folderAccessDenied: return "Can't write to Pictures › Pickleball Photos. Check its permissions in Finder."
        case .writeFailed(let message): return "Couldn't save photos: \(message)"
        }
    }

    // MARK: Menu

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let status = NSMenuItem(title: statusText, action: nil, keyEquivalent: "")
        status.isEnabled = false
        menu.addItem(status)
        menu.addItem(.separator())
        addPermissionItems(to: menu)
        menu.addItem(.separator())

        if AlbumExporter.isAuthorized() {
            let albumItem = NSMenuItem(title: "Choose Album", action: nil, keyEquivalent: "")
            let albums = NSMenu()
            for album in AlbumExporter.albums() {
                let item = NSMenuItem(title: album.title, action: #selector(chooseAlbum(_:)), keyEquivalent: "")
                item.target = self
                item.representedObject = album.identifier
                item.state = album.identifier == albumIdentifier ? .on : .off
                albums.addItem(item)
            }
            if albums.items.isEmpty {
                let none = NSMenuItem(title: "No albums found", action: nil, keyEquivalent: "")
                none.isEnabled = false
                albums.addItem(none)
            }
            albumItem.submenu = albums
            menu.addItem(albumItem)
            let syncItem = NSMenuItem(title: syncing ? "Syncing…" : "Sync Now",
                                      action: syncing ? nil : #selector(syncNow(_:)), keyEquivalent: "")
            syncItem.target = self
            menu.addItem(syncItem)
        }
        let showFolder = NSMenuItem(title: "Show Folder in Finder", action: #selector(showFolder(_:)), keyEquivalent: "")
        showFolder.target = self
        menu.addItem(showFolder)

        menu.addItem(.separator())
        let login = NSMenuItem(title: "Open at Login", action: #selector(toggleLoginItem(_:)), keyEquivalent: "")
        login.target = self
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(login)
        let settings = NSMenuItem(title: "Open Screen Saver Settings…", action: #selector(openScreenSaverSettings(_:)), keyEquivalent: "")
        settings.target = self
        menu.addItem(settings)
        menu.addItem(.separator())
        let quit = NSMenuItem(title: "Quit \(PhotosBridge.helperAppName)", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menu.addItem(quit)
    }

    /// The helper's two permissions, each with its state or the action that
    /// grants it. It exports to ~/Pictures, which needs no other grant.
    private func addPermissionItems(to menu: NSMenu) {
        menu.addItem(.sectionHeader(title: "Permissions"))

        let photos: NSMenuItem
        switch PHPhotoLibrary.authorizationStatus(for: .readWrite) {
        case .authorized:
            photos = NSMenuItem(title: "Photos", action: nil, keyEquivalent: "")
            photos.state = .on
        case .limited:
            // Only the photos picked in Photos are visible; change it in Settings.
            photos = NSMenuItem(title: "Photos (selected photos only)…",
                                action: #selector(openPhotosPrivacy(_:)), keyEquivalent: "")
            photos.state = .on
        default:
            photos = NSMenuItem(title: "Grant Photos Access…", action: #selector(grantAccess(_:)), keyEquivalent: "")
        }
        photos.target = self
        menu.addItem(photos)

        let place: NSMenuItem
        switch location.status {
        case .notDetermined, .denied, .restricted:
            place = NSMenuItem(title: "Grant Location Access…", action: #selector(grantLocation(_:)), keyEquivalent: "")
        default:
            place = NSMenuItem(title: "Location", action: nil, keyEquivalent: "")
            place.state = .on
        }
        place.target = self
        menu.addItem(place)

        let city = NSMenuItem(title: locationText, action: nil, keyEquivalent: "")
        city.isEnabled = false
        menu.addItem(city)
    }

    /// What the screensaver's weather and tournament cards are told.
    private var locationText: String {
        if let place = location.place, location.isAuthorized {
            return "Weather and tournaments: \(place.displayName)"
        }
        if !location.isAuthorized {
            return "Location sets the weather and tournament city"
        }
        return location.failed ? "Couldn't find this Mac's location yet" : "Finding this Mac's city…"
    }

    @objc private func grantLocation(_ sender: Any?) {
        if location.status == .notDetermined {
            location.requestAccessIfNeeded()
        } else {
            // Once denied, macOS won't ask again; the user turns it on in Settings.
            NSWorkspace.shared.open(Self.locationPrivacyURL)
        }
    }

    @objc private func showFolder(_ sender: Any?) {
        let folder = PhotosBridge.exportDirectory()
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        NSWorkspace.shared.activateFileViewerSelecting([folder])
    }

    @objc private func openPhotosPrivacy(_ sender: Any?) {
        NSWorkspace.shared.open(Self.photosPrivacyURL)
    }

    @objc private func chooseAlbum(_ sender: NSMenuItem) {
        guard let identifier = sender.representedObject as? String else { return }
        albumIdentifier = identifier
        sync()
    }

    @objc private func syncNow(_ sender: Any?) {
        sync()
    }

    @objc private func grantAccess(_ sender: Any?) {
        if PHPhotoLibrary.authorizationStatus(for: .readWrite) == .notDetermined {
            requestAccess()
        } else {
            // Once denied, macOS won't ask again; the user turns it on in Settings.
            NSWorkspace.shared.open(Self.photosPrivacyURL)
        }
    }

    @objc private func openScreenSaverSettings(_ sender: Any?) {
        NSWorkspace.shared.open(Self.screenSaverSettingsURL)
    }

    // MARK: Login item

    /// Opens at login from the first launch on. The rename to Pickleball
    /// Screensaver Helper moved the app, so register again from the new path
    /// unless Open at Login was turned off here.
    private func configureLoginItem() {
        let path = Bundle.main.bundlePath
        let firstLaunch = !defaults.bool(forKey: Keys.configuredLoginItem)
        let moved = defaults.string(forKey: Keys.loginItemPath) != path
        let wanted = defaults.object(forKey: Keys.loginItemWanted) as? Bool ?? true
        defaults.set(true, forKey: Keys.configuredLoginItem)
        defaults.set(path, forKey: Keys.loginItemPath)
        guard firstLaunch || (moved && wanted), SMAppService.mainApp.status != .enabled else { return }
        try? SMAppService.mainApp.register()
    }

    @objc private func toggleLoginItem(_ sender: Any?) {
        let service = SMAppService.mainApp
        do {
            if service.status == .enabled {
                try service.unregister()
                defaults.set(false, forKey: Keys.loginItemWanted)
            } else {
                try service.register()
                defaults.set(true, forKey: Keys.loginItemWanted)
            }
        } catch {
            statusText = "Couldn't change Open at Login: \(error.localizedDescription)"
        }
    }
}
