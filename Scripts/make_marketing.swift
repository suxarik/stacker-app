// Renders the README header and the social-media card from code (no screenshots, so nothing personal ends up in them).
// Usage: swift Scripts/make_marketing.swift docs/images
import AppKit

let outDir = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "docs/images")
try? FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

func color(_ hex: UInt32, _ a: CGFloat = 1) -> NSColor {
    NSColor(red: CGFloat((hex >> 16) & 255) / 255, green: CGFloat((hex >> 8) & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: a)
}

func text(_ s: String, at p: NSPoint, size: CGFloat, weight: NSFont.Weight = .regular, color c: NSColor = .white, width: CGFloat? = nil) {
    let style = NSMutableParagraphStyle()
    style.lineBreakMode = .byWordWrapping
    let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: size, weight: weight), .foregroundColor: c, .paragraphStyle: style]
    let str = NSAttributedString(string: s, attributes: attrs)
    if let width {
        let box = str.boundingRect(with: NSSize(width: width, height: 1000), options: [.usesLineFragmentOrigin])
        str.draw(with: NSRect(x: p.x, y: p.y - box.height + size, width: width, height: box.height), options: [.usesLineFragmentOrigin])
    }
    else { str.draw(at: p) }
}

func symbol(_ name: String, in rect: NSRect, color c: NSColor, weight: NSFont.Weight = .semibold) {
    let cfg = NSImage.SymbolConfiguration(pointSize: rect.height, weight: weight)
    guard let img = NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(cfg) else { return }
    let tinted = NSImage(size: img.size, flipped: false) { r in
        img.draw(in: r); c.set(); r.fill(using: .sourceAtop); return true
    }
    let k = min(rect.width / tinted.size.width, rect.height / tinted.size.height)
    let s = NSSize(width: tinted.size.width * k, height: tinted.size.height * k)
    tinted.draw(in: NSRect(x: rect.midX - s.width / 2, y: rect.midY - s.height / 2, width: s.width, height: s.height))
}

func appIcon(_ r: NSRect) {
    let squircle = NSBezierPath(roundedRect: r, xRadius: r.width * 0.225, yRadius: r.width * 0.225)
    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow(); shadow.shadowColor = .black.withAlphaComponent(0.35); shadow.shadowBlurRadius = r.width * 0.12; shadow.shadowOffset = NSSize(width: 0, height: -r.width * 0.05)
    shadow.set()
    NSGradient(colors: [color(0x5C8FFF), color(0x2938D1)])!.draw(in: squircle, angle: -90)
    NSGraphicsContext.restoreGraphicsState()
    let w = r.width * 0.55, h = r.width * 0.15
    for (i, a) in [0.45, 0.7, 1.0].enumerated() {
        let l = NSRect(x: r.midX - w / 2, y: r.minY + r.width * (0.26 + 0.18 * CGFloat(i)), width: w, height: h)
        NSColor.white.withAlphaComponent(a).setFill()
        NSBezierPath(roundedRect: l, xRadius: h / 2.4, yRadius: h / 2.4).fill()
    }
}

/// Mock menu bar with a highlighted group icon, and the drawer popover hanging from it.
func mock(at origin: NSPoint, scale k: CGFloat) {
    let barW = 640 * k, barH = 52 * k
    let bar = NSRect(x: origin.x, y: origin.y, width: barW, height: barH)
    color(0xFFFFFF, 0.13).setFill()
    NSBezierPath(roundedRect: bar, xRadius: 14 * k, yRadius: 14 * k).fill()
    color(0xFFFFFF, 0.25).setStroke()
    let border = NSBezierPath(roundedRect: bar.insetBy(dx: 0.5, dy: 0.5), xRadius: 14 * k, yRadius: 14 * k); border.lineWidth = 1; border.stroke()

    // system-ish icons, right to left
    let names = ["wifi", "magnifyingglass", "battery.100", "speaker.wave.2.fill"]
    var x = bar.maxX - 36 * k
    symbol("switch.2", in: NSRect(x: x - 14 * k, y: bar.midY - 11 * k, width: 28 * k, height: 22 * k), color: .white.withAlphaComponent(0.9)); x -= 70 * k
    text("Fri 9:41", at: NSPoint(x: x - 78 * k, y: bar.midY - 11 * k), size: 20 * k, weight: .medium, color: .white.withAlphaComponent(0.9)); x -= 150 * k
    // the group icon, highlighted
    let groupRect = NSRect(x: x - 30 * k, y: bar.minY + 7 * k, width: 60 * k, height: barH - 14 * k)
    color(0xFFFFFF, 0.28).setFill()
    NSBezierPath(roundedRect: groupRect, xRadius: 10 * k, yRadius: 10 * k).fill()
    symbol("square.stack.3d.up.fill", in: groupRect.insetBy(dx: 15 * k, dy: 8 * k), color: .white)
    // small PiP inset
    let chip = NSRect(x: groupRect.maxX - 22 * k, y: groupRect.minY - 2 * k, width: 24 * k, height: 18 * k)
    color(0x1B2540).setFill(); NSBezierPath(roundedRect: chip, xRadius: 5 * k, yRadius: 5 * k).fill()
    symbol("bell.fill", in: chip.insetBy(dx: 5 * k, dy: 3 * k), color: color(0xFFD60A))
    color(0x0A84FF).setFill(); NSBezierPath(ovalIn: NSRect(x: groupRect.maxX - 6 * k, y: groupRect.maxY - 12 * k, width: 11 * k, height: 11 * k)).fill()
    let anchorX = groupRect.midX
    x -= 78 * k
    for n in names {
        symbol(n, in: NSRect(x: x - 14 * k, y: bar.midY - 11 * k, width: 28 * k, height: 22 * k), color: .white.withAlphaComponent(0.85))
        x -= 58 * k
    }

    // popover
    let popW = 430 * k, popH = 250 * k
    let pop = NSRect(x: anchorX - popW + 50 * k, y: bar.minY - popH - 22 * k, width: popW, height: popH)
    let shape = NSBezierPath(roundedRect: pop, xRadius: 26 * k, yRadius: 26 * k)
    let arrow = NSBezierPath()
    arrow.move(to: NSPoint(x: anchorX - 16 * k, y: pop.maxY)); arrow.line(to: NSPoint(x: anchorX, y: pop.maxY + 16 * k)); arrow.line(to: NSPoint(x: anchorX + 16 * k, y: pop.maxY)); arrow.close()
    NSGraphicsContext.saveGraphicsState()
    let sh = NSShadow(); sh.shadowColor = .black.withAlphaComponent(0.4); sh.shadowBlurRadius = 30 * k; sh.shadowOffset = NSSize(width: 0, height: -12 * k); sh.set()
    color(0x2B3550, 0.96).setFill(); shape.fill(); arrow.fill()
    NSGraphicsContext.restoreGraphicsState()
    color(0xFFFFFF, 0.18).setStroke(); shape.lineWidth = 1; shape.stroke()

    symbol("square.stack.3d.up.fill", in: NSRect(x: pop.minX + 26 * k, y: pop.maxY - 52 * k, width: 24 * k, height: 24 * k), color: .white.withAlphaComponent(0.75))
    text("Work", at: NSPoint(x: pop.minX + 60 * k, y: pop.maxY - 52 * k), size: 24 * k, weight: .bold)
    symbol("gearshape", in: NSRect(x: pop.maxX - 52 * k, y: pop.maxY - 50 * k, width: 22 * k, height: 22 * k), color: .white.withAlphaComponent(0.6), weight: .regular)

    let tiles: [(String, String, UInt32)] = [("message.fill", "Chat", 0x34C759), ("video.fill", "Meet", 0x0A84FF), ("lock.shield.fill", "VPN", 0xFF9F0A), ("terminal.fill", "Shell", 0x636366)]
    let tw = 82 * k, gap = 14 * k
    let startX = pop.minX + (popW - (4 * tw + 3 * gap)) / 2
    for (i, t) in tiles.enumerated() {
        let r = NSRect(x: startX + CGFloat(i) * (tw + gap), y: pop.minY + 62 * k, width: tw, height: tw)
        color(0xFFFFFF, 0.10).setFill(); NSBezierPath(roundedRect: r, xRadius: 20 * k, yRadius: 20 * k).fill()
        let icon = r.insetBy(dx: 16 * k, dy: 16 * k)
        color(t.2).setFill(); NSBezierPath(roundedRect: icon, xRadius: 12 * k, yRadius: 12 * k).fill()
        symbol(t.0, in: icon.insetBy(dx: 9 * k, dy: 9 * k), color: .white)
        let label = t.1 as NSString
        let size = label.size(withAttributes: [.font: NSFont.systemFont(ofSize: 17 * k, weight: .medium)])
        text(t.1, at: NSPoint(x: r.midX - size.width / 2, y: pop.minY + 30 * k), size: 17 * k, weight: .medium, color: .white.withAlphaComponent(0.9))
    }
}

func canvas(_ w: Int, _ h: Int, _ draw: (NSRect) -> Void) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let rect = NSRect(x: 0, y: 0, width: w, height: h)
    NSGradient(colors: [color(0x0B1020), color(0x15264D), color(0x0E6A86)], atLocations: [0, 0.55, 1], colorSpace: .deviceRGB)!.draw(in: rect, angle: -28)
    // soft glow behind the mock
    NSGradient(colors: [color(0x5C8FFF, 0.30), color(0x5C8FFF, 0)])!.draw(fromCenter: NSPoint(x: rect.maxX * 0.72, y: rect.midY), radius: 0, toCenter: NSPoint(x: rect.maxX * 0.72, y: rect.midY), radius: rect.height * 0.9, options: [])
    draw(rect)
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

// README header, 1600 × 640
try canvas(1600, 640) { r in
    appIcon(NSRect(x: 96, y: r.maxY - 250, width: 150, height: 150))
    text("Stacker", at: NSPoint(x: 96, y: r.maxY - 415), size: 124, weight: .heavy)
    text("Tuck your menu bar icons into tidy drawers.", at: NSPoint(x: 100, y: r.maxY - 478), size: 36, weight: .regular, color: .white.withAlphaComponent(0.85), width: 790)
    for (i, line) in ["Hidden for real – no » overflow", "Groups inside groups", "Changes show up on the group"].enumerated() {
        symbol("checkmark.circle.fill", in: NSRect(x: 100, y: 96 - CGFloat(i) * 38, width: 24, height: 24), color: color(0x64D2FF))
        text(line, at: NSPoint(x: 136, y: 96 - CGFloat(i) * 38), size: 24, weight: .medium, color: .white.withAlphaComponent(0.9))
    }
    mock(at: NSPoint(x: 860, y: 450), scale: 0.98)
}.write(to: outDir.appendingPathComponent("header.png"))

// Social card, 1200 × 627 (LinkedIn recommends 1.91:1)
try canvas(1200, 627) { r in
    appIcon(NSRect(x: 72, y: r.maxY - 220, width: 120, height: 120))
    text("Stacker", at: NSPoint(x: 72, y: r.maxY - 360), size: 100, weight: .heavy)
    text("A drawer for your Mac's menu bar icons.", at: NSPoint(x: 76, y: r.maxY - 440), size: 34, weight: .regular, color: .white.withAlphaComponent(0.88), width: 520)
    text("Free · open source · macOS 14+", at: NSPoint(x: 76, y: 52), size: 24, weight: .medium, color: color(0x64D2FF))
    mock(at: NSPoint(x: 590, y: 400), scale: 0.88)
}.write(to: outDir.appendingPathComponent("social-card.png"))
print("wrote header.png and social-card.png to \(outDir.path)")
