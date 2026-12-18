import Foundation
import ScreenSaver

// MARK: - Settings

/// Persisted tournament-display choices. Tournaments are always centered on
/// the weather location (WeatherSettings) — there's no separate city picker.
struct TournamentSettings: Equatable {
    var enabled = false
    var windowMonths = 3   // 1 or 3

    private static let moduleName = "com.pickleball.screensaver"
    private static var defaults: ScreenSaverDefaults? {
        ScreenSaverDefaults(forModuleWithName: moduleName)
    }

    static func load() -> TournamentSettings {
        var s = TournamentSettings()
        guard let d = defaults else { return s }
        s.enabled = d.bool(forKey: "TournamentsEnabled")
        let months = d.integer(forKey: "TournamentsWindowMonths")
        if months == 1 || months == 3 { s.windowMonths = months }
        return s
    }

    func save() {
        guard let d = Self.defaults else { return }
        d.set(enabled, forKey: "TournamentsEnabled")
        d.set(windowMonths, forKey: "TournamentsWindowMonths")
        d.synchronize()
    }
}

// MARK: - Snapshot

struct TournamentSnapshot {
    struct Entry {
        var name: String
        var startDate: Date
        var endDate: Date?
        var isCanceled: Bool
    }

    var metroName: String
    var metroState: String
    var windowMonths: Int
    var entries: [Entry]
    var totalCount: Int
}

extension TournamentSnapshot {
    /// Sample events for the preview harness and the download page's
    /// screenshots (no network). Names are illustrative; dates count forward
    /// from `from`, as calendar days in UTC like the API's.
    static func previewSample(metro: TournamentMetro, from: Date) -> TournamentSnapshot {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!
        let today = utc.startOfDay(for: from)
        func day(_ offset: Int) -> Date { utc.date(byAdding: .day, value: offset, to: today) ?? today }
        let events: [(String, Int, Int)] = [
            ("Fall Classic Doubles", 9, 10),
            ("Metro Mixed Doubles Open", 16, 17),
            ("Indoor Championships", 23, 25),
            ("Harvest Smash Round Robin", 30, 30),
            ("Senior Games Qualifier", 37, 38),
            ("Holiday Shootout", 51, 52),
        ]
        let entries = events.map { event in
            Entry(name: event.0, startDate: day(event.1), endDate: event.2 > event.1 ? day(event.2) : nil,
                  isCanceled: false)
        }
        return TournamentSnapshot(metroName: metro.name, metroState: metro.state, windowMonths: 3,
                                  entries: entries, totalCount: entries.count)
    }
}

// Tournament API JSON — property names mirror the API's camelCase fields
private struct TournamentApiDto: Decodable {
    let name: String
    let startDate: String   // "yyyy-MM-dd"
    let endDate: String?
    let isCanceled: Bool
}

private struct TournamentsPage: Decodable {
    let items: [TournamentApiDto]
    let totalCount: Int
}

// MARK: - Provider

/// Fetches pickleballtournamentapi.com on demand from the animation loop.
/// Tournament schedules change slowly (the API re-scrapes every ~12h), so this
/// refreshes hourly (10-minute retry after a failure) and never blocks a frame.
final class TournamentProvider {
    let settings: TournamentSettings
    let weatherSettings: WeatherSettings
    private(set) var snapshot: TournamentSnapshot? { didSet { revision &+= 1 } }
    private(set) var unsupportedRegion: (metroName: String, metroState: String, distanceMiles: Double)? {
        didSet { revision &+= 1 }
    }
    /// Bumped whenever the card's content changes, so the view can cache it.
    private(set) var revision = 0
    private var nextFetch: TimeInterval = 0
    private var inFlight = false

    private static let dateFmt: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.dateFormat = "yyyy-MM-dd"
        f.timeZone = TimeZone(identifier: "UTC")
        return f
    }()

    init(settings: TournamentSettings, weatherSettings: WeatherSettings) {
        self.settings = settings
        self.weatherSettings = weatherSettings
    }

    /// A provider that never fetches and always shows `snapshot` (preview harness).
    init(settings: TournamentSettings, weatherSettings: WeatherSettings, fixedSnapshot: TournamentSnapshot) {
        self.settings = settings
        self.weatherSettings = weatherSettings
        self.snapshot = fixedSnapshot
        self.nextFetch = .infinity
    }

    func updateIfNeeded() {
        guard settings.enabled, weatherSettings.hasLocation, !inFlight else { return }
        let now = Date().timeIntervalSinceReferenceDate
        guard now >= nextFetch else { return }
        guard let (metro, distance) = TournamentMetros.nearest(toLatitude: weatherSettings.latitude,
                                                                longitude: weatherSettings.longitude) else { return }
        guard distance <= TournamentMetros.maxDistanceMiles else {
            unsupportedRegion = (metro.name, metro.state, distance)
            snapshot = nil
            nextFetch = now + 1800
            return
        }
        unsupportedRegion = nil
        inFlight = true

        var comps = URLComponents(string: "https://pickleballtournamentapi.com/api/tournaments")!
        comps.queryItems = [
            URLQueryItem(name: "city", value: metro.name),
            URLQueryItem(name: "window", value: settings.windowMonths == 1 ? "1m" : "3m"),
            URLQueryItem(name: "pageSize", value: "20"),
        ]
        guard let url = comps.url else { inFlight = false; return }

        URLSession.shared.dataTask(with: url) { [weak self] data, _, _ in
            DispatchQueue.main.async {
                guard let self else { return }
                self.inFlight = false
                let now = Date().timeIntervalSinceReferenceDate
                guard let data, let page = try? JSONDecoder().decode(TournamentsPage.self, from: data) else {
                    self.nextFetch = now + 600
                    return
                }
                let entries = page.items.compactMap { item -> TournamentSnapshot.Entry? in
                    guard let start = Self.dateFmt.date(from: item.startDate) else { return nil }
                    let end = item.endDate.flatMap { Self.dateFmt.date(from: $0) }
                    return TournamentSnapshot.Entry(name: item.name, startDate: start, endDate: end,
                                                     isCanceled: item.isCanceled)
                }
                self.snapshot = TournamentSnapshot(metroName: metro.name, metroState: metro.state,
                                                   windowMonths: self.settings.windowMonths,
                                                   entries: entries, totalCount: page.totalCount)
                self.nextFetch = now + 3600
            }
        }.resume()
    }
}
