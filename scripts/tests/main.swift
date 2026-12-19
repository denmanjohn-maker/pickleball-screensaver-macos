import AppKit
import ImageIO

var failures: [String] = []
func check(_ condition: @autoclosure () -> Bool, _ message: String) {
    if !condition(), failures.count < 30 { failures.append(message) }
}

struct RunResult {
    var fingerprint: [String] = []
    var shots = 0
    var serves = 0
    var kitchenGroundstrokes = 0
    var dinks = 0
    var maxDinkMPH: CGFloat = 0
    var endings: [String: Int] = [:]
    var lengths: [Int] = []
    var types: [ShotType: Int] = [:]
}

func run(
    format: GameFormat, seed: UInt64, fps: Int = 60, seconds: Int = 3600,
    configure: (RallyEngine) -> Void = { _ in }
) -> RunResult {
    let engine = RallyEngine()
    engine.setFormat(format)
    configure(engine)
    engine.reseed(seed)
    var result = RunResult()
    var lastID = 0
    var previousServe: ShotContact?
    var activeContact: ShotContact?
    var flightBounces = 0
    engine.statsSink = { line in
        result.fingerprint.append(line)
        if line.hasPrefix("rally ") {
            let fields = Dictionary(
                uniqueKeysWithValues: line.split(separator: " ").dropFirst().map {
                    let pair = $0.split(separator: "=", maxSplits: 1)
                    return (String(pair[0]), String(pair[1]))
                })
            result.endings[fields["ending"]!, default: 0] += 1
            result.lengths.append(Int(fields["shots"]!)!)
            if let expected = engine.lastContact?.intendedEnding, expected != .winner {
                check(
                    fields["ending"] == expected.rawValue, "Scripted \(expected.rawValue) became \(fields["ending"]!)")
            }
        }
    }
    for _ in 0..<(seconds * fps) {
        engine.step(dt: 1 / CGFloat(fps))
        check(
            engine.ball.x.isFinite && engine.ball.y.isFinite && engine.ball.z.isFinite,
            "Non-finite ball state")
        for player in engine.players where player.volleyRecovery > 0 {
            check(!Court.feetInKitchen(player.z), "Volley momentum entered kitchen")
        }
        var eventsSeen = 0
        for event in engine.frameEvents {
            if case .bounce(let point) = event {
                check(point.y == 0, "Floor bounce not on floor")
                if flightBounces == 0, let contact = activeContact {
                    check(
                        abs(point.x - contact.landing.x) < 1e-6 && abs(point.z - contact.landing.z) < 1e-6,
                        "Bounce event not at exact predicted landing")
                }
                flightBounces += 1
                continue
            }
            guard case .contact(let contact) = event else { continue }
            eventsSeen += 1
            activeContact = contact
            flightBounces = 0
            result.shots += 1
            result.types[contact.type, default: 0] += 1
            let player = contact.player
            let label = "\(format.rawValue) seed=\(seed) shot=\(contact.number)"
            check(abs(engine.paddleWx(player) - contact.ball.x) < 1e-9, "Lateral contact gap: \(label)")
            check(abs(player.faceY - contact.ball.y) < 1e-9, "Vertical contact gap: \(label)")
            check(abs(player.z + player.faceDZ - contact.ball.z) < 1e-9, "Depth contact gap: \(label)")
            check(player.swingAngle == 0, "Impact not synchronized with swing: \(label)")
            if contact.number == 1 {
                result.serves += 1
                check(
                    player.facing > 0 ? player.z < -0.01 : player.z > 1.01,
                    "Server inside baseline: \(label)")
                let rightSign: CGFloat = player.facing > 0 ? -1 : 1
                check(
                    player.x * rightSign * (player.court == 0 ? 1 : -1) > 0,
                    "Server outside assigned service court: \(label)")
                if format == .singles {
                    check(player.court == contact.servingScore % 2, "Wrong singles service parity: \(label)")
                } else if let previous = previousServe {
                    if previous.player.facing != player.facing {
                        check(player.court == 0 && engine.serverNumber == 1, "Side-out did not start on right")
                    } else if contact.servingScore == previous.servingScore + 1 {
                        check(contact.playerIndex == previous.playerIndex, "Server changed after scoring")
                        check(player.court != previous.player.court, "Serving pair did not swap courts")
                    } else if contact.servingScore == previous.servingScore {
                        check(
                            contact.playerIndex != previous.playerIndex && engine.serverNumber == 2,
                            "Second server did not take over")
                    }
                } else {
                    check(player.court == 0 && engine.serverNumber == 2, "Invalid 0-0-2 opener")
                }
                if contact.intendedEnding == nil {
                    check(contact.landing.x * contact.ball.x < 0, "Serve not diagonal")
                    check(
                        player.facing > 0
                            ? contact.landing.z > Court.kitchenFarZ : contact.landing.z < Court.kitchenNearZ,
                        "Serve landed in kitchen")
                }
                previousServe = contact
            } else {
                check(
                    player.swingReach <= (player.stance == player.facing * player.hand ? 0.24 : 0.20) + 1e-9,
                    "Contact outside physical arm reach: \(label)")
                if contact.number <= 3 { check(contact.receivedBounces == 1, "Two-bounce rule violated: \(label)") }
                if contact.receivedBounces == 0 {
                    check(player.kitchenEstablished && !Court.feetInKitchen(player.z), "Kitchen volley: \(label)")
                } else if Court.feetInKitchen(player.z) {
                    result.kitchenGroundstrokes += 1
                }
            }
            let mph = hypot(contact.velocity.x * Court.ftPerX, contact.velocity.z * Court.ftPerZ) / 1.4667
            if contact.type == .dink {
                result.dinks += 1
                result.maxDinkMPH = max(result.maxDinkMPH, mph)
                check(mph < 25, "Implausibly fast dink: \(mph) mph")
            }
        }
        check(engine.contactCount - lastID == eventsSeen, "Contact batch lost events")
        lastID = engine.contactCount
    }
    let mid = result.lengths.filter { (3...10).contains($0) }.count
    print(
        "\(format.rawValue) seed=\(seed) fps=\(fps): rallies=\(result.lengths.count) shots=\(result.shots) "
            + "3to10=\(mid) dinks=\(result.dinks) maxDinkMPH=\(String(format: "%.1f", result.maxDinkMPH)) "
            + "kitchenGroundstrokes=\(result.kitchenGroundstrokes) endings=\(result.endings)")
    check(result.shots > seconds / 4, "Simulation stalled")
    return result
}

if !CommandLine.arguments.contains("--camera-only") {
    var referenceResults: [GameFormat: RunResult] = [:]
    for format in [GameFormat.doubles, .singles] {
        for seed: UInt64 in [1, 42, 314159] {
            let reference = run(format: format, seed: seed)
            let rallyCount = Double(reference.lengths.count)
            let midFraction = Double(reference.lengths.filter { (3...10).contains($0) }.count) / rallyCount
            let errorFraction = 1 - Double(reference.endings["winner", default: 0]) / rallyCount
            check((0.50...0.80).contains(midFraction), "Rally-length distribution drifted")
            check((0.45...0.85).contains(errorFraction), "Error/winner mix drifted")
            if seed == 42 {
                referenceResults[format] = reference
                for fps in [144, 30, 20] {
                    let other = run(format: format, seed: seed, fps: fps)
                    check(other.fingerprint == reference.fingerprint, "Frame-rate-dependent simulation at \(fps) fps")
                }
            }
        }
    }

    let doubles = referenceResults[.doubles]!
    let singles = referenceResults[.singles]!
    check(
        Double(singles.dinks) / Double(singles.shots) < Double(doubles.dinks) / Double(doubles.shots) * 0.5,
        "Singles is not tactically distinct from doubles")
    check(doubles.kitchenGroundstrokes > 0 && singles.kitchenGroundstrokes > 0, "Kitchen groundstrokes disappeared")
    for result in [doubles, singles] {
        check(result.endings["long", default: 0] >= 10, "Long errors disappeared")
        check(result.endings["wide", default: 0] >= 10, "Wide errors disappeared")
        check(result.endings["net", default: 0] >= 10, "Net errors disappeared")
    }
    for format in [GameFormat.doubles, .singles] {
        let drive = run(format: format, seed: 7, seconds: 600) { $0.thirdDriveFrac = 1 }
        check(drive.types[.thirdDrop, default: 0] == 0, "Forced drive produced third-shot drop")
        let drop = run(format: format, seed: 7, seconds: 600) { $0.thirdDriveFrac = 0 }
        check(drop.types[.thirdDrive, default: 0] == 0, "Forced drop produced third-shot drive")
        let lob = run(format: format, seed: 7, seconds: 600) { $0.lobProb = 1 }
        check(lob.types[.lob, default: 0] > 0, "Forced lob produced no lobs")
        let hands = run(format: format, seed: 7, seconds: 600) { $0.speedupProbPerDink = 1 }
        check(hands.types[.speedup, default: 0] > 0, "Forced speed-up produced none")
        _ = run(format: format, seed: 7, seconds: 600) {
            $0.leftyProb = 1
            $0.runAroundProb = 0
            $0.endingErrorFrac = 0
        }
    }

    let casual = run(format: .doubles, seed: 77, seconds: 1800) { MatchProfile.casual.apply(to: $0) }
    let dinks = run(format: .doubles, seed: 77, seconds: 1800) { MatchProfile.dinkBattle.apply(to: $0) }
    let hands = run(format: .doubles, seed: 77, seconds: 1800) { MatchProfile.fastHands.apply(to: $0) }
    let power = run(format: .doubles, seed: 77, seconds: 1800) { MatchProfile.powerGame.apply(to: $0) }
    check(dinks.dinks > casual.dinks, "Dink Battle did not increase kitchen exchanges")
    check(hands.types[.speedup, default: 0] > casual.types[.speedup, default: 0],
          "Fast Hands did not increase speed-ups")
    check(power.types[.thirdDrive, default: 0] > power.types[.thirdDrop, default: 0],
          "Power Game did not favor third-shot drives")
    for profile in MatchProfile.allCases {
        check(!profile.title.isEmpty && !profile.summary.isEmpty, "\(profile) has incomplete UI copy")
    }

}

if !CommandLine.arguments.contains("--engine-only") {
    for size in [
        NSSize(width: 1280, height: 720), NSSize(width: 1440, height: 900),
        NSSize(width: 1080, height: 1920), NSSize(width: 3440, height: 1440),
        NSSize(width: 320, height: 180)
    ] {
        let view = PickleballScreensaverView(frame: NSRect(origin: .zero, size: size), isPreview: true)!
        view.courtMotion = .slow
        view.ambientEnabled = false
        for degree in 0..<360 {
            view.previewYaw = CGFloat(degree) * .pi / 180
            view.step(now: 90, dt: 0)
            for (x, z, y) in [
                (-1.0, 0.0, 0.0), (1.0, 0.0, 0.0),
                (-1.0, 1.0, 0.0), (1.0, 1.0, 0.0),
                (-1.0, 0.5, 0.32), (1.0, 0.5, 0.32)
            ] {
                let point = view.projectedPoint(Vec3(x: x, y: y, z: z))
                check(
                    view.sceneRect.insetBy(dx: -0.5, dy: -0.5).contains(point),
                    "Scene clipped at \(size) yaw=\(degree)")
            }
            let lob = view.projectedPoint(Vec3(x: 0, y: 2.0, z: 0.5))
            check(view.bounds.contains(lob), "Central lob clipped at \(size)")
            if degree == 0 || degree == 180 {
                check(
                    view.isBehindNet(Vec3(x: 0, y: 0.1, z: 0.8)) == (degree == 0),
                    "Far-side net occlusion did not reverse")
                check(
                    view.isBehindNet(Vec3(x: 0, y: 0.1, z: 0.2)) == (degree == 180),
                    "Near-side net occlusion did not reverse")
            }
        }
        let before = view.projectedPoint(Vec3(x: 1, y: 0, z: 1))
        view.setFrameSize(NSSize(width: size.width + 100, height: size.height + 100))
        let after = view.projectedPoint(Vec3(x: 1, y: 0, z: 1))
        check(before != after, "Projection cache ignored a mid-spin resize")
        view.previewYaw = nil
        view.courtMotion = .still
        view.step(now: 59, dt: 1.0 / 60)
        view.step(now: 60, dt: 1.0 / 60)
        check(view.courtYaw == 0, "No-spin preference ignored")
        var active = false
        view.simStats = { line in
            if line.hasPrefix("shot ") { active = true }
            if line.hasPrefix("rally ") { active = false }
        }
        for motion in CourtMotion.allCases {
            view.courtMotion = motion
            view.lobProb = 1
            view.reseed(7)
            for i in 0..<9000 {
                view.step(now: 55 + Double(i) / 30, dt: 1.0 / 30)
                let ball = view.ballPosition
                if active && ball.y > 0.3 && abs(ball.x) < 1 && (0...1).contains(ball.z) {
                    check(
                        view.bounds.contains(view.projectedPoint(ball)),
                        "Live lob clipped with \(motion.rawValue) motion at \(size)")
                }
            }
        }
    }

    _ = NSApplication.shared
    let controller = ConfigureSheetController()
    controller.refresh()
    let content = controller.window.contentView!
    content.layoutSubtreeIfNeeded()
    func popups(in view: NSView) -> [NSPopUpButton] {
        (view as? NSPopUpButton).map { [$0] } ?? view.subviews.flatMap { popups(in: $0) }
    }
    check(
        popups(in: content).contains {
            $0.itemTitles == ["Slow spin (12 seconds)", "Original spin (6 seconds)", "No spin"]
        },
        "Court-motion choices missing from Options")
    for popup in popups(in: content) {
        if let document = popup.enclosingScrollView?.documentView {
            check(document.bounds.contains(popup.convert(popup.bounds, to: document)),
                  "Options popup \(popup.itemTitles.first ?? "?") clipped in scroll document")
        } else {
            check(content.bounds.contains(popup.convert(popup.bounds, to: content)),
                  "Options popup \(popup.itemTitles.first ?? "?") clipped")
        }
    }

    // Photos albums come through the Pickleball Screensaver Helper. Without it the
    // source is not offered.
    let photosTitle = PictureSource.photos.title
    let savedHelperCheck = PhotosBridge.isHelperInstalled
    for installed in [false, true] {
        PhotosBridge.isHelperInstalled = { installed }
        check(PictureSource.available(helperInstalled: installed).contains(.photos) == installed,
              "Photos source availability with helper installed=\(installed)")
        controller.refresh()
        check(popups(in: content).contains { $0.itemTitles.contains(photosTitle) } == installed,
              "Options Photos source shown with helper installed=\(installed)")
    }
    PhotosBridge.isHelperInstalled = savedHelperCheck
    checkPhotosBridge()
    checkLocationBridge()
    checkMusicBridge()
    // Music comes through the helper too: no checkbox without it.
    for installed in [false, true] {
        PhotosBridge.isHelperInstalled = { installed }
        controller.refresh()
        let musicChecks = allSubviews(of: content).compactMap { $0 as? NSButton }
            .filter { $0.title == "Play music and show Now Playing" }
        check(musicChecks.count == 1 && musicChecks[0].isHidden == !installed,
              "Options music checkbox shown with helper installed=\(installed)")
    }
    PhotosBridge.isHelperInstalled = savedHelperCheck
}

func allSubviews(of view: NSView) -> [NSView] {
    view.subviews.flatMap { [$0] + allSubviews(of: $0) }
}

/// The helper's Now Playing hand-off: the wire format, what a forged
/// notification can't do, and how the saver pairs artwork with its track.
func checkMusicBridge() {
    let track = NowPlaying(state: .playing, title: "Third Shot Drop", artist: "The Kitchen Line",
                           album: "Dink Responsibly", duration: 215, position: 12.5,
                           artKey: MusicBridge.artKey(album: "Dink Responsibly", artist: "The Kitchen Line",
                                                      title: "Third Shot Drop"))
    check(track.encoded().flatMap(NowPlaying.decode) == track, "Now Playing round trip")
    check(track.artKey.count == 16 && MusicBridge.isValidKey(track.artKey), "Artwork key must be 16 hex digits")
    check(MusicBridge.artKey(album: "Dink Responsibly", artist: "The Kitchen Line", title: "Another") == track.artKey,
          "Tracks of one album share its artwork key")
    check(MusicBridge.artKey(album: "", artist: "A", title: "One") != MusicBridge.artKey(album: "", artist: "A", title: "Two"),
          "Tracks without an album get their own artwork keys")
    check(MusicBridge.clean("Dink|ing\n Days ") == "Dinking Days", "Separator and control characters are dropped")
    check(MusicBridge.clean(String(repeating: "x", count: 500)).count == MusicBridge.maxFieldLength,
          "Long titles are bounded")
    check(NowPlaying.decode("1|stopped||||0.0|0.0|")?.state == .stopped, "A stopped player needs no title")
    // Whatever Music reports must still encode once cleaned: a cut that lands
    // on a space, and the longest fields in a script of multi-byte characters.
    let cutAtSpace = MusicBridge.clean(String(repeating: "x", count: 119) + " tail")
    check(cutAtSpace.count == 119 && MusicBridge.clean(cutAtSpace) == cutAtSpace, "A cut after a space is trimmed")
    for filler in ["球", "👨‍👩‍👧‍👦"] {
        let long = MusicBridge.clean(String(repeating: filler, count: 300))
        check(!long.isEmpty && long.utf8.count <= MusicBridge.maxFieldBytes, "Fields are bounded in bytes")
        let wide = NowPlaying(state: .playing, title: long, artist: long, album: long,
                              duration: 215, position: 12.5, artKey: track.artKey)
        check(wide.encoded().flatMap(NowPlaying.decode) == wide, "The longest cleaned fields must encode")
    }
    var bad = track
    bad.title = "Third|Shot"
    check(bad.encoded() == nil, "A title holding the separator must not encode")
    for text in ["", "playing", "2|playing|T|A|B|215.0|12.5|", "1|playing||A|B|215.0|12.5|",
                 "1|dancing|T|A|B|215.0|12.5|", "1|playing|T|A|B|nan|12.5|", "1|playing|T|A|B|-1|12.5|",
                 "1|playing|T|A|B|215.0|1e9|", "1|playing|T|A|B|215.0|12.5|XYZ",
                 "1|playing|T\n|A|B|215.0|12.5|", "1|playing|T|A|B|215.0|12.5||extra",
                 "1|playing|" + String(repeating: "x", count: 121) + "|A|B|215.0|12.5|",
                 "1|playing|T|A|B|215.0|12.5|" + String(repeating: "a", count: 33),
                 "1|playing|T|A|" + String(repeating: "x", count: 3000) + "|215.0|12.5|"] {
        check(NowPlaying.decode(text) == nil, "Malformed Now Playing accepted: \(text.prefix(40))")
    }

    let jpeg = sampleJPEG()
    let artwork = MusicArtwork(key: track.artKey, jpeg: jpeg)
    check(artwork.encoded().flatMap(MusicArtwork.decode) == artwork, "Artwork round trip")
    check(MusicArtwork(key: "", jpeg: jpeg).encoded() == nil, "Artwork needs a key")
    check(MusicArtwork(key: track.artKey, jpeg: Data(count: MusicBridge.maxArtworkBytes)).encoded() == nil,
          "Oversized artwork must not encode")
    for text in ["", "1|abc|", "1||AAAA", "1|XYZ|AAAA", "2|abc|AAAA", "1|abc|not base64!",
                 "1|abc|" + String(repeating: "A", count: MusicBridge.maxArtworkBytes)] {
        check(MusicArtwork.decode(text) == nil, "Malformed artwork accepted: \(text.prefix(40))")
    }
    check(HelperMusicClient.decodeImage(Data([1, 2, 3])) == nil, "Bytes that aren't an image must not decode")
    guard let image = HelperMusicClient.decodeImage(jpeg) else {
        check(false, "Sample artwork must decode")
        return
    }

    let client = HelperMusicClient()
    client.apply(track, at: 100)
    check(client.snapshot?.art == nil && client.revision == 1, "A new track shows without artwork first")
    client.apply(artKey: "0123456789abcdef", image: image)
    check(client.snapshot?.art == nil && client.revision == 1, "Another album's artwork must not show")
    client.apply(artKey: track.artKey, image: image)
    check(client.snapshot?.art != nil && client.revision == 2, "The track's artwork shows when it arrives")
    var later = track
    later.position = 40
    client.apply(later, at: 130)
    check(client.revision == 2 && client.snapshot?.art != nil, "A new position alone must not redraw the card")
    check(abs((client.snapshot?.position(at: 140) ?? 0) - 50) < 0.001, "Position follows the clock while playing")
    check(client.snapshot?.position(at: 1_000) == 215, "Position stops at the track's end")
    var next = track
    next.title = "Kitchen Sink"
    next.artKey = "0123456789abcdef"
    client.apply(next, at: 150)
    check(client.snapshot?.art == nil && client.revision == 3, "A new album drops the old artwork")
    client.apply(track, at: 160)
    check(client.snapshot?.art != nil, "Artwork that arrived early is used when its track does")
    var paused = track
    paused.state = .paused
    client.apply(paused, at: 170)
    check(client.snapshot?.position(at: 500) == paused.position, "A paused track holds its position")
}

func sampleJPEG() -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 8, pixelsHigh: 8, bitsPerSample: 8,
                               samplesPerPixel: 3, hasAlpha: false, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    return rep.representation(using: .jpeg, properties: [:])!
}

func spinMainRunLoop(until done: () -> Bool, timeout: TimeInterval = 5) {
    let deadline = Date().addingTimeInterval(timeout)
    while !done() && Date() < deadline {
        RunLoop.main.run(until: Date().addingTimeInterval(0.01))
    }
}

/// The helper's Location Services hand-off: which place it sends, the wire
/// format, and how the saver's settings take it.
func checkLocationBridge() {
    let dallas = HelperLocation(name: "Dallas", region: "TX", latitude: 32.7767, longitude: -96.7970)
    // Irving, TX: inside 60 miles of Dallas, so the metro stands in for it.
    check(!HelperLocation.needsTown(latitude: 32.814, longitude: -96.9489), "A suburb needs no town name")
    check(HelperLocation.resolve(latitude: 32.814, longitude: -96.9489, town: nil, region: nil) == dallas,
          "A place near a tracked metro must resolve to that metro")
    // Boise, ID: far from every tracked metro, so the town itself, rounded.
    check(HelperLocation.needsTown(latitude: 43.6150, longitude: -116.2023), "A remote town needs its name")
    let boise = HelperLocation.resolve(latitude: 43.6150, longitude: -116.2023, town: "Bo|ise\n", region: "ID")
    check(boise == HelperLocation(name: "Boise", region: "ID", latitude: 43.6, longitude: -116.2),
          "A remote town must keep its name, cleaned, with rounded coordinates")
    check(HelperLocation.resolve(latitude: 43.6150, longitude: -116.2023, town: nil, region: nil) == nil,
          "A remote place without a town name must not resolve")

    check(dallas.encoded() == "1|Dallas|TX|32.7767|-96.7970", "Helper location wire format")
    check(dallas.encoded().flatMap(HelperLocation.decode) == dallas, "Helper location round trip")
    check(HelperLocation.decode("1|Boise||43.6|-116.2")?.displayName == "Boise", "Region may be empty")
    for bad in ["", "Dallas", "2|Dallas|TX|32.7767|-96.7970", "1||TX|32.7767|-96.7970",
                "1|Dallas|TX|132.7|-96.7", "1|Dallas|TX|32.7|-196.7", "1|Dallas|TX|0|0",
                "1|Dallas|TX|nan|-96.7", "1|Dallas|TX|32.7|", "1|Dal|las|TX|32.7|-96.7",
                "1|Dallas\n|TX|32.7|-96.7", "1|" + String(repeating: "x", count: 65) + "|TX|32.7|-96.7",
                "1|Dallas|TX|32.7|-96.7|" + String(repeating: "x", count: 300)] {
        check(HelperLocation.decode(bad) == nil, "Malformed helper location accepted: \(bad.prefix(40))")
    }
    check(HelperLocation(name: "Dal|las", region: "TX", latitude: 32, longitude: -96).encoded() == nil,
          "A name holding the separator must not encode")

    // Never set up: the helper's city turns both cards on.
    var weather = WeatherSettings()
    var tournaments = TournamentSettings()
    let first = weather.apply(helperLocation: dallas, tournaments: &tournaments)
    check(first && weather.enabled && tournaments.enabled && weather.locationFromHelper
          && weather.hasLocation && weather.locationName == "Dallas" && weather.latitude == 32.7767,
          "A first helper location must set the city and turn weather and tournaments on")
    // Turned off afterwards: stays off, and the same city changes nothing.
    weather.enabled = false
    tournaments.enabled = false
    let repeated = weather.apply(helperLocation: dallas, tournaments: &tournaments)
    check(!repeated && !weather.enabled && !tournaments.enabled, "A repeated helper location must change nothing")
    // The Mac moved: the city follows, the choices stay.
    let moved = boise.map { weather.apply(helperLocation: $0, tournaments: &tournaments) } ?? false
    check(moved && weather.locationName == "Boise" && !weather.enabled && !tournaments.enabled,
          "A new helper location must update the city without turning cards back on")
    // A city looked up in Options is the user's choice.
    var manual = WeatherSettings()
    manual.locationName = "Austin"
    manual.latitude = 30.2672
    manual.longitude = -97.7431
    var manualTournaments = TournamentSettings()
    let replaced = manual.apply(helperLocation: dallas, tournaments: &manualTournaments)
    check(!replaced && manual.locationName == "Austin" && !manual.enabled && !manualTournaments.enabled
          && !manual.locationFromHelper,
          "A looked-up city must not be replaced by the helper's")
}

func checkPhotosBridge() {
    let manifest = PhotosBridgeManifest(
        generation: 3, albumIdentifier: "album-id", albumTitle: "Beach",
        files: ["a.jpg", "../escape.jpg", ".hidden.jpg", "nested/b.jpg", "c.png", "b.jpg"],
        status: .ok, updatedAt: Date(timeIntervalSince1970: 1_800_000_000))
    let decoded = manifest.encoded().flatMap(PhotosBridgeManifest.decode)
    check(decoded?.files == ["a.jpg", "b.jpg"], "Manifest must keep only bare JPEG names")
    check(decoded?.albumTitle == "Beach" && decoded?.generation == 3 && decoded?.status == .ok,
          "Manifest round trip")
    var future = manifest
    future.version = PhotosBridgeManifest.currentVersion + 1
    check(future.encoded().flatMap(PhotosBridgeManifest.decode) == nil, "Unknown manifest version accepted")
    check(PhotosBridgeManifest.decode(Data("{\"version\":1}".utf8)) == nil, "Malformed manifest accepted")
    // Privacy denials surface as EPERM, wrapped by Foundation.
    let eperm = NSError(domain: NSPOSIXErrorDomain, code: Int(EPERM))
    check(PhotosBridge.isPermissionError(eperm), "EPERM must read as a permission error")
    check(PhotosBridge.isPermissionError(NSError(domain: NSCocoaErrorDomain, code: NSFileWriteUnknownError,
                                                 userInfo: [NSUnderlyingErrorKey: eperm])),
          "Wrapped EPERM must read as a permission error")
    check(PhotosBridge.isPermissionError(CocoaError(.fileWriteNoPermission)), "No-permission write error")
    check(!PhotosBridge.isPermissionError(NSError(domain: NSPOSIXErrorDomain, code: Int(ENOSPC))),
          "A full disk is not a permission error")
    check(PhotosBridge.exportDirectory(home: URL(fileURLWithPath: "/Users/x")).path
          == "/Users/x/Pictures/Pickleball Photos",
          "The helper must export to Pictures, which needs no extra permission")
    check(PhotosBridge.helperInstallPath == "/Applications/\(PhotosBridge.helperAppName).app"
          && PhotosBridge.helperInstallPaths.contains("/Applications/Pickleball Photos.app"),
          "The renamed helper must still be found under its old name")
    check(PhotosBridge.legacyBridgeDirectory(home: URL(fileURLWithPath: "/Users/x")).path
          == "/Users/x/Library/Containers/com.apple.ScreenSaver.Engine.legacyScreenSaver/Data/Library/Application Support/Pickleball Photos",
          "The pre-2.9 export must still be read from the screensaver host's container")

    let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent("pickleball-bridge-\(UUID().uuidString)", isDirectory: true)
    try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    func writeJPEG(_ name: String) {
        let ctx = CGContext(data: nil, width: 8, height: 8, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpaceCreateDeviceRGB(),
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: 8, height: 8))
        let url = directory.appendingPathComponent(name)
        let dest = CGImageDestinationCreateWithURL(url as CFURL, "public.jpeg" as CFString, 1, nil)!
        CGImageDestinationAddImage(dest, ctx.makeImage()!, nil)
        CGImageDestinationFinalize(dest)
    }
    writeJPEG("a.jpg")
    writeJPEG("stray.jpg")

    let folder = FolderPictureProvider(directory: directory, allowedFiles: ["a.jpg", "missing.jpg", "../a.jpg"])
    spinMainRunLoop(until: { folder.statusMessage.hasSuffix("ready.") || folder.sourceUnavailable })
    check(folder.statusMessage == "1 local image ready.", "Bridge folder must list only manifest files: \(folder.statusMessage)")
    folder.updateIfNeeded()
    spinMainRunLoop(until: { folder.ready != nil })
    check(folder.takeNext() != nil, "Bridge folder image did not decode")

    check(!PhotosBridge.isExportFolder(directory), "A folder without a manifest is not an export folder")

    let helper = HelperPictureProvider(directory: directory)
    helper.updateIfNeeded()
    check(helper.takeNext() == nil && !helper.sourceUnavailable, "Helper provider without a manifest must wait, not give up")
    var ready = manifest
    ready.files = ["a.jpg"]
    try? ready.encoded()?.write(to: directory.appendingPathComponent(PhotosBridge.manifestFileName))
    check(PhotosBridge.isExportFolder(directory), "A folder with a manifest is an export folder")
    // The Options folder choice is a security-scoped bookmark.
    if let bookmark = try? directory.bookmarkData(options: .withSecurityScope) {
        check(HelperPictureProvider.resolve(bookmark: bookmark)?.resolvingSymlinksInPath().path
              == directory.resolvingSymlinksInPath().path, "Photos folder bookmark must resolve to its folder")
        check(HelperPictureProvider(bookmark: bookmark) != nil, "Helper provider must open a bookmarked folder")
    } else {
        check(false, "Could not bookmark the Photos test folder")
    }
    check(HelperPictureProvider(bookmark: Data("not a bookmark".utf8)) == nil,
          "An unreadable Photos folder bookmark must fall back")
    let reloaded = HelperPictureProvider(directory: directory, pollInterval: 0)
    var image: CGImage?
    spinMainRunLoop(until: {
        reloaded.updateIfNeeded()
        image = reloaded.takeNext()
        return image != nil
    })
    check(image != nil, "Helper provider did not deliver an exported album image")
    check(!reloaded.takeClearRequest(), "Helper provider asked to clear a valid album")

    // The album is deleted in Photos: photos already shown must be dropped,
    // and the provider keeps polling so a newly chosen album can appear.
    var missing = ready
    missing.generation += 1
    missing.status = .albumMissing
    missing.files = []
    try? missing.encoded()?.write(to: directory.appendingPathComponent(PhotosBridge.manifestFileName))
    reloaded.updateIfNeeded()
    check(reloaded.takeClearRequest(), "Removed album photos were not cleared")
    check(!reloaded.takeClearRequest(), "Clear request must fire once")
    check(!reloaded.sourceUnavailable && reloaded.takeNext() == nil,
          "Helper provider must wait for a new album after one is removed")
}

if !failures.isEmpty {
    for failure in failures { fputs("FAIL: \(failure)\n", stderr) }
    exit(1)
}
print("All regression checks passed")
