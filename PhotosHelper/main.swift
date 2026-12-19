import AppKit

// Pickleball Screensaver Helper: a menu bar app that does what the sandboxed
// screensaver can't be granted. It exports a Photos album for Picture Reveal
// (PhotosBridge.swift), finds the Mac's city for the weather and
// tournament cards (LocationBridge.swift), and plays a Music playlist while
// the screensaver runs (MusicBridge.swift).
let app = NSApplication.shared
let delegate = HelperAppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
