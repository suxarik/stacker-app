// Renders the app icon: a stack of three rounded layers on a blue gradient squircle.
// Usage: swift Scripts/make_icon.swift <output.icns>
import AppKit

func render(_ px: Int) -> Data {
    let s = CGFloat(px)
    let img = NSImage(size: NSSize(width: s, height: s))
    img.lockFocus()
    let inset = s * 0.055
    let body = NSRect(x: inset, y: inset, width: s - 2 * inset, height: s - 2 * inset)
    let squircle = NSBezierPath(roundedRect: body, xRadius: s * 0.225, yRadius: s * 0.225)
    NSGradient(colors: [NSColor(red: 0.36, green: 0.56, blue: 1.0, alpha: 1), NSColor(red: 0.16, green: 0.22, blue: 0.82, alpha: 1)])!
        .draw(in: squircle, angle: -90)
    let w = s * 0.52, h = s * 0.14, x = (s - w) / 2
    for (i, alpha) in [0.45, 0.7, 1.0].enumerated() {
        let r = NSRect(x: x + CGFloat(2 - i) * s * 0.0, y: s * (0.27 + 0.17 * CGFloat(i)), width: w, height: h)
        NSColor.white.withAlphaComponent(alpha).setFill()
        NSBezierPath(roundedRect: r, xRadius: h / 2.4, yRadius: h / 2.4).fill()
    }
    img.unlockFocus()
    return NSBitmapImageRep(data: img.tiffRepresentation!)!.representation(using: .png, properties: [:])!
}

let out = URL(fileURLWithPath: CommandLine.arguments[1])
let set = out.deletingPathExtension().appendingPathExtension("iconset")
try? FileManager.default.removeItem(at: set)
try FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)
for base in [16, 32, 128, 256, 512] {
    try render(base).write(to: set.appendingPathComponent("icon_\(base)x\(base).png"))
    try render(base * 2).write(to: set.appendingPathComponent("icon_\(base)x\(base)@2x.png"))
}
let p = Process()
p.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
p.arguments = ["-c", "icns", set.path, "-o", out.path]
try p.run(); p.waitUntilExit()
try? FileManager.default.removeItem(at: set)
