import AppKit
import SwiftUI

//  PixelArt.swift — palette-driven pixel grids for DailyTasks' own art.
//
//  Theme.swift's PixelIcon renders a single colour ("X" cells only) and is
//  kept byte-identical with SymbolMenuBar, so the richer, multi-colour art
//  lives here instead: the Stardew-style bevelled checkbox, the state icons
//  (sun / rain cloud / tick) and the meadow band under the header.
//
//  Stardew grammar (researched, not guessed): every panel is a thick frame
//  stepped in tiers — lighter on top/left, darker on bottom/right — around
//  a flat fill, with chunky pixel glyphs and no gradients or blur inside
//  the art. The checkbox below is that frame in miniature: F = frame,
//  L = the lit top/left tier, D = the shaded bottom/right tier, P = flat
//  paper, T = the tick.
//
//  Every grid is audited on every build (SelfTest.swift): uniform row
//  widths, only known characters, 4-connected masses, and a measured
//  luminance floor between frame and paper so nothing renders mushy.

enum PixelArt {

    // MARK: - Renderer
    //
    //  Same dual-representation trick as Theme.PixelIcon.render: one
    //  representation at 2x pixels and one at 4x, so the art is crisp on
    //  1x and 2x displays alike. Cached by tag — these images are built
    //  once per state and reused by every row and every body pass.

    private static var cache: [String: NSImage] = [:]

    static func cached(_ tag: String, _ grid: [String],
                       palette: [Character: NSColor],
                       pointWidth: CGFloat) -> NSImage {
        if let hit = cache[tag] { return hit }
        let img = image(grid, palette: palette, pointWidth: pointWidth)
        cache[tag] = img
        return img
    }

    static func image(_ grid: [String], palette: [Character: NSColor],
                      pointWidth: CGFloat) -> NSImage {
        let w = grid.map { $0.count }.max() ?? 1
        let h = grid.count
        let ratio = CGFloat(h) / CGFloat(w)
        let point = NSSize(width: pointWidth, height: pointWidth * ratio)
        let img = NSImage(size: point)
        // Two reps: 1x and 2x of the point size, so the image is crisp on
        // 1x and 2x displays alike. Fills go in POINT space (the space the
        // context's CTM expects — it maps points -> pixels), with the cell
        // size derived from the point size: 18pt/9 cells = 2pt, 14pt/7 =
        // 2pt, 320pt/32 = 10pt. Filling in pixel coordinates on top of the
        // CTM scales every rect twice — the grid renders at double size and
        // only a corner fragment fits the canvas. (Theme's renderer fills in
        // pixels with fixed 2/4 scales; that only stays exact while
        // pointWidth/cells == 2 and the rep's CTM happens to be 1.)
        let cellPt = pointWidth / CGFloat(w)
        let cell1x = Int(pointWidth) / w
        guard cell1x >= 1, CGFloat(cell1x) == cellPt else { return img }
        for cell in [cell1x, cell1x * 2] {
            let pw = w * cell
            let ph = h * cell
            guard let rep = NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: pw, pixelsHigh: ph,
                bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                colorSpaceName: .deviceRGB, bytesPerRow: pw * 4, bitsPerPixel: 32
            ) else { continue }
            rep.size = point
            guard let nsCtx = NSGraphicsContext(bitmapImageRep: rep) else { continue }
            let cg = nsCtx.cgContext
            // Bitmap y-axis runs bottom-up; grids are written top-down.
            for (row, line) in grid.enumerated() {
                let y = h - 1 - row
                for (col, ch) in line.enumerated() {
                    guard let color = palette[ch] else { continue }
                    cg.setFillColor(color.cgColor)
                    cg.fill(CGRect(x: CGFloat(col) * cellPt,
                                   y: CGFloat(y) * cellPt,
                                   width: cellPt,
                                   height: cellPt))
                }
            }
            cg.flush()
            img.addRepresentation(rep)
        }
        return img
    }

    // MARK: - Checkbox — 9x9 bevelled frame (Stardew's stepped frame)
    //
    //  F frame · L lit tier (top/left) · D shaded tier (bottom/right)
    //  P flat paper · T tick. The tick cells match Theme's checkTick, so
    //  the in-panel checkbox keeps the same stroke-by-stroke walk as the
    //  menu-bar icon.

    static let boxRows = [
        "FFFFFFFFF",
        "FLLLLLLLF",
        "FLPPPPPDF",
        "FLPPPPPDF",
        "FLPPPPPDF",
        "FLPPPPPDF",
        "FLPPPPPDF",
        "FDDDDDDDF",
        "FFFFFFFFF",
    ]

    /// The tick, stroke by stroke — same coords as Theme.PixelIcon.checkTick.
    static let tickCells = [(3, 2), (4, 3), (5, 4), (4, 5), (3, 6)]

    /// Frame n with the first n tick cells stamped in.
    static func boxFrame(_ n: Int) -> [String] {
        var out = boxRows
        for (y, x) in tickCells.prefix(max(0, min(tickCells.count, n))) {
            var chars = Array(out[y]); chars[x] = "T"; out[y] = String(chars)
        }
        return out
    }

    static func boxPalette(tint: NSColor) -> [Character: NSColor] {
        [
            "F": tint,
            "L": tint.blended(withFraction: 0.45, of: NSColor(Theme.cream)) ?? tint,
            "D": tint.blended(withFraction: 0.45, of: NSColor(Theme.bgMid)) ?? tint,
            "P": NSColor(Theme.bgMid),
            "T": NSColor(Theme.cream),
        ]
    }

    // MARK: - State icons — 7x7

    /// OPEN — a small sun. The rays touch the core (4-connected, audited).
    static let sun = [
        "...Y...",
        "...Y...",
        "..OOO..",
        "YYOOOYY",
        "..OOO..",
        "...Y...",
        "...Y...",
    ]
    static let sunPalette: [Character: NSColor] = [
        "Y": NSColor(Theme.amber),
        "O": NSColor(Theme.amberDeep),
    ]

    /// MISSED — a rain cloud: berry body, sky drops.
    static let cloud = [
        "..BB...",
        ".BBBB..",
        "BBBBBB.",
        ".BBBB..",
        "..B.B..",
        "..R.R..",
        "..R.R..",
    ]
    static let cloudPalette: [Character: NSColor] = [
        "B": NSColor(Theme.berry),
        "R": NSColor(Theme.sky),
    ]

    /// DONE — the app's own tick, leaf green.
    static let tickIcon = [
        ".......",
        "......X",
        ".....XX",
        "XX..XX.",
        ".XXXX..",
        "..XX...",
        ".......",
    ]
    static let tickIconPalette: [Character: NSColor] = [
        "X": NSColor(Theme.leaf),
    ]

    // MARK: - Meadow band — 32x3 scenery under the header
    //
    //  A sliver of farm: a bright sky strip, two stepped hills, a grass
    //  line with amber flowers. Deterministic, tiny, fixed (never
    //  scrolls) — the tasks are the hero; this is the horizon they grow
    //  from. Hills sit at cols 5-9 and 21-27 in both the hill and ground
    //  rows so the humps rise straight off the grass.

    static let meadow = [
        "SSSSSSSSSSSSSSSSSSSSSSSSSSSSSSSS",
        "SSSSSHHHHHSSSSSSSSSSSHHHHHHHSSSS",
        "GGFGGHHHHHGGGGFGGGGGGHHHHHHHGGFG",
    ]
    static let meadowPalette: [Character: NSColor] = [
        "S": NSColor(Theme.sky),
        "H": NSColor(Theme.skyDeep),
        "G": NSColor(Theme.leafDeep),
        "F": NSColor(Theme.amber),
    ]
}