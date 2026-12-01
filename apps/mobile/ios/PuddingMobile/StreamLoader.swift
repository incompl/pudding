import AVFoundation
import UniformTypeIdentifiers

/// One station's stream, fetched over our own connection and fed to AVPlayer
/// through an AVAssetResourceLoader, so the song titles come from the same
/// download as the audio.
///
/// An Icecast or SHOUTcast server only puts titles in the stream when the
/// request asks for them with `Icy-MetaData: 1`, and AVPlayer never gets them
/// from its own connection: on iOS 26.5 neither AVPlayerItemMetadataOutput nor
/// timedMetadata saw a single title, even with the header forced on through the
/// asset's options. So AVPlayer is handed a `pudding-stream:` URL it can't open
/// itself, and every byte it reads comes through this delegate. The connection
/// asks for titles, the parser takes them out, and AVPlayer gets plain audio.
///
/// AVPlayer treats the stream as a file. It's told the file is huge and allows
/// byte ranges, then reads it front to back as the audio arrives. A small
/// window of recent audio is kept in case it rereads a little behind itself.
///
/// HLS isn't played through here: AVPlayer fetches the playlist and segments
/// itself (see `handles`).
final class StreamLoader: NSObject, AVAssetResourceLoaderDelegate, URLSessionDataDelegate,
    @unchecked Sendable
{
    private static let scheme = "pudding-stream"
    /// What AVPlayer is told the stream's length is: about two years at 128
    /// kbps. It never gets near the end.
    private static let length: Int64 = 1 << 40
    /// A server that sends nothing for this long is gone (desktop's
    /// icy::READ_TIMEOUT). URLSession's default is a minute.
    private static let idleTimeout: TimeInterval = 10

    private let url: URL
    /// Every field below is touched only on this queue: AVPlayer's loader calls
    /// and the connection's delegate calls both run on it.
    private let queue = DispatchQueue(label: "pudding.stream")
    private var session: URLSession?
    private var contentType: String?
    private var parser: IcyParser?
    private var window = AudioWindow()
    private var requests: [AVAssetResourceLoadingRequest] = []
    private var reconnect = Reconnect()
    /// Why the current attempt failed, when the server said so: its own
    /// rejection ends in a cancel, whose error says nothing.
    private var attemptError: Error?
    private var error: Error?
    private var cancelled = false
    private var last: String?
    private var onTitle: (@MainActor @Sendable (String) -> Void)?
    private var onFailure: (@MainActor @Sendable (String) -> Void)?
    /// For the log: which connection this is, and how much it has sent.
    private var attempt = 0
    private var received = 0

    init(url: URL) {
        self.url = url
    }

    /// True for a stream AVPlayer should be fed through a StreamLoader; false
    /// for HLS, which it fetches itself.
    static func handles(_ url: URL) -> Bool {
        url.pathExtension.lowercased() != "m3u8"
    }

    /// The asset to play. AVFoundation holds the delegate weakly, so the caller
    /// keeps this loader for as long as the asset plays.
    func asset() -> AVURLAsset {
        var parts = URLComponents(url: url, resolvingAgainstBaseURL: false)
        parts?.scheme = Self.scheme
        let asset = AVURLAsset(url: parts?.url ?? url)
        asset.resourceLoader.setDelegate(self, queue: queue)
        return asset
    }

    /// Connects, and calls `onTitle` with each new song title. Calls
    /// `onFailure` once if the stream can't be kept going: AVPlayer takes a
    /// failed read as a stall and waits forever, so it can't be relied on to
    /// report it.
    func start(
        onTitle: @escaping @MainActor @Sendable (String) -> Void,
        onFailure: @escaping @MainActor @Sendable (String) -> Void
    ) {
        queue.async {
            self.onTitle = onTitle
            self.onFailure = onFailure
            self.connect()
        }
    }

    func cancel() {
        queue.async {
            self.cancelled = true
            self.onTitle = nil
            self.onFailure = nil
            // The session holds its delegate strongly until invalidated.
            self.session?.invalidateAndCancel()
            self.session = nil
            for request in self.requests where !request.isFinished && !request.isCancelled {
                request.finishLoading(with: CancellationError())
            }
            self.requests = []
            self.window = AudioWindow()
        }
    }

    private func connect() {
        guard !cancelled else { return }
        parser = nil
        attemptError = nil
        attempt += 1
        received = 0
        Log.stream.info(
            "connect #\(self.attempt) \(self.url.absoluteString, privacy: .public) outage=\(self.outageDescription, privacy: .public)")
        var request = URLRequest(url: url)
        request.setValue("1", forHTTPHeaderField: "Icy-MetaData")
        let delegateQueue = OperationQueue()
        delegateQueue.underlyingQueue = queue
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = Self.idleTimeout
        let session = URLSession(
            configuration: configuration, delegate: self, delegateQueue: delegateQueue)
        self.session = session
        session.dataTask(with: request).resume()
    }

    // MARK: AVAssetResourceLoaderDelegate (on `queue`)

    func resourceLoader(
        _ resourceLoader: AVAssetResourceLoader,
        shouldWaitForLoadingOfRequestedResource loadingRequest: AVAssetResourceLoadingRequest
    ) -> Bool {
        guard !cancelled else { return false }
        requests.append(loadingRequest)
        serve()
        return true
    }

    func resourceLoader(
        _ resourceLoader: AVAssetResourceLoader,
        didCancel loadingRequest: AVAssetResourceLoadingRequest
    ) {
        requests.removeAll { $0 === loadingRequest }
    }

    /// Answers every waiting request as far as the audio so far allows.
    private func serve() {
        requests.removeAll { request in
            if request.isCancelled || request.isFinished { return true }
            if let info = request.contentInformationRequest {
                guard let contentType else { return failIfDone(request) }
                info.contentType = contentType
                info.contentLength = Self.length
                info.isByteRangeAccessSupported = true
            }
            guard let data = request.dataRequest else {
                request.finishLoading()
                return true
            }
            let end = data.requestsAllDataToEndOfResource
                ? Self.length
                : data.requestedOffset + Int64(data.requestedLength)
            let offset = data.currentOffset
            switch window.read(at: offset, upTo: end) {
            case .past(let zeros):
                data.respond(with: Data(count: zeros))
                request.finishLoading()
                return true
            case .behind:
                Log.stream.error("read at \(offset) is behind the window start \(self.window.start)")
                request.finishLoading(with: PlayError("The stream moved on"))
                return true
            case .bytes(let bytes):
                if !bytes.isEmpty { data.respond(with: bytes) }
            }
            if data.currentOffset >= end {
                request.finishLoading()
                return true
            }
            return failIfDone(request)
        }
    }

    /// Fails a request that can't be answered because playback gave up.
    private func failIfDone(_ request: AVAssetResourceLoadingRequest) -> Bool {
        guard let error else { return false }
        Log.stream.error("failing AVPlayer read: \(error.localizedDescription, privacy: .public)")
        request.finishLoading(with: error)
        return true
    }

    // MARK: URLSessionDataDelegate (on `queue`)

    func urlSession(
        _ session: URLSession, dataTask: URLSessionDataTask,
        didReceive response: URLResponse,
        completionHandler: @escaping (URLSession.ResponseDisposition) -> Void
    ) {
        let status = (response as? HTTPURLResponse)?.statusCode ?? -1
        Log.stream.info(
            "response #\(self.attempt) status=\(status) type=\(response.mimeType ?? "-", privacy: .public)")
        // An answer queued before the stream was cancelled.
        guard session === self.session, !cancelled else {
            completionHandler(.cancel)
            return
        }
        let http = response as? HTTPURLResponse
        if let status = http?.statusCode, !(200..<300).contains(status) {
            let rejection = PlayError("The station answered \(status)")
            // Mid-outage it's one more failed attempt (see didCompleteWithError).
            if reconnect.droppedAt == nil { fail(rejection) } else { attemptError = rejection }
            completionHandler(.cancel)
            return
        }
        if let value = http?.value(forHTTPHeaderField: "icy-metaint"),
           let metaint = Int(value.trimmingCharacters(in: .whitespaces)), metaint > 0 {
            parser = IcyParser(metaint: metaint)
        }
        // Kept from the first connection: AVPlayer has already been told.
        if contentType == nil {
            contentType = Self.contentType(response.mimeType)
        }
        completionHandler(.allow)
        serve()
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        guard session === self.session, !cancelled else { return }
        if received == 0 {
            Log.stream.info(
                "first data #\(self.attempt): \(data.count) bytes, outage=\(self.outageDescription, privacy: .public)")
        }
        received += data.count
        reconnect.connected()
        if var parser {
            let (sound, titles) = parser.feed(data)
            self.parser = parser
            window.append(sound)
            for title in titles where title != last {
                last = title
                if let onTitle {
                    Task { @MainActor in onTitle(title) }
                }
            }
        } else {
            window.append(data)
        }
        serve()
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        session.finishTasksAndInvalidate()
        let ns = error as NSError?
        Log.stream.info(
            "complete #\(self.attempt) after \(self.received) bytes: \(ns.map { "\($0.domain) \($0.code) \($0.localizedDescription)" } ?? "no error", privacy: .public) current=\(session === self.session) cancelled=\(self.cancelled) failed=\(self.error != nil)")
        guard session === self.session, !cancelled, self.error == nil else { return }
        self.session = nil
        // A live stream never ends on its own: the connection dropped. Fetch it
        // again and carry on where the audio left off; MP3 and AAC decoders
        // find the next frame on their own.
        guard let delay = reconnect.dropped(at: .now) else {
            // iOS's own wording for how the last attempt failed ("The
            // Internet connection appears to be offline."). A server that
            // just closed the connection has no error; say so the same way.
            fail(attemptError ?? error ?? URLError(.networkConnectionLost))
            return
        }
        Log.stream.info(
            "retrying in \(delay, privacy: .public), outage=\(self.outageDescription, privacy: .public)")
        Task {
            try? await Task.sleep(for: delay)
            queue.async { self.connect() }
        }
    }

    /// Gives up on the stream: fails AVPlayer's reads, and tells the player.
    private func fail(_ error: Error) {
        Log.stream.error(
            "giving up: \(error.localizedDescription, privacy: .public), pending reads=\(self.requests.count)")
        self.error = error
        serve()
        if let onFailure {
            self.onFailure = nil
            let message = error.localizedDescription
            Task { @MainActor in onFailure(message) }
        }
    }

    /// How long the current outage has lasted, for the log.
    private var outageDescription: String {
        guard let droppedAt = reconnect.droppedAt else { return "none" }
        return "\(ContinuousClock.now - droppedAt)"
    }

    /// The type AVPlayer is told it's reading, from the server's Content-Type.
    /// UTType doesn't know some names stations use (AAC as audio/aacp, Ogg as
    /// application/ogg), and for a name it doesn't know it makes up a `dyn.`
    /// type rather than failing; application/octet-stream is plain data. So
    /// those names are translated first, and anything still not audio is taken
    /// to be MP3, the most common stream by far.
    static func contentType(_ mime: String?) -> String {
        guard let mime = mime?.lowercased() else { return UTType.mp3.identifier }
        guard let type = UTType(mimeType: mimeAliases[mime] ?? mime), type.conforms(to: .audio)
        else { return UTType.mp3.identifier }
        return type.identifier
    }

    /// Names stations send → the name UTType knows the type by.
    private static let mimeAliases = [
        "audio/aacp": "audio/aac",
        "audio/x-aac": "audio/aac",
        "audio/x-hx-aac-adts": "audio/aac",
        "audio/x-mpeg-3": "audio/mpeg",
        "audio/x-flac": "audio/flac",
        "application/ogg": "audio/ogg",
    ]
}

/// The stream's recent audio, by its offset in the endless "file" AVPlayer is
/// reading, and the answer to each read AVPlayer makes of it.
struct AudioWindow {
    /// Before playing, AVPlayer reads far ahead looking for a tag at the end of
    /// the "file" (it tried 4 GB in), and waits on that read for about 9
    /// seconds if it isn't answered. A read this far past the live edge gets
    /// one block of zeros straight away: there's nothing there.
    static let probe: Int64 = 64 << 20
    static let probeReply = 64 << 10

    /// Recent audio kept for rereads: by default about four minutes at 128
    /// kbps. Up to twice this is held, so trimming is rare.
    let size: Int
    /// Audio from offset `start` up to `end`.
    private(set) var audio = Data()
    private(set) var start: Int64 = 0
    var end: Int64 { start + Int64(audio.count) }

    init(size: Int = 4 << 20) {
        self.size = size
    }

    enum Read: Equatable {
        /// Far past the live edge: answer with this many zeros, and finish.
        case past(zeros: Int)
        /// Before the oldest audio kept: it's gone.
        case behind
        /// What there is so far from the offset, up to the read's end; empty
        /// while the read waits on the stream.
        case bytes(Data)
    }

    /// What can be answered now of a read from `offset` up to `end`.
    func read(at offset: Int64, upTo end: Int64) -> Read {
        if offset > self.end + Self.probe {
            return .past(zeros: Int(min(end - offset, Int64(Self.probeReply))))
        }
        if offset < start { return .behind }
        let to = min(end, self.end)
        guard offset < to else { return .bytes(Data()) }
        let from = audio.startIndex + Int(offset - start)
        return .bytes(audio.subdata(in: from..<(audio.startIndex + Int(to - start))))
    }

    mutating func append(_ data: Data) {
        audio.append(data)
        // Trim in large steps so the copy is rare.
        if audio.count > 2 * size {
            let drop = audio.count - size
            audio = audio.subdata(in: (audio.startIndex + drop)..<audio.endIndex)
            start += Int64(drop)
        }
    }
}

/// Reconnect policy, the same as desktop's (audio.rs): a quick first retry,
/// doubling to a small cap, and a bounded outage before giving up. The budget
/// is time since the drop, not attempts: with no network every attempt fails
/// at once, and a count would be spent in seconds.
struct Reconnect {
    static let initial: Duration = .milliseconds(500)
    static let max: Duration = .seconds(4)
    static let giveUp: Duration = .seconds(30)

    /// When the connection dropped, during an outage; nil while connected.
    private(set) var droppedAt: ContinuousClock.Instant?
    private var delay = Reconnect.initial

    /// Audio arrived: any outage is over.
    mutating func connected() {
        droppedAt = nil
        delay = Self.initial
    }

    /// The connection dropped, or an attempt failed, at `now`: how long to
    /// wait before the next attempt, or nil to give up.
    mutating func dropped(at now: ContinuousClock.Instant) -> Duration? {
        let dropped = droppedAt ?? now
        droppedAt = dropped
        guard now - dropped < Self.giveUp else { return nil }
        defer { delay = min(delay * 2, Self.max) }
        return delay
    }
}

/// Pulls titles out of an ICY stream. Every `metaint` audio bytes the server
/// puts one length byte L, then L×16 bytes of `StreamTitle='…';` padded with
/// NULs. Ported from desktop's icy.rs (IcyReader and parse_stream_title).
struct IcyParser {
    private enum Phase {
        case audio(Int)   // audio bytes left before the next length byte
        case length
        case meta(Int)    // metadata bytes left in this block
    }

    let metaint: Int
    private var phase: Phase
    private var block = Data()

    init(metaint: Int) {
        self.metaint = metaint
        phase = .audio(metaint)
    }

    /// Feeds the next chunk of the response body; returns its audio with the
    /// metadata taken out, and the titles that finished in it, oldest first.
    mutating func feed(_ data: Data) -> (audio: Data, titles: [String]) {
        var audio = Data(capacity: data.count)
        var titles: [String] = []
        var i = data.startIndex
        while i < data.endIndex {
            switch phase {
            case .audio(let left):
                let n = min(left, data.endIndex - i)
                audio.append(data[i..<(i + n)])
                i += n
                phase = left == n ? .length : .audio(left - n)
            case .length:
                let length = Int(data[i]) * 16
                i += 1
                block.removeAll(keepingCapacity: true)
                phase = length == 0 ? .audio(metaint) : .meta(length)
            case .meta(let left):
                let n = min(left, data.endIndex - i)
                block.append(data[i..<(i + n)])
                i += n
                if left == n {
                    if let title = Self.streamTitle(in: block) { titles.append(title) }
                    phase = .audio(metaint)
                } else {
                    phase = .meta(left - n)
                }
            }
        }
        return (audio, titles)
    }

    /// The value of `StreamTitle='…';`, or nil when it's missing or empty (some
    /// stations send an empty one between songs). Most encoders leave
    /// apostrophes in titles bare, so the title ends at the first `';`, not
    /// the first `'`. Some (liquidsoap) backslash-escape them, so an escaped
    /// quote doesn't end it and the escapes are undone.
    static func streamTitle(in block: Data) -> String? {
        // Nominally Latin-1, but many stations send UTF-8. Try UTF-8 first.
        guard let decoded = String(data: block, encoding: .utf8)
            ?? String(data: block, encoding: .isoLatin1)
        else { return nil }
        let text = String(decoded.reversed().drop { $0 == "\0" }.reversed())
        guard let open = text.range(of: "StreamTitle='") else { return nil }
        let rest = Array(text[open.upperBound...].utf8)

        var end: Int?
        var i = 0
        while i < rest.count {
            if rest[i] == UInt8(ascii: "\\") {
                i += 2
            } else if rest[i] == UInt8(ascii: "'"), i + 1 < rest.count,
                      rest[i + 1] == UInt8(ascii: ";") {
                end = i
                break
            } else {
                i += 1
            }
        }
        // A truncated block that lost its terminator: up to the last quote.
        guard let end = end ?? rest.lastIndex(of: UInt8(ascii: "'")) else { return nil }

        let raw = String(decoding: rest[..<end], as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let title = unescape(raw)
        return title.isEmpty ? nil : title
    }

    /// Undoes backslash-escaped quotes and backslashes; any other backslash is
    /// literal, since most encoders don't escape at all.
    private static func unescape(_ s: String) -> String {
        var out = ""
        var chars = s.makeIterator()
        while let c = chars.next() {
            guard c == "\\" else {
                out.append(c)
                continue
            }
            switch chars.next() {
            case let n? where n == "'" || n == "\"" || n == "\\": out.append(n)
            case let n?: out.append(c); out.append(n)
            case nil: out.append(c)
            }
        }
        return out
    }
}
