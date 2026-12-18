import Foundation

/// Shared between the screensaver and the Pickleball Screensaver Helper
/// (compiled into both; Foundation only).
///
/// The saver runs inside Apple's sandboxed `legacyScreenSaver` host, which has
/// no Location Services usage string, so it can never be granted location
/// access. The helper can. It resolves the Mac's location to a place for the
/// weather and tournament cards and hands it over as a distributed
/// notification: the saver posts `requestNotification` (no userInfo, the only
/// form a sandboxed process may post) and the helper answers with
/// `updateNotification`, the encoded place in the notification's `object`.
/// The saver saves what it receives, so the cards keep working while the
/// helper isn't running.

// MARK: - Supported metro regions

/// The tournament API only tracks events within 100 miles of a fixed set of
/// metro areas — it has no raw lat/long search, and its city list endpoint
/// doesn't publish coordinates. This mirrors that API's seeded metro list
/// (name, state, lat/long) so the weather location can be matched to the
/// nearest tracked metro on-device.
struct TournamentMetro {
    var name: String
    var state: String
    var latitude: Double
    var longitude: Double
}

enum TournamentMetros {
    static let all: [TournamentMetro] = [
        TournamentMetro(name: "New York", state: "NY", latitude: 40.7128, longitude: -74.0060),
        TournamentMetro(name: "Los Angeles", state: "CA", latitude: 34.0522, longitude: -118.2437),
        TournamentMetro(name: "Chicago", state: "IL", latitude: 41.8781, longitude: -87.6298),
        TournamentMetro(name: "Dallas", state: "TX", latitude: 32.7767, longitude: -96.7970),
        TournamentMetro(name: "Houston", state: "TX", latitude: 29.7604, longitude: -95.3698),
        TournamentMetro(name: "Washington", state: "DC", latitude: 38.9072, longitude: -77.0369),
        TournamentMetro(name: "Philadelphia", state: "PA", latitude: 39.9526, longitude: -75.1652),
        TournamentMetro(name: "Atlanta", state: "GA", latitude: 33.7490, longitude: -84.3880),
        TournamentMetro(name: "Miami", state: "FL", latitude: 25.7617, longitude: -80.1918),
        TournamentMetro(name: "Phoenix", state: "AZ", latitude: 33.4484, longitude: -112.0740),
        TournamentMetro(name: "Boston", state: "MA", latitude: 42.3601, longitude: -71.0589),
        TournamentMetro(name: "San Francisco", state: "CA", latitude: 37.7749, longitude: -122.4194),
        TournamentMetro(name: "Riverside", state: "CA", latitude: 33.9806, longitude: -117.3755),
        TournamentMetro(name: "Detroit", state: "MI", latitude: 42.3314, longitude: -83.0458),
        TournamentMetro(name: "Seattle", state: "WA", latitude: 47.6062, longitude: -122.3321),
        TournamentMetro(name: "Minneapolis", state: "MN", latitude: 44.9778, longitude: -93.2650),
        TournamentMetro(name: "San Diego", state: "CA", latitude: 32.7157, longitude: -117.1611),
        TournamentMetro(name: "Tampa", state: "FL", latitude: 27.9506, longitude: -82.4572),
        TournamentMetro(name: "Denver", state: "CO", latitude: 39.7392, longitude: -104.9903),
        TournamentMetro(name: "Baltimore", state: "MD", latitude: 39.2904, longitude: -76.6122),
        TournamentMetro(name: "St. Louis", state: "MO", latitude: 38.6270, longitude: -90.1994),
        TournamentMetro(name: "Orlando", state: "FL", latitude: 28.5383, longitude: -81.3792),
        TournamentMetro(name: "Charlotte", state: "NC", latitude: 35.2271, longitude: -80.8431),
        TournamentMetro(name: "San Antonio", state: "TX", latitude: 29.4241, longitude: -98.4936),
        TournamentMetro(name: "Portland", state: "OR", latitude: 45.5152, longitude: -122.6784),
    ]

    /// Beyond this, a place isn't close enough to any tracked metro for
    /// "tournaments near you" to be a meaningful claim.
    static let maxDistanceMiles = 60.0

    /// Straight-line miles between two coordinates — good enough for picking a nearby metro.
    private static func distanceMiles(_ lat1: Double, _ lon1: Double, _ lat2: Double, _ lon2: Double) -> Double {
        let r = 3958.8
        let dLat = (lat2 - lat1) * .pi / 180
        let dLon = (lon2 - lon1) * .pi / 180
        let a = sin(dLat / 2) * sin(dLat / 2)
            + cos(lat1 * .pi / 180) * cos(lat2 * .pi / 180) * sin(dLon / 2) * sin(dLon / 2)
        return r * 2 * atan2(sqrt(a), sqrt(1 - a))
    }

    /// The closest tracked metro to a point, and how far away it is.
    static func nearest(toLatitude lat: Double, longitude lon: Double) -> (metro: TournamentMetro, distanceMiles: Double)? {
        all.map { ($0, distanceMiles(lat, lon, $0.latitude, $0.longitude)) }
           .min { $0.1 < $1.1 }
    }
}

// MARK: - Helper location

/// The place the helper hands to the saver: a tracked metro when the Mac is
/// within `TournamentMetros.maxDistanceMiles` of one, so weather and
/// tournaments share a city and the Mac's own coordinates stay in the helper;
/// otherwise the Mac's town, with coordinates rounded to a tenth of a degree.
struct HelperLocation: Equatable {
    var name: String
    var region: String
    var latitude: Double
    var longitude: Double

    static let requestNotification = "com.pickleball.screensaver.location.request"
    static let updateNotification = "com.pickleball.screensaver.location.update"

    private static let version = "1"
    private static let separator: Character = "|"
    private static let maxNameLength = 64

    var displayName: String { region.isEmpty ? name : "\(name), \(region)" }

    static func resolve(latitude: Double, longitude: Double, town: String?, region: String?) -> HelperLocation? {
        if let (metro, distance) = TournamentMetros.nearest(toLatitude: latitude, longitude: longitude),
           distance <= TournamentMetros.maxDistanceMiles {
            return HelperLocation(name: metro.name, region: metro.state,
                                  latitude: metro.latitude, longitude: metro.longitude)
        }
        let town = clean(town ?? "")
        guard !town.isEmpty else { return nil }
        let place = HelperLocation(name: town, region: clean(region ?? ""),
                                   latitude: (latitude * 10).rounded() / 10,
                                   longitude: (longitude * 10).rounded() / 10)
        return place.isValid ? place : nil
    }

    /// Whether a fix is far enough from every tracked metro that `resolve`
    /// needs the town's name.
    static func needsTown(latitude: Double, longitude: Double) -> Bool {
        guard let (_, distance) = TournamentMetros.nearest(toLatitude: latitude, longitude: longitude) else {
            return true
        }
        return distance > TournamentMetros.maxDistanceMiles
    }

    /// Drops the separator and control characters and bounds the length.
    private static func clean(_ text: String) -> String {
        var scalars = String.UnicodeScalarView()
        for scalar in text.unicodeScalars
        where scalar != "|" && !CharacterSet.controlCharacters.contains(scalar) {
            scalars.append(scalar)
        }
        return String(String(scalars).trimmingCharacters(in: .whitespaces).prefix(maxNameLength))
    }

    private var isValid: Bool {
        guard !name.isEmpty, name.count <= Self.maxNameLength, region.count <= Self.maxNameLength,
              name == Self.clean(name), region == Self.clean(region),
              latitude.isFinite, longitude.isFinite,
              (-90...90).contains(latitude), (-180...180).contains(longitude),
              latitude != 0 || longitude != 0 else { return false }
        return true
    }

    /// "1|Dallas|TX|32.7767|-96.7970", or nil for a place that wouldn't decode.
    func encoded() -> String? {
        guard isValid else { return nil }
        let posix = Locale(identifier: "en_US_POSIX")
        return [Self.version, name, region,
                String(format: "%.4f", locale: posix, latitude),
                String(format: "%.4f", locale: posix, longitude)]
            .joined(separator: String(Self.separator))
    }

    /// Any local process can post the notification, so accept only a
    /// well-formed place. The worst a forged one can do is show another city.
    static func decode(_ text: String) -> HelperLocation? {
        guard text.utf8.count <= 256 else { return nil }
        let parts = text.split(separator: separator, omittingEmptySubsequences: false).map(String.init)
        guard parts.count == 5, parts[0] == version,
              let latitude = Double(parts[3]), let longitude = Double(parts[4]) else { return nil }
        let place = HelperLocation(name: parts[1], region: parts[2], latitude: latitude, longitude: longitude)
        return place.isValid ? place : nil
    }
}
