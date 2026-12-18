import AppKit
import ApplicationServices
import StackerCore

/// Wraps an AXUIElement so it can be stored in Hashable/Sendable value types.
struct AXBox: Hashable, @unchecked Sendable {
    let element: AXUIElement
    static func == (l: AXBox, r: AXBox) -> Bool { CFEqual(l.element, r.element) }
    func hash(into h: inout Hasher) { h.combine(CFHash(element)) }
}

/// A third-party menu bar item we can group.
struct DiscoveredItem: Identifiable, Hashable {
    let key: ItemKey
    let pid: pid_t
    /// Global display coordinates, origin top-left of the primary display.
    let frame: CGRect
    let appName: String
    let bundleID: String?
    /// AX description/title – only meaningful for apps with several items.
    let detail: String
    /// Everything textual AX tells us; used to notice changes while the item is hidden.
    let axText: String
    let isOneOfMany: Bool
    /// Drawn by macOS itself (Control Center modules, clock…). Never groupable, never hidden.
    var isSystem = false
    let element: AXBox
    var id: ItemKey { key }

    var displayName: String {
        guard isOneOfMany else { return appName }
        let d = detail.isEmpty ? key.title : detail
        return d.isEmpty ? appName : "\(appName) – \(d)"
    }

    /// Inside the visible menu bar of the primary display (hidden items sit off-screen).
    var isOnScreen: Bool {
        let w = NSScreen.screens.first?.frame.width ?? 0
        return frame.minX >= 0 && frame.maxX <= w && frame.minY > -1 && frame.minY < 60
    }
}

/// Finds menu bar items through the Accessibility API (`AXExtrasMenuBar`).
/// On recent macOS versions individual status items are no longer separate windows, so this is the
/// only route that works for every app, and it gives exact frames plus an `AXPress` action.
enum MenuBarScanner {
    /// Apps that had no menu bar items; skipped for a while because probing them over IPC is the slow part.
    private static var noExtras: [pid_t: Date] = [:]
    /// Apps that have ever shown an item. A hidden app exposes none, so it must never be skipped.
    private static var everHadItems = Set<pid_t>()
    private static let lock = NSLock()
    private static let recheckAfter: TimeInterval = 20

    private static func recentlyEmpty(_ pid: pid_t) -> Bool {
        lock.lock(); defer { lock.unlock() }
        if everHadItems.contains(pid) { return false }
        if let t = noExtras[pid], Date().timeIntervalSince(t) < recheckAfter { return true }
        return false
    }

    private static func markEmpty(_ pid: pid_t) { lock.lock(); noExtras[pid] = Date(); lock.unlock() }
    private static func markActive(_ pid: pid_t) { lock.lock(); noExtras[pid] = nil; everHadItems.insert(pid); lock.unlock() }

    static func scan(excluding ownPID: pid_t = getpid(), includeSystem: Bool = false) -> [DiscoveredItem] {
        guard AXIsProcessTrusted() else { return [] }
        var out: [DiscoveredItem] = []
        for app in NSWorkspace.shared.runningApplications where app.processIdentifier != ownPID {
            let isSystem = app.localizedName == "MenuBarAgent" || app.bundleIdentifier?.contains("MenuBarAgent") == true
            if isSystem && !includeSystem { continue }
            if recentlyEmpty(app.processIdentifier) { continue }
            let appEl = AXUIElementCreateApplication(app.processIdentifier)
            AXUIElementSetMessagingTimeout(appEl, 0.2)
            guard let bar = attribute(appEl, "AXExtrasMenuBar"),
                  let kids = attribute(bar as! AXUIElement, kAXChildrenAttribute) as? [AXUIElement], !kids.isEmpty
            else { markEmpty(app.processIdentifier); continue }
            markActive(app.processIdentifier)

            let owner = app.bundleIdentifier ?? app.localizedName ?? "pid\(app.processIdentifier)"
            for (i, el) in kids.enumerated() {
                AXUIElementSetMessagingTimeout(el, 0.2)
                guard let frame = frame(of: el), frame.width > 0 else { continue }
                let ident = attribute(el, "AXIdentifier") as? String ?? ""
                let desc = attribute(el, kAXDescriptionAttribute) as? String ?? ""
                let title = attribute(el, kAXTitleAttribute) as? String ?? ""
                let help = attribute(el, kAXHelpAttribute) as? String ?? ""
                let many = kids.count > 1
                let keyTitle = !many ? "" : (ident.isEmpty ? "#\(i)" : ident)
                out.append(DiscoveredItem(
                    key: ItemKey(owner: owner, title: keyTitle),
                    pid: app.processIdentifier, frame: frame,
                    appName: app.localizedName ?? owner, bundleID: app.bundleIdentifier,
                    detail: desc.isEmpty ? title : desc,
                    axText: [ident, desc, title, help].joined(separator: "\u{1F}"),
                    isOneOfMany: many, isSystem: isSystem, element: AXBox(element: el)
                ))
            }
        }
        return out.sorted { $0.frame.minX < $1.frame.minX }
    }

    private static func attribute(_ el: AXUIElement, _ name: String) -> CFTypeRef? {
        var v: CFTypeRef?
        return AXUIElementCopyAttributeValue(el, name as CFString, &v) == .success ? v : nil
    }

    private static func frame(of el: AXUIElement) -> CGRect? {
        var pos = CGPoint.zero, size = CGSize.zero
        guard let p = attribute(el, kAXPositionAttribute), let s = attribute(el, kAXSizeAttribute),
              AXValueGetValue(p as! AXValue, .cgPoint, &pos), AXValueGetValue(s as! AXValue, .cgSize, &size)
        else { return nil }
        return CGRect(origin: pos, size: size)
    }
}

/// Name + icon for an app given only its owner string (bundle id or process name).
enum AppInfo {
    /// Hidden icons aren't listed by Accessibility, so 'is it there?' is answered by the app being alive.
    static func isRunning(owner: String) -> Bool {
        NSWorkspace.shared.runningApplications.contains { $0.bundleIdentifier == owner || $0.localizedName == owner }
    }

    private static var cache: [String: (name: String, icon: NSImage)] = [:]

    static func resolve(owner: String) -> (name: String, icon: NSImage) {
        if let hit = cache[owner] { return hit }
        var name = owner
        var icon = NSImage(systemSymbolName: "app.dashed", accessibilityDescription: nil) ?? NSImage()
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: owner) {
            name = FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
            icon = NSWorkspace.shared.icon(forFile: url.path)
        } else if let app = NSWorkspace.shared.runningApplications.first(where: { $0.localizedName == owner }) {
            name = app.localizedName ?? owner
            icon = app.icon ?? icon
        }
        cache[owner] = (name, icon)
        return (name, icon)
    }
}
