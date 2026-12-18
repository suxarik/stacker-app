import AppKit
import StackerCore

// Debug helpers:
//   Stacker --dump-items            list the menu bar items found through Accessibility
//   Stacker --dump-icons <dir>      also capture them and write raw + processed PNGs into <dir>
let args = CommandLine.arguments

func writePNG(_ image: CGImage, to url: URL) {
    let rep = NSBitmapImageRep(cgImage: image)
    try? rep.representation(using: .png, properties: [:])?.write(to: url)
}

if args.contains("--dump-items") || args.contains("--dump-icons") {
    let t0 = Date()
    let items = MenuBarScanner.scan(excluding: -1)
    print(String(format: "scan took %.0f ms, trusted=%@", Date().timeIntervalSince(t0) * 1000, AXIsProcessTrusted() ? "yes" : "NO"))
    for item in items {
        let f = item.frame
        print(String(format: "x=%7.1f w=%5.1f  onScreen=%@  %@  [%@]", f.minX, f.width, item.isOnScreen ? "y" : "n", item.displayName, item.key.description))
    }
    if let i = args.firstIndex(of: "--dump-icons"), i + 1 < args.count {
        let dir = URL(fileURLWithPath: args[i + 1], isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let scale = NSScreen.screens.first?.backingScaleFactor ?? 2
        Task {
            let crops = await MenuBarCapturer().capture(items: items, scale: scale)
            print("captured", crops.count, "of", items.filter(\.isOnScreen).count, "visible items")
            for (n, c) in crops.enumerated() {
                let name = String(format: "%02d", n)
                writePNG(c.value, to: dir.appendingPathComponent("\(name)-raw.png"))
                if let snap = IconProcessing.process(c.value, scale: scale),
                   let cg = snap.image.cgImage(forProposedRect: nil, context: nil, hints: nil) {
                    writePNG(cg, to: dir.appendingPathComponent("\(name)-icon.png"))
                    print(name, c.key.description, snap.isTemplate ? "template" : "color", snap.image.size)
                } else {
                    print(name, c.key.description, "no icon extracted")
                }
            }
            exit(0)
        }
        RunLoop.main.run()
    }
    exit(0)
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let controller = AppController()
    app.delegate = controller
    app.setActivationPolicy(.accessory)
    withExtendedLifetime(controller) { app.run() }
}
