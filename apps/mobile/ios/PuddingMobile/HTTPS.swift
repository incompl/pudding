import Foundation

/// Stations and their art can be given as plain http, which App Transport
/// Security allows (Info.plist). Every fetch of an http URL tries the same
/// address over https first and uses http only when that fails, so each
/// station gets the most security its server offers. Nothing is remembered
/// between plays: a station that adds https later gets it on its next play.
///
/// StreamLoader does the same for live streams, on its own connection.
enum HTTPS {
    /// How long the https attempt gets before falling back. A server with
    /// nothing on port 443 refuses at once; this covers one that drops the
    /// connection silently.
    static let timeout: TimeInterval = 5

    /// How long the main fetch (the http fallback, or a URL that was https to
    /// begin with) may go without a byte, rather than URLSession's 60s default.
    /// A playlist or image host that silent is down; better to show the error
    /// than "Connecting…" for a minute. A slow download that keeps arriving
    /// isn't cut off.
    static let fetchTimeout: TimeInterval = 10

    /// The https form of an http URL, or nil when there's none worth trying.
    /// An explicit port other than 80 is kept as http: it's nearly always an
    /// Icecast or SHOUTcast server, which speaks plain http on that port and
    /// may sit on a TLS hello until the timeout rather than refuse it. And the
    /// same path on port 443 could be a different server altogether.
    static func upgrade(_ url: URL) -> URL? {
        guard url.scheme?.lowercased() == "http" else { return nil }
        guard url.port == nil || url.port == 80 else { return nil }
        var parts = URLComponents(url: url, resolvingAgainstBaseURL: false)
        parts?.scheme = "https"
        parts?.port = nil
        return parts?.url
    }

    /// True when an answer to the https attempt is one to keep. A web page
    /// means the https side is a website, not the station.
    static func accepts(_ response: URLResponse) -> Bool {
        guard let http = response as? HTTPURLResponse else { return true }
        return (200..<300).contains(http.statusCode) && http.mimeType?.lowercased() != "text/html"
    }

    /// Fetches `url`, trying its https form first. Returns the URL that
    /// answered along with the body.
    static func data(from url: URL) async throws -> (Data, URL) {
        if let secure = upgrade(url) {
            var request = URLRequest(url: secure)
            request.timeoutInterval = timeout
            do {
                let (data, response) = try await URLSession.shared.data(for: request)
                if accepts(response) { return (data, secure) }
            } catch {
                try Task.checkCancellation()
            }
        }
        var request = URLRequest(url: url)
        request.timeoutInterval = fetchTimeout
        let (data, _) = try await URLSession.shared.data(for: request)
        return (data, url)
    }
}
