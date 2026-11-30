import Foundation

/// One-shot fetches of station playlists and art.
enum Fetch {
    /// How long a fetch may go without a byte, rather than URLSession's 60s
    /// default. A playlist or image host that silent is down; better to show
    /// the error than "Connecting…" for a minute. A slow download that keeps
    /// arriving isn't cut off.
    static let timeout: TimeInterval = 10

    static func data(from url: URL) async throws -> Data {
        var request = URLRequest(url: url)
        request.timeoutInterval = timeout
        let (data, _) = try await URLSession.shared.data(for: request)
        return data
    }
}
