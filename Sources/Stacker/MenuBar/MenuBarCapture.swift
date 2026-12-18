import AppKit
import ScreenCaptureKit
import StackerCore

/// One capture of the menu bar strip, cropped per item. Items pushed off-screen can't be captured;
/// callers keep their last good snapshot for those.
actor MenuBarCapturer {
    func capture(items: [DiscoveredItem], scale: CGFloat) async -> [ItemKeyed<CGImage>] {
        let visible = items.filter(\.isOnScreen)
        guard !visible.isEmpty, CGPreflightScreenCaptureAccess(),
              let content = try? await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true),
              let display = content.displays.first(where: { $0.displayID == CGMainDisplayID() }) ?? content.displays.first
        else { return [] }

        let barHeight = min(max(visible.map { $0.frame.maxY }.max() ?? 0, 24).rounded(.up) + 1, 60)
        let config = SCStreamConfiguration()
        config.sourceRect = CGRect(x: 0, y: 0, width: CGFloat(display.width), height: barHeight)
        config.width = Int(CGFloat(display.width) * scale)
        config.height = Int(barHeight * scale)
        config.showsCursor = false
        config.pixelFormat = kCVPixelFormatType_32BGRA
        let filter = SCContentFilter(display: display, excludingWindows: [])
        guard let strip = try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config) else { return [] }

        return visible.compactMap { item in
            let r = CGRect(x: item.frame.minX * scale, y: item.frame.minY * scale,
                           width: item.frame.width * scale, height: item.frame.height * scale).integral
            guard let crop = strip.cropping(to: r) else { return nil }
            return ItemKeyed(key: item.key, value: crop)
        }
    }
}

struct ItemKeyed<T>: @unchecked Sendable {
    let key: ItemKey
    let value: T
}
