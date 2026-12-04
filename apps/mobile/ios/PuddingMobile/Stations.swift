import Foundation

/// A radio station. Field names match desktop's `Stream` (src/types.ts).
struct Station: Codable, Equatable {
    var name: String
    var url: String
    var image: String?

    /// Whether `other` is this station: stations are known by name and URL,
    /// so a new image (which `==` would count) doesn't make a different one.
    func isSame(as other: Station?) -> Bool {
        guard let other else { return false }
        return name == other.name && url == other.url
    }
}

/// The station list, kept as an app setting (UserDefaults). The first read on a
/// fresh install seeds it from packages/lib/default-streams.m3u8, which the
/// "Bundle default stations" phase copies into the app.
enum Stations {
    static let key = "stations"
    /// Where undecodable data is kept (see `load`).
    static let unreadableKey = "stations.unreadable"

    /// `storage` is for tests, which keep away from the simulator's settings.
    static func load(from storage: UserDefaults = .standard) -> [Station] {
        #if DEBUG
        if let fixture = Fixture.current { return fixture.stations }
        #endif
        if let data = storage.data(forKey: key) {
            if let stations = try? JSONDecoder().decode([Station].self, from: data) {
                return stations
            }
            // Undecodable data (e.g. a future schema) is copied aside before
            // the first save replaces it, so a later build can still migrate it.
            storage.set(data, forKey: unreadableKey)
            return bundled()
        }
        let seeded = bundled()
        save(seeded, to: storage)
        return seeded
    }

    static func save(_ stations: [Station], to storage: UserDefaults = .standard) {
        #if DEBUG
        if Fixture.current != nil { return }
        #endif
        if let data = try? JSONEncoder().encode(stations) {
            storage.set(data, forKey: key)
        }
    }

    /// The last station played, for "Hey Siri, play Pudding" after the app
    /// was closed (MediaIntent.swift). Kept apart from the player, which
    /// starts with no station.
    static let lastPlayedKey = "lastPlayedStation"

    static func lastPlayed(from storage: UserDefaults = .standard) -> Station? {
        #if DEBUG
        if Fixture.current != nil { return nil }
        #endif
        return storage.data(forKey: lastPlayedKey)
            .flatMap { try? JSONDecoder().decode(Station.self, from: $0) }
    }

    static func setLastPlayed(_ station: Station, to storage: UserDefaults = .standard) {
        #if DEBUG
        if Fixture.current != nil { return }
        #endif
        if let data = try? JSONEncoder().encode(station) {
            storage.set(data, forKey: lastPlayedKey)
        }
    }

    static func bundled() -> [Station] {
        guard let url = Bundle.main.url(forResource: "default-streams", withExtension: "m3u8"),
              let text = try? String(contentsOf: url, encoding: .utf8)
        else { return [] }
        return parseM3U(text)
    }

    /// Extended M3U, read the way desktop's parse_m3u_stream_list reads it:
    /// each URL line is a station, optionally preceded by
    /// `#EXTINF:-1 tvg-logo="…",Name`. A line that isn't a URL or a comment
    /// drops the pending name. Only http(s) streams are kept (all this app
    /// plays), and only http(s) art (desktop's can be a file:// on that Mac).
    static func parseM3U(_ text: String) -> [Station] {
        var stations: [Station] = []
        var name: String?
        var image: String?
        for raw in text.split(whereSeparator: \.isNewline) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("#EXTINF:") {
                (name, image) = parseExtinf(String(line.dropFirst("#EXTINF:".count)))
            } else if line.isEmpty || line.hasPrefix("#") {
                continue
            } else if line.contains("://") {
                if let url = webURL(line) {
                    stations.append(Station(
                        name: name ?? fallbackName(url),
                        url: url,
                        image: image.flatMap(webURL)))
                }
                name = nil
                image = nil
            } else {
                name = nil
                image = nil
            }
        }
        return stations
    }

    /// The list as an extended M3U, in the shape desktop writes its
    /// streams.m3u8 (see extinf_line in src-tauri/src/lib.rs).
    static func exportM3U(_ stations: [Station]) -> String {
        var out = "#EXTM3U\n"
        for s in stations {
            // Desktop takes the name from after the first comma, quoted or
            // not, so a comma (or quote) in the art URL is percent-encoded.
            let art = s.image.map {
                " tvg-logo=\"" + $0
                    .replacingOccurrences(of: "\"", with: "%22")
                    .replacingOccurrences(of: ",", with: "%2C") + "\""
            } ?? ""
            let name = s.name.split(whereSeparator: \.isNewline).joined(separator: " ")
            out += "#EXTINF:-1\(art),\(name)\n\(s.url)\n"
        }
        return out
    }

    /// An unnamed stream's name: everything between `://` and the path,
    /// port included, so it matches desktop's m3u_fallback_name (and two
    /// ports on one host get different names).
    static func fallbackName(_ url: String) -> String {
        guard let r = url.range(of: "://") else { return url }
        let rest = url[r.upperBound...]
        let authority = rest.prefix { !"/?#".contains($0) }
        return authority.isEmpty ? url : String(authority)
    }

    /// The trimmed text when it's an http(s) URL with a host, else nil.
    static func webURL(_ text: String) -> String? {
        let s = text.trimmingCharacters(in: .whitespaces)
        guard let u = URL(string: s), let scheme = u.scheme?.lowercased(),
              scheme == "https" || scheme == "http", u.host() != nil
        else { return nil }
        return s
    }

    /// `-1 tvg-logo="…",Name` → (Name, logo). The name follows the first comma
    /// outside quotes, so a comma inside an attribute value doesn't split it.
    private static func parseExtinf(_ s: String) -> (String?, String?) {
        var inQuotes = false
        var split = s.endIndex
        for i in s.indices {
            if s[i] == "\"" { inQuotes.toggle() }
            if s[i] == "," && !inQuotes { split = i; break }
        }
        let attrs = s[..<split]
        let name = split < s.endIndex
            ? s[s.index(after: split)...].trimmingCharacters(in: .whitespaces)
            : ""
        var image: String?
        if let r = attrs.range(of: #"tvg-logo="([^"]*)""#, options: .regularExpression) {
            image = String(attrs[r].dropFirst("tvg-logo=\"".count).dropLast())
        }
        return (name.isEmpty ? nil : name, image?.isEmpty == true ? nil : image)
    }
}
