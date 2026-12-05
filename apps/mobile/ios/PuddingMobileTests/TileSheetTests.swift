import Foundation
import Testing
import UIKit
@testable import PuddingMobile

/// Not a check: writes each image's station-tile fill, in both themes, for
/// scripts/tile-sheet.mjs to lay out as a contact sheet. Runs only when the
/// script names a folder (TILE_SHEET_DIR, passed to the simulator as
/// TEST_RUNNER_TILE_SHEET_DIR): every image in its `images/` is read, and
/// `fills-<TILE_SHEET_LABEL>.json` written beside it.
@Suite struct TileSheet {
    static let dir = ProcessInfo.processInfo.environment["TILE_SHEET_DIR"]

    @Test(.enabled(if: dir != nil)) func writeFills() throws {
        let dir = URL(fileURLWithPath: Self.dir!)
        let label = ProcessInfo.processInfo.environment["TILE_SHEET_LABEL"] ?? "current"
        let images = dir.appending(path: "images")
        let files = try FileManager.default.contentsOfDirectory(atPath: images.path).sorted()
        var fills: [String: [String: String]] = [:]
        for file in files {
            guard let image = UIImage(contentsOfFile: images.appending(path: file).path),
                  let fill = UIImage.edgeFill(of: image) else { continue }
            fills[file] = ["light": hex(fill.light), "dark": hex(fill.dark)]
        }
        let json = try JSONSerialization.data(withJSONObject: fills, options: [.prettyPrinted, .sortedKeys])
        try json.write(to: dir.appending(path: "fills-\(label).json"))
    }

    private func hex(_ color: UIColor) -> String {
        var (r, g, b, a): (CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 0)
        color.getRed(&r, green: &g, blue: &b, alpha: &a)
        func byte(_ c: CGFloat) -> Int { Int((min(max(c, 0), 1) * 255).rounded()) }
        return String(format: "#%02x%02x%02x", byte(r), byte(g), byte(b))
    }
}
