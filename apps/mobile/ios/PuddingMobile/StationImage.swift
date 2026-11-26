import CryptoKit
import SwiftUI
import UIKit

/// A station's image from its URL, through ImageCache. Used instead of
/// AsyncImage, which always starts on its placeholder and swaps the image in
/// later: when that swap lands during Now Playing's slide-in, the art appears
/// in place instead of riding in with the screen. The row has already loaded
/// the same URL by the time Now Playing opens, so here it's on the first frame.
struct StationImage<Content: View>: View {
    let url: String?
    @ViewBuilder let content: (UIImage?) -> Content
    @State private var image: UIImage?

    init(url: String?, @ViewBuilder content: @escaping (UIImage?) -> Content) {
        self.url = url
        self.content = content
        _image = State(initialValue: url.flatMap(ImageCache.cached))
    }

    var body: some View {
        content(image)
            .task(id: url) {
                image = url.flatMap(ImageCache.cached)
                if image == nil, let url { image = await ImageCache.load(url) }
            }
    }
}

extension UIImage {
    /// A 1×1 transparent image that stands in while the real one loads, so
    /// the image view is in the tree from the first frame.
    static let clearPixel = UIGraphicsImageRenderer(size: CGSize(width: 1, height: 1)).image { _ in }
}

/// Station images by URL. Kept in memory for the session and on disk for
/// `maxAge`, so launching the app doesn't refetch every station's art. Once an
/// image is older than that it's fetched again; if that fetch fails, the old
/// copy is still used. A new image URL is a new entry, so editing a station's
/// image shows the new one right away.
///
/// Memory is a plain dictionary, not NSCache: NSCache drops entries when the
/// app is backgrounded or memory runs low, and a miss when Now Playing opens
/// lands the art mid-slide. A station list is a couple dozen images, each
/// scaled down to `maxPixels` when it loads, so keeping them all is cheap.
@MainActor
enum ImageCache {
    nonisolated static let maxAge: TimeInterval = 30 * 24 * 60 * 60
    /// The longest side kept, in pixels: Now Playing's art at 3x on the
    /// widest iPhone, and plenty for the lock screen.
    nonisolated static let maxPixels: CGFloat = 1200

    private static var images: [String: UIImage] = [:]
    /// Loads already under way, so the row, Now Playing and the lock screen
    /// asking for the same URL at once share one fetch.
    private static var loading: [String: Task<UIImage?, Never>] = [:]

    #if DEBUG
    /// Puts a screenshot fixture's image under its URL, so it's there on the
    /// first frame and nothing is fetched (see Fixture).
    static func seed(_ url: String, _ image: UIImage) {
        let pixels = max(image.size.width, image.size.height) * image.scale
        let ratio = min(1, maxPixels / pixels)
        let target = CGSize(width: (image.size.width * image.scale * ratio).rounded(),
                            height: (image.size.height * image.scale * ratio).rounded())
        images[url] = image.preparingThumbnail(of: target) ?? image
    }
    #endif

    static func cached(_ url: String) -> UIImage? {
        images[url]
    }

    static func load(_ url: String) async -> UIImage? {
        if let image = cached(url) { return image }
        if let task = loading[url] { return await task.value }
        let task = Task { await fetch(url) }
        loading[url] = task
        let image = await task.value
        loading[url] = nil
        if let image { images[url] = image }
        return image
    }

    private static func fetch(_ url: String) async -> UIImage? {
        guard let source = URL(string: url) else { return nil }
        let file = Disk.file(for: url)
        let saved = await Task.detached { Disk.read(file) }.value
        if let saved, saved.fresh, let image = await decode(saved.data) { return image }

        if let (data, _) = try? await HTTPS.data(from: source),
           let image = await decode(data) {
            Task.detached { Disk.write(data, to: file) }
            return image
        }
        guard let saved else { return nil }
        return await decode(saved.data)
    }

    /// Decodes off the main thread and scales down to `maxPixels`, so the
    /// first frame that shows the image doesn't pay for decoding it.
    private static func decode(_ data: Data) async -> UIImage? {
        await Task.detached {
            guard let image = UIImage(data: data) else { return nil }
            let pixels = CGSize(width: image.size.width * image.scale,
                                height: image.size.height * image.scale)
            let longest = max(pixels.width, pixels.height)
            guard longest > maxPixels else { return image.preparingForDisplay() ?? image }
            let ratio = maxPixels / longest
            let target = CGSize(width: (pixels.width * ratio).rounded(),
                                height: (pixels.height * ratio).rounded())
            return image.preparingThumbnail(of: target) ?? image
        }.value
    }
}

/// The on-disk half of ImageCache: one file per image URL in Caches, which iOS
/// may clear when space runs low (the images are just fetched again).
private enum Disk {
    static let directory = FileManager.default
        .urls(for: .cachesDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("StationImages", isDirectory: true)

    static func file(for url: String) -> URL {
        let name = SHA256.hash(data: Data(url.utf8)).map { String(format: "%02x", $0) }.joined()
        return directory.appendingPathComponent(name)
    }

    static func read(_ file: URL) -> (data: Data, fresh: Bool)? {
        guard let data = try? Data(contentsOf: file) else { return nil }
        let saved = (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?
            .contentModificationDate ?? .distantPast
        return (data, Date().timeIntervalSince(saved) < ImageCache.maxAge)
    }

    static func write(_ data: Data, to file: URL) {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try? data.write(to: file, options: .atomic)
    }
}
