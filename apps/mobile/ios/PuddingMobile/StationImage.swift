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

        if let data = try? await Fetch.data(from: source),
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

extension UIImage {
    /// The color of the image's border, for filling the square around a logo
    /// that isn't square. Worked out once per image, for both themes, and
    /// kept with it.
    ///
    /// Read from the edges that meet the fill (top and bottom for a wide
    /// image, left and right for a tall one): a color covering most of them
    /// is a background and wins outright, so art running into the edges
    /// doesn't tint it; otherwise the edges are averaged. The tile must
    /// always show, so a fill closer to the page than `Palette.chip` is just
    /// `chip`. A transparent border sits on a `chip` plate, the other theme's
    /// if the logo would nearly vanish on this one's (white text on light
    /// gray).
    var edgeColor: Color? {
        let fill: EdgeFill?
        if let saved = objc_getAssociatedObject(self, &edgeColorKey) as? EdgeFill.Box {
            fill = saved.fill
        } else {
            fill = Self.edgeFill(of: self)
            objc_setAssociatedObject(self, &edgeColorKey, EdgeFill.Box(fill), .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        }
        guard let fill else { return nil }
        return Color(UIColor { $0.userInterfaceStyle == .dark ? fill.dark : fill.light })
    }

    static func edgeFill(of image: UIImage) -> EdgeFill? {
        guard let cgImage = image.cgImage else { return nil }
        let grid = 32
        var pixels = [UInt8](repeating: 0, count: grid * grid * 4)
        let drawn: Bool = pixels.withUnsafeMutableBytes { buffer in
            guard let context = CGContext(
                data: buffer.baseAddress, width: grid, height: grid,
                bitsPerComponent: 8, bytesPerRow: grid * 4,
                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return false }
            context.interpolationQuality = .high
            context.draw(cgImage, in: CGRect(x: 0, y: 0, width: grid, height: grid))
            return true
        }
        guard drawn else { return nil }

        let wide = cgImage.width > cgImage.height
        let tall = cgImage.height > cgImage.width
        func sampled(_ x: Int, _ y: Int) -> Bool {
            let rows = y == 0 || y == grid - 1
            let columns = x == 0 || x == grid - 1
            return wide ? rows : tall ? columns : rows || columns
        }

        // Cells are sorted into buckets of similar color, keyed on the top
        // three bits of each premultiplied channel (alpha included): coarse
        // enough that JPEG noise and gentle shading share a bucket, fine
        // enough to tell a background from what's drawn on it. Each bucket
        // keeps its count and summed channels; `all` is every sampled cell.
        struct Sum {
            var count = 0, r = 0, g = 0, b = 0, a = 0
            var color: Premultiplied {
                let scale = Double(max(count, 1) * 255)
                return Premultiplied(r: Double(r) / scale, g: Double(g) / scale,
                                     b: Double(b) / scale, a: Double(a) / scale)
            }
        }
        var buckets: [UInt16: Sum] = [:]
        var all = Sum()
        var best: UInt16 = 0, bestCount = 0
        // Everything drawn anywhere in the image, for a transparent logo's
        // plate.
        var drawing = Sum()
        for y in 0..<grid {
            for x in 0..<grid {
                let i = (y * grid + x) * 4
                let (r, g, b, a) = (Int(pixels[i]), Int(pixels[i + 1]), Int(pixels[i + 2]), Int(pixels[i + 3]))
                drawing.count += 1; drawing.r += r; drawing.g += g; drawing.b += b; drawing.a += a
                guard sampled(x, y) else { continue }
                let key = UInt16(r >> 5) << 9 | UInt16(g >> 5) << 6 | UInt16(b >> 5) << 3 | UInt16(a >> 5)
                var bucket = buckets[key, default: Sum()]
                bucket.count += 1; bucket.r += r; bucket.g += g; bucket.b += b; bucket.a += a
                buckets[key] = bucket
                all.count += 1; all.r += r; all.g += g; all.b += b; all.a += a
                if bucket.count > bestCount { best = key; bestCount = bucket.count }
            }
        }
        // A color dominates when it covers at least this share of the edges.
        let dominance = 0.5
        let raw = (Double(bestCount) >= dominance * Double(all.count) ? buckets[best]! : all).color

        // A border is transparent when, on average, it's less than half
        // covered. The logo's color is what's drawn, un-premultiplied: the
        // summed color over the summed alpha.
        let transparent = raw.a < 0.5
        let logo = drawing.a > 0
            ? Opaque(r: Double(drawing.r) / Double(drawing.a),
                     g: Double(drawing.g) / Double(drawing.a),
                     b: Double(drawing.b) / Double(drawing.a))
            : nil
        // Below this contrast (WCAG ratio) with its plate, a logo nearly
        // vanishes. Low on purpose: orange on light gray, about 2, is fine.
        let minimumContrast = 1.5

        func fill(dark: Bool) -> UIColor {
            let page = Opaque(dark ? Palette.bgHex.dark : Palette.bgHex.light)
            let chip = Opaque(dark ? Palette.chipHex.dark : Palette.chipHex.light)
            if transparent {
                let other = Opaque(dark ? Palette.chipHex.light : Palette.chipHex.dark)
                guard let logo, logo.contrast(with: chip) < minimumContrast,
                      logo.contrast(with: other) > logo.contrast(with: chip)
                else { return chip.uiColor }
                return other.uiColor
            }
            // Far enough off the page to show: on the far side of chip from it.
            let color = raw.over(page)
            let shows = dark ? color.luminance >= chip.luminance : color.luminance <= chip.luminance
            return (shows ? color : chip).uiColor
        }
        return EdgeFill(light: fill(dark: false), dark: fill(dark: true))
    }
}

/// A tile's fill in each theme.
struct EdgeFill {
    let light: UIColor
    let dark: UIColor

    /// Boxed for objc_setAssociatedObject, which keeps objects, and so a nil
    /// result is remembered too.
    final class Box {
        let fill: EdgeFill?
        init(_ fill: EdgeFill?) { self.fill = fill }
    }
}

/// An sRGB color with its channels already multiplied by its alpha.
private struct Premultiplied {
    var r, g, b, a: Double

    /// Laid over an opaque `ground`.
    func over(_ ground: Opaque) -> Opaque {
        Opaque(r: r + ground.r * (1 - a), g: g + ground.g * (1 - a), b: b + ground.b * (1 - a))
    }
}

/// An opaque sRGB color, channels 0...1.
private struct Opaque {
    var r, g, b: Double

    init(r: Double, g: Double, b: Double) { (self.r, self.g, self.b) = (r, g, b) }

    init(_ hex: UInt32) {
        self.init(r: Double((hex >> 16) & 0xff) / 255,
                  g: Double((hex >> 8) & 0xff) / 255,
                  b: Double(hex & 0xff) / 255)
    }

    /// Relative luminance (WCAG), for comparing how light colors look.
    var luminance: Double {
        func linear(_ c: Double) -> Double {
            c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(r) + 0.7152 * linear(g) + 0.0722 * linear(b)
    }

    /// The WCAG contrast ratio between this and `other`, 1...21.
    func contrast(with other: Opaque) -> Double {
        let (l1, l2) = (luminance, other.luminance)
        return (max(l1, l2) + 0.05) / (min(l1, l2) + 0.05)
    }

    var uiColor: UIColor { UIColor(red: r, green: g, blue: b, alpha: 1) }
}

nonisolated(unsafe) private var edgeColorKey: UInt8 = 0
