import AppKit

struct ItemSnapshot: Equatable {
    let image: NSImage
    /// Monochrome artwork: rendered as a mask in the current text colour so it reads in any appearance.
    let isTemplate: Bool
    let fingerprint: UInt64

    static func == (l: ItemSnapshot, r: ItemSnapshot) -> Bool { l.fingerprint == r.fingerprint }
}

/// Turns a crop of the menu bar (icon over the translucent bar) into a clean icon with transparency.
///
/// The bar behind an icon is a smooth colour, so we estimate it from the crop's border, then treat
/// "distance from the background" as opacity. Monochrome icons (the common case) become a pure alpha
/// mask, which later renders in whatever text colour fits the surrounding UI.
enum IconProcessing {
    static func process(_ cg: CGImage, scale: CGFloat) -> ItemSnapshot? {
        let w = cg.width, h = cg.height
        guard w >= 4, h >= 4 else { return nil }
        var px = [UInt8](repeating: 0, count: w * h * 4)
        let drawn: Bool = px.withUnsafeMutableBytes { buf in
            guard let ctx = CGContext(
                data: buf.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return false }
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        guard drawn else { return nil }

        // Background = per-channel median of the border ring.
        var ring: [[Int]] = [[], [], []]
        func addBorder(_ x: Int, _ y: Int) { let i = (y * w + x) * 4; for c in 0..<3 { ring[c].append(Int(px[i + c])) } }
        let ringW = max(1, w / 12), ringH = max(1, h / 12)
        for y in 0..<h { for x in 0..<w where x < ringW || x >= w - ringW || y < ringH || y >= h - ringH { addBorder(x, y) } }
        let bg = ring.map { v -> Double in let s = v.sorted(); return Double(s[s.count / 2]) }

        func diff(_ i: Int) -> (Double, Double, Double) {
            (Double(px[i]) - bg[0], Double(px[i + 1]) - bg[1], Double(px[i + 2]) - bg[2])
        }

        // Strongest foreground pixel defines the colour axis.
        var maxD = 0.0, far = 0
        for p in 0..<(w * h) {
            let (r, g, b) = diff(p * 4)
            let d = (r * r + g * g + b * b).squareRoot()
            if d > maxD { maxD = d; far = p * 4 }
        }
        guard maxD >= 28 else { return nil }   // nothing but background

        let (ar, ag, ab) = diff(far)
        let fgChroma = max(px[far], px[far + 1], px[far + 2]) - min(px[far], px[far + 1], px[far + 2])
        // Judge colour only on the clearly-foreground pixels; wallpaper texture elsewhere shouldn't matter.
        var sampled = 0, aligned = 0
        for p in 0..<(w * h) {
            let (r, g, b) = diff(p * 4)
            let d = (r * r + g * g + b * b).squareRoot()
            if d > 0.6 * maxD {
                sampled += 1
                if (r * ar + g * ag + b * ab) / (d * maxD) > 0.85 { aligned += 1 }
            }
        }
        let mono = sampled > 0 && Double(aligned) / Double(sampled) > 0.85 && fgChroma < 60

        func smooth(_ x: Double, _ lo: Double, _ hi: Double) -> Double {
            let t = min(max((x - lo) / (hi - lo), 0), 1)
            return t * t * (3 - 2 * t)
        }

        // Build premultiplied RGBA + bounding box.
        var out = [UInt8](repeating: 0, count: w * h * 4)
        var minX = w, maxX = -1, minY = h, maxY = -1
        for y in 0..<h {
            for x in 0..<w {
                let i = (y * w + x) * 4
                let (r, g, b) = diff(i)
                var a: Double
                if mono {
                    a = smooth((r * ar + g * ag + b * ab) / (maxD * maxD), 0.38, 0.8)
                } else {
                    a = smooth((r * r + g * g + b * b).squareRoot() / maxD, 0.32, 0.7)
                }
                if a < 0.04 { continue }
                if mono {
                    out[i + 3] = UInt8(a * 255)               // black, alpha only
                } else {
                    for c in 0..<3 { out[i + c] = UInt8(min(max(Double(px[i + c]) - (1 - a) * bg[c], 0), a * 255)) }
                    out[i + 3] = UInt8(a * 255)
                }
            }
        }

        // Drop specks: connected blobs of strong alpha smaller than a few pixels are wallpaper noise.
        var seen = [Bool](repeating: false, count: w * h)
        var clipped = false
        for start in 0..<(w * h) where !seen[start] && out[start * 4 + 3] > 77 {
            var stack = [start], blob: [Int] = []
            seen[start] = true
            while let p = stack.popLast() {
                blob.append(p)
                let x = p % w, y = p / w
                for (dx, dy) in [(1, 0), (-1, 0), (0, 1), (0, -1), (1, 1), (-1, -1), (1, -1), (-1, 1)] {
                    let nx = x + dx, ny = y + dy
                    guard nx >= 0, nx < w, ny >= 0, ny < h else { continue }
                    let q = ny * w + nx
                    if !seen[q], out[q * 4 + 3] > 77 { seen[q] = true; stack.append(q) }
                }
            }
            if blob.count < max(6, (w * h) / 200) {
                for p in blob { for c in 0..<4 { out[p * 4 + c] = 0 } }
                continue
            }
            // Ink on the crop's left/right edge belongs to a neighbouring icon (thin sliver) or means the glyph itself
            // is cut off (the crop and the icon were out of step while the bar was rearranging).
            let xs = blob.map { $0 % w }
            let bx0 = xs.min() ?? 0, bx1 = xs.max() ?? 0
            if bx0 == 0 || bx1 == w - 1 {
                if bx1 - bx0 + 1 < w * 2 / 5 {
                    for p in blob { for c in 0..<4 { out[p * 4 + c] = 0 } }
                } else {
                    clipped = true
                }
            }
        }
        if clipped { return nil }
        for y in 0..<h {
            for x in 0..<w where out[(y * w + x) * 4 + 3] > 77 {
                minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y)
            }
        }
        guard maxX >= minX, maxY >= minY else { return nil }

        // Fingerprint = 8×8 average-hash of the matted artwork (bit set where a cell is brighter/denser than the
        // average), so wallpaper shifts and capture noise flip at most a few bits. Compare with a tolerance.
        let bw = maxX - minX + 1, bh = maxY - minY + 1
        var sums = [Double](repeating: 0, count: 64), counts = [Double](repeating: 0, count: 64)
        for y in minY...maxY {
            for x in minX...maxX {
                let i = (y * w + x) * 4
                let a = Double(out[i + 3]) / 255
                let value = mono ? a : (0.3 * Double(out[i]) + 0.59 * Double(out[i + 1]) + 0.11 * Double(out[i + 2])) / 255 * a + a
                let cell = min(7, (y - minY) * 8 / bh) * 8 + min(7, (x - minX) * 8 / bw)
                sums[cell] += value
                counts[cell] += 1
            }
        }
        let means = (0..<64).map { counts[$0] > 0 ? sums[$0] / counts[$0] : 0 }
        let average = means.reduce(0, +) / 64
        var hash: UInt64 = 0
        for (i, m) in means.enumerated() where m > average { hash |= 1 << UInt64(i) }

        let image: CGImage? = out.withUnsafeMutableBytes { buf in
            CGContext(data: buf.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)?
                .makeImage()
        }
        guard let image,
              let cropped = image.cropping(to: CGRect(x: minX, y: minY, width: maxX - minX + 1, height: maxY - minY + 1))
        else { return nil }
        let ns = NSImage(cgImage: cropped, size: NSSize(width: CGFloat(cropped.width) / scale, height: CGFloat(cropped.height) / scale))
        ns.isTemplate = mono
        return ItemSnapshot(image: ns, isTemplate: mono, fingerprint: hash)
    }
}
