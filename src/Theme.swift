import AppKit
import SwiftUI

//  Theme.swift — shared style tokens for the "Stardew × Mole" look.
//  This file is kept byte-identical in both repos (SymbolMenuBar and
//  DailyTasks) so the two apps stay visual siblings. No shared package,
//  no SPM — just copy it.
//
//  Palette: warm-charcoal HUD base (Stardew night / woodshed), cream ink,
//  leafy-green primary accent, soft sky blue + warm amber + berry for
//  state. Accents are used sparingly (Mole rule).
//
//  Type: "Pixelify Sans" (SIL OFL 1.1, bundled in
//  Contents/Resources/PixelFont and registered via ATSApplicationFontsPath)
//  for display text; SF Rounded for body copy. If the font files are
//  missing, Font.custom falls back to the system font — nothing breaks.

enum Theme {

    // MARK: Surfaces — warm charcoal
    static let bgTop    = Color(red: 0.161, green: 0.133, blue: 0.114)
    static let bgMid    = Color(red: 0.133, green: 0.114, blue: 0.102)
    static let bgBottom = Color(red: 0.106, green: 0.094, blue: 0.086)
    static let surface    = Color(red: 0.220, green: 0.184, blue: 0.157)
    static let surfaceHi  = Color(red: 0.275, green: 0.231, blue: 0.196)
    static let stroke     = Color(red: 0.412, green: 0.341, blue: 0.282)

    // MARK: Ink — cream
    static let cream      = Color(red: 0.965, green: 0.937, blue: 0.863)
    static let creamDim   = cream.opacity(0.64)
    // 0.42 measured 3.66:1 on the panel and 3.53:1 on the footer bar — below WCAG AA
    // for the 10pt labels that use it. 0.55 lands at 5.29:1 / 4.98:1 (AA on both)
    // while staying clearly quieter than creamDim (0.64).
    static let creamFaint = cream.opacity(0.55)

    // MARK: Accents — sparing
    static let leaf     = Color(red: 0.478, green: 0.722, blue: 0.373)
    static let leafDeep = Color(red: 0.310, green: 0.510, blue: 0.255)
    static let sky      = Color(red: 0.553, green: 0.749, blue: 0.867)
    static let skyDeep  = Color(red: 0.341, green: 0.541, blue: 0.678)
    static let amber    = Color(red: 0.929, green: 0.718, blue: 0.325)
    static let amberDeep = Color(red: 0.686, green: 0.494, blue: 0.192)
    static let berry    = Color(red: 0.851, green: 0.443, blue: 0.400)
    /// Warm bark brown — the "plant it" accent. Timber's Stop button.
    static let wood     = Color(red: 0.76, green: 0.53, blue: 0.33)

    // MARK: Shape — consistent radii
    static let radiusPanel: CGFloat = 16
    static let radiusCard: CGFloat = 12
    static let radiusChip: CGFloat = 8

    // MARK: Type
    static let pixelFamily = "Pixelify Sans"

    /// Display font — titles, badges, buttons.
    static func display(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        Font.custom(pixelFamily, fixedSize: size).weight(weight)
    }

    /// Body font — SF Rounded for readability at small sizes.
    static func body(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .rounded)
    }

    /// Glyph/SF Symbol sizing. Stays on the system font on purpose: the pixel
    /// display font has no coverage for arbitrary Unicode, so symbols would
    /// fall back anyway — this just keeps the sizes agreed across all three apps.
    static func symbol(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight)
    }

    /// The panel backdrop, shared by both apps.
    static var panelGradient: LinearGradient {
        LinearGradient(
            colors: [bgTop, bgMid, bgBottom],
            startPoint: .top, endPoint: .bottom
        )
    }
}

// MARK: - Pixel menu-bar icons
//
//  Tiny hardcoded grids rendered to NSImage. The menu-bar variants are
//  template images (the system tints them for light/dark menu bars) with
//  1x and 2x representations so they stay crisp on both displays.
//  Same glyph language in both apps = sibling identity.

enum PixelIcon {

    /// Chunky Σ — Symbol Salad. 8 wide × 9 tall.
    static let sigma = [
        ".XXXXXX.",
        ".....XX.",
        "....XX..",
        "...XX...",
        "..XX....",
        "...XX...",
        "....XX..",
        ".....XX.",
        ".XXXXXX.",
    ]

    /// Bold checkmark — DailyTasks. 8 wide × 7 tall.
    static let check = [
        "........",
        "......XX",
        ".....XX.",
        "XX..XX..",
        ".XXXX...",
        "..XX....",
        "........",
    ]

    /// Template icon for the status bar: 16 pt wide, dual-rep (1x/2x).
    static func menuIcon(_ grid: [String], pointWidth: CGFloat = 16) -> NSImage {
        render(grid, pointWidth: pointWidth, color: .black, template: true)
    }

    /// Coloured icon for in-panel use (e.g. the header logo).
    static func coloredIcon(_ grid: [String], color: NSColor, pointWidth: CGFloat) -> NSImage {
        render(grid, pointWidth: pointWidth, color: color, template: false)
    }

    private static func render(_ grid: [String], pointWidth: CGFloat,
                               color: NSColor, template: Bool) -> NSImage {
        let w = grid.map { $0.count }.max() ?? 1
        let h = grid.count
        let point = NSSize(width: pointWidth, height: pointWidth * CGFloat(h) / CGFloat(w))
        let img = NSImage(size: point)

        // Two representations: one at 2x pixels, one at 4x, so the icon is
        // sharp on 1x and 2x displays alike.
        for pixelScale in [2, 4] {
            let pw = w * pixelScale
            let ph = h * pixelScale
            guard let rep = NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: pw, pixelsHigh: ph,
                bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                colorSpaceName: .deviceRGB, bytesPerRow: pw * 4, bitsPerPixel: 32
            ) else { continue }
            rep.size = point
            // Fill via an NSGraphicsContext wrapping the rep — setColor
            // silently drops pixels when the NSColor needs conversion.
            guard let nsCtx = NSGraphicsContext(bitmapImageRep: rep) else { continue }
            let cg = nsCtx.cgContext
            cg.setFillColor(color.cgColor)
            // Bitmap y-axis runs bottom-up; grids are written top-down.
            for (row, line) in grid.enumerated() {
                let y = h - 1 - row
                for (col, ch) in line.enumerated() where ch == "X" {
                    cg.fill(CGRect(x: CGFloat(col * pixelScale),
                                   y: CGFloat(y * pixelScale),
                                   width: CGFloat(pixelScale),
                                   height: CGFloat(pixelScale)))
                }
            }
            cg.flush()
            img.addRepresentation(rep)
        }
        img.isTemplate = template
        return img
    }
}

// MARK: - Animated status-item frames
//
//  Subtle, state-driven menu-bar animation. Each app owns ONE frame array
//  and ONE IconAnimator. The timer is created by start() and invalidated by
//  stop(), so an app sitting idle in the menu bar holds no timer and redraws
//  nothing — the budget that matters when all three run all day. Nothing
//  here is a busy-wait: one repeats-true Timer with a tolerance, in .common
//  mode, alive only while a popover is open.

extension PixelIcon {

    /// Pads a grid with `m` empty rows/cols on every side.
    static func padded(_ grid: [String], by m: Int) -> [String] {
        let w = grid.map { $0.count }.max() ?? 1
        let gap = String(repeating: ".", count: m)
        let blank = String(repeating: ".", count: m + w + m)
        var out = Array(repeating: blank, count: m)
        for row in grid { out.append(gap + row + gap) }
        return out + Array(repeating: blank, count: m)
    }

    /// Stamps a 5-pixel plus-shaped glint at (row, col).
    private static func stamped(_ grid: [String], at row: Int, col: Int) -> [String] {
        var out = grid
        for (dr, dc) in [(-1, 0), (1, 0), (0, -1), (0, 1), (0, 0)] {
            let y = row + dr, x = col + dc
            guard y >= 0, y < out.count, x >= 0, x < out[y].count else { continue }
            var chars = Array(out[y])
            chars[x] = "X"
            out[y] = String(chars)
        }
        return out
    }

    /// Symbol Salad's twinkle: the Sigma at rest, then the same glyph with a
    /// glint hopping its four corners. Frame 0 IS the resting icon, so the
    /// animator never changes the glyph's size between frames.
    static let sigmaTwinkle: [[String]] = {
        let base = padded(sigma, by: 2)
        let h = base.count, w = base[0].count
        var frames = [base]
        for (r, c) in [(1, 1), (1, w - 2), (h - 2, 1), (h - 2, w - 2)] {
            frames.append(stamped(base, at: r, col: c))
        }
        return frames
    }()

    /// DailyTasks' checkbox ticking: an empty box, then the tick drawing
    /// itself in stroke by stroke. Holds on the final (ticked) frame.
    static let checkTick: [[String]] = {
        let box = [
            "XXXXXXXXX",
            "X.......X", "X.......X", "X.......X", "X.......X",
            "X.......X", "X.......X", "X.......X",
            "XXXXXXXXX",
        ]
        let tick = [(3, 2), (4, 3), (5, 4), (4, 5), (3, 6)]
        func withTick(_ n: Int) -> [String] {
            var out = box
            for (y, x) in tick.prefix(n) {
                var chars = Array(out[y]); chars[x] = "X"; out[y] = String(chars)
            }
            return out
        }
        return [withTick(0), withTick(1), withTick(3), withTick(5)]
    }()
}

/// Drives a status item's image through a cached frame array.
final class IconAnimator {
    private weak var button: NSButton?
    private let frames: [NSImage]
    private let interval: TimeInterval
    private let holdLast: Bool
    private var timer: Timer?
    private var index = 0

    init(button: NSButton?, frames: [NSImage], interval: TimeInterval = 0.22, holdLast: Bool = false) {
        self.button = button
        self.frames = frames
        self.interval = interval
        self.holdLast = holdLast
    }

    /// What an idle status item shows: frame 0, or the held final frame.
    var restingImage: NSImage { holdLast ? (frames.last ?? frames[0]) : frames[0] }

    func applyResting() {
        stop()
        button?.image = restingImage
    }

    func start() {
        guard frames.count > 1, let button else { return }
        stop()
        index = 0
        button.image = frames[0]
        let t = Timer(timeInterval: interval, repeats: true) { [weak self] _ in self?.step() }
        // Tolerance lets the run loop coalesce fires instead of waking tightly.
        t.tolerance = interval * 0.25
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    private func step() {
        guard let button else { stop(); return }
        index += 1
        if index >= frames.count {
            if holdLast {
                button.image = frames[frames.count - 1]
                stop()
                return
            }
            index = 0
        }
        button.image = frames[index]
    }
}
