#if SELFTEST
//  SelfTest.swift — headless checks for DailyTasks, run by build.sh after
//  every build (-D SELFTEST compiles this in; the app build excludes it).
//
//  Pins:
//   1. the live tasks.json and legacy blobs keep decoding (tolerant keys),
//   2. the hover-clamp geometry — the scaled row must fit inside the
//      scroll view's clip with room to spare (the §1 bug),
//   3. every pixel grid: uniform width, only known characters, and every
//      filled cell 4-connected to the rest (the silent-kill check),
//   4. measured contrast: frame vs paper and tick vs paper clear the
//      house floor (lum = 0.299r + 0.587g + 0.114b, deviceRGB),
//   5. previews/art.png — a sheet of the new art for eyeball QA.
//
//  Prints "SELFTEST PASS" / "SELFTEST FAIL" and exits non-zero on failure.

import AppKit
import SwiftUI

@main
struct DTSelfTest {
    static var passed = 0
    static var failed = 0

    static func main() {
        let src = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        let root = src.deletingLastPathComponent()

        // MARK: 1. The live tasks.json keeps loading.
        do {
            let data = try Data(contentsOf: root.appendingPathComponent("tasks.json"))
            let store = try JSONDecoder().decode(StoreData.self, from: data)
            check("live tasks.json decodes", !store.date.isEmpty)
            check("live tasks carry text",
                  !store.tasks.isEmpty && store.tasks.allSatisfy { !$0.text.isEmpty })
            check("date is yyyy-MM-dd",
                  store.date.count == 10
                  && store.date.allSatisfy { $0 == "-" || $0.isNumber })
        } catch {
            check("live tasks.json decodes — \(error)", false)
        }

        // MARK: 2. Legacy blobs decode tolerantly.
        let legacyTask = #"{"id":"abc","text":"old task"}"#.data(using: .utf8)!
        if let t = try? JSONDecoder().decode(Task.self, from: legacyTask) {
            check("legacy task: id+text only",
                  t.id == "abc" && t.text == "old task" && !t.missed && !t.done)
        } else {
            check("legacy task: id+text only", false)
        }

        let legacyStore = #"{"date":"2026-01-01","tasks":[{"id":"a","text":"x"}]}"#
            .data(using: .utf8)!
        if let s = try? JSONDecoder().decode(StoreData.self, from: legacyStore) {
            check("legacy store: no streak/lastCountedDay",
                  s.streak == 0 && s.lastCountedDay == nil && s.tasks.count == 1)
        } else {
            check("legacy store: no streak/lastCountedDay", false)
        }

        let extraStore = #"{"date":"2026-01-01","tasks":[],"streak":3,"lastCountedDay":"2026-01-01","future":true}"#
            .data(using: .utf8)!
        check("store ignores unknown keys",
              (try? JSONDecoder().decode(StoreData.self, from: extraStore))?.streak == 3)

        // MARK: 3. Hover-clamp geometry (§1): the scaled row must fit inside
        // the scroll view's clip with room to spare.
        let overflow = DTLayout.hoverOverflow
        check(String(format: "hover overflow fits list inset (%.2f <= %.1f)",
                     Double(overflow), Double(DTLayout.listInset)),
              overflow <= DTLayout.listInset)
        check("list inset positive", DTLayout.listInset > 0)
        check("row width sane",
              DTLayout.rowWidth > 300 && DTLayout.rowWidth < DTLayout.panelWidth)

        // MARK: 4. Grid audits: uniform width, known chars, 4-connected.
        let boxPal: [Character: NSColor] =
            ["F": .white, "L": .white, "D": .white, "P": .white, "T": .white]
        auditGrid("checkbox frame 0", PixelArt.boxRows, palette: boxPal)
        for n in 0...3 {
            auditGrid("checkbox frame \(n)", PixelArt.boxFrame(n), palette: boxPal)
        }
        auditGrid("sun", PixelArt.sun, palette: PixelArt.sunPalette)
        auditGrid("cloud", PixelArt.cloud, palette: PixelArt.cloudPalette)
        auditGrid("tick icon", PixelArt.tickIcon, palette: PixelArt.tickIconPalette)
        auditGrid("meadow", PixelArt.meadow, palette: PixelArt.meadowPalette)

        // MARK: 5. Measured contrast floors.
        for (name, tint) in [("open", Theme.sky), ("missed", Theme.berry),
                             ("done", Theme.leaf)] {
            let pal = PixelArt.boxPalette(tint: NSColor(tint))
            let f = lum(pal["F"]!), p = lum(pal["P"]!)
            let l = lum(pal["L"]!), d = lum(pal["D"]!), t = lum(pal["T"]!)
            check(String(format: "\(name): frame vs paper >= 0.20 (%.2f)", Double(abs(f - p))),
                  abs(f - p) >= 0.20)
            check(String(format: "\(name): tick vs paper >= 0.20 (%.2f)", Double(abs(t - p))),
                  abs(t - p) >= 0.20)
            check(String(format: "\(name): lit tier visible (%.2f)", Double(abs(l - f))),
                  abs(l - f) >= 0.10)
            check(String(format: "\(name): shaded tier visible (%.2f)", Double(abs(d - p))),
                  abs(d - p) >= 0.10)
        }
        let mp = PixelArt.meadowPalette
        check(String(format: "meadow: sky vs hills >= 0.20 (%.2f)",
                     Double(abs(lum(mp["S"]!) - lum(mp["H"]!)))),
              abs(lum(mp["S"]!) - lum(mp["H"]!)) >= 0.20)
        check(String(format: "meadow: flowers vs grass >= 0.20 (%.2f)",
                     Double(abs(lum(mp["F"]!) - lum(mp["G"]!)))),
              abs(lum(mp["F"]!) - lum(mp["G"]!)) >= 0.20)

        // MARK: 6. Preview sheet for eyeball QA.
        writePreview(root: root)

        print("DTSelfTest: \(passed) pass / \(failed) fail")
        if failed == 0 { print("SELFTEST PASS") } else { print("SELFTEST FAIL") }
        exit(failed == 0 ? 0 : 1)
    }

    static func check(_ what: String, _ ok: Bool) {
        if ok { passed += 1; print("  ok  \(what)") }
        else { failed += 1; print("  FAIL \(what)") }
    }

    static func lum(_ c: NSColor) -> CGFloat {
        guard let rgb = c.usingColorSpace(.deviceRGB) else { return 0 }
        return 0.299 * rgb.redComponent + 0.587 * rgb.greenComponent
             + 0.114 * rgb.blueComponent
    }

    /// Uniform width, only palette characters, and every filled cell
    /// 4-connected to the first one (the audit that catches silent kills).
    static func auditGrid(_ name: String, _ grid: [String],
                          palette: [Character: NSColor]) {
        let widths = Set(grid.map { $0.count })
        check("\(name): uniform width", widths.count == 1)
        let chars = Set(grid.joined().filter { $0 != "." })
        check("\(name): chars in palette", chars.isSubset(of: Set(palette.keys)))

        let rows = grid.map { Array($0) }
        var seen = Set<Int>()
        var queue: [(Int, Int)] = []
        var total = 0
        var seedPos: (Int, Int)?
        for (y, row) in rows.enumerated() {
            for (x, ch) in row.enumerated() where ch != "." {
                total += 1
                if seedPos == nil { seedPos = (y, x) }
            }
        }
        if let head = seedPos {
            seen.insert(head.0 * 1000 + head.1)
            queue.append(head)
            var i = 0
            while i < queue.count {
                let (y, x) = queue[i]; i += 1
                for (dy, dx) in [(-1, 0), (1, 0), (0, -1), (0, 1)] {
                    let ny = y + dy, nx = x + dx
                    guard ny >= 0, ny < rows.count, nx >= 0, nx < rows[ny].count,
                          rows[ny][nx] != "." else { continue }
                    let k = ny * 1000 + nx
                    if !seen.contains(k) { seen.insert(k); queue.append((ny, nx)) }
                }
            }
        }
        check("\(name): 4-connected (\(total) cells)", seen.count == total)
    }

    /// A sheet of every new asset on the panel backdrop, for vision QA:
    /// the checkbox at rest and mid-tick in all three tints, the three
    /// state icons, and the meadow band.
    static func writePreview(root: URL) {
        let dir = root.appendingPathComponent("previews")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        let W: CGFloat = 430, H: CGFloat = 210
        let scale = 2
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(W) * scale, pixelsHigh: Int(H) * scale,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: Int(W) * scale * 4, bitsPerPixel: 32
        ) else { return }
        rep.size = NSSize(width: W, height: H)
        guard let ctx = NSGraphicsContext(bitmapImageRep: rep) else { return }
        NSGraphicsContext.current = ctx   // NSImage.draw targets the CURRENT context.
        let g = ctx.cgContext
        g.interpolationQuality = .none
        g.setFillColor(NSColor(Theme.bgMid).cgColor)
        g.fill(CGRect(x: 0, y: 0, width: W, height: H))

        func draw(_ img: NSImage, x: CGFloat, y: CGFloat, w: CGFloat, h: CGFloat) {
            img.draw(in: CGRect(x: x, y: y, width: w, height: h))
        }

        // Checkboxes, 36pt (2x display size): open / missed / done at rest,
        // then the done tick walking in, stroke by stroke.
        let tints: [(String, PixelCheckBox.Tint)] =
            [("open", .open), ("missed", .missed), ("done", .done)]
        var x: CGFloat = 16
        let rowY: CGFloat = H - 60
        for (name, t) in tints {
            let imgs = checkboxFrames(t)
            draw(imgs[0], x: x, y: rowY, w: 36, h: 36)
            x += 46
            draw(imgs[3], x: x, y: rowY, w: 36, h: 36)   // done-at-rest look
            x += 46
            if name == "done" {
                for n in [1, 2] {
                    draw(imgs[n], x: x, y: rowY, w: 36, h: 36)
                    x += 46
                }
            }
        }

        // State icons at 28pt.
        let iconY: CGFloat = H - 116
        x = 16
        draw(PixelArt.cached("sun", PixelArt.sun, palette: PixelArt.sunPalette, pointWidth: 14),
             x: x, y: iconY, w: 28, h: 28); x += 40
        draw(PixelArt.cached("cloud", PixelArt.cloud, palette: PixelArt.cloudPalette, pointWidth: 14),
             x: x, y: iconY, w: 28, h: 28); x += 40
        draw(PixelArt.cached("tick", PixelArt.tickIcon, palette: PixelArt.tickIconPalette, pointWidth: 14),
             x: x, y: iconY, w: 28, h: 28)

        // The meadow band at display size.
        draw(PixelArt.cached("meadow", PixelArt.meadow, palette: PixelArt.meadowPalette,
                             pointWidth: DTLayout.meadowWidth),
             x: (W - DTLayout.meadowWidth) / 2, y: 24,
             w: DTLayout.meadowWidth, h: DTLayout.meadowHeight)

        if let data = rep.representation(using: .png, properties: [:]) {
            try? data.write(to: dir.appendingPathComponent("art.png"))
            print("  preview: previews/art.png")
        }
    }

    /// The same frames PixelCheckBox draws, for the sheet only.
    static func checkboxFrames(_ t: PixelCheckBox.Tint) -> [NSImage] {
        let color: NSColor = {
            switch t {
            case .open:   return NSColor(Theme.sky)
            case .missed: return NSColor(Theme.berry)
            case .done:   return NSColor(Theme.leaf)
            }
        }()
        let pal = PixelArt.boxPalette(tint: color)
        return (0..<4).map { n in
            PixelArt.cached("box-\(t)-\(n)", PixelArt.boxFrame(n),
                            palette: pal, pointWidth: 18)
        }
    }
}
#endif