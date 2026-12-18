import AppKit
import ApplicationServices

/// Switches other apps' menu bar icons on and off the way a person would: System Settings →
/// Control Center → Menu Bar → "Allow in the Menu Bar". A switched-off app has no icon at all – no gap,
/// no overflow `»` – and its menu can still be opened through Accessibility, which is what the drawer does.
///
/// System Settings is driven through Accessibility, started in the background and closed again when Stacker was the one
/// that started it. Needs the Accessibility permission.
enum MenuBarVisibility {
    struct Outcome: Sendable {
        /// Apps whose switch Stacker actually turned (not ones that were already in the requested state).
        var flipped: [String: Bool] = [:]
        /// Every app row found, with its current state after the run.
        var states: [String: Bool] = [:]
        /// Requested apps that have no row in the list (not running, or macOS doesn't list them).
        var missing: Set<String> = []
        var error: String?
    }

    private static let settingsID = "com.apple.systempreferences"
    private static let paneURL = "x-apple.systempreferences:com.apple.ControlCenter-Settings.extension"
    private static let heading = "Allow in the Menu Bar"

    /// `desired[name] = true` allows the app in the menu bar, `false` hides it. Names are the ones System Settings shows.
    static func apply(_ desired: [String: Bool]) async -> Outcome {
        await Task.detached(priority: .userInitiated) { run(desired) }.value
    }

    // MARK: Implementation (blocking; runs off the main thread)

    private struct Row {
        let name: String
        let toggle: AXUIElement
    }

    private static func run(_ desired: [String: Bool]) -> Outcome {
        var outcome = Outcome()
        let alreadyRunning = settingsApp() != nil
        if !alreadyRunning { launchSettings() }
        defer {
            if !alreadyRunning { settingsApp()?.terminate() }
        }

        var rows: [Row] = []
        let deadline = Date().addingTimeInterval(alreadyRunning ? 12 : 20)
        var lastNav = Date.distantPast
        while Date() < deadline {
            guard let app = settingsApp() else { usleep(250_000); continue }
            let root = AXUIElementCreateApplication(app.processIdentifier)
            let flat = flatten(root)
            if let start = flat.firstIndex(where: { $0.role == "AXHeading" && $0.text == heading }) {
                rows = parseRows(flat, from: start)
                if !rows.isEmpty { break }
            } else if Date().timeIntervalSince(lastNav) > 1.2 {
                lastNav = Date()
                if alreadyRunning { openPane() }
                // The pane URL sometimes lands on the sidebar only; the "Menu Bar" entry gets us the rest of the way.
                if let button = findButton(root, title: "Menu Bar") { AXUIElementPerformAction(button, kAXPressAction as CFString) }
            }
            usleep(300_000)
        }
        guard !rows.isEmpty else {
            outcome.error = "Couldn't read System Settings → Menu Bar. Check that Stacker has Accessibility access."
            return outcome
        }

        for row in rows { outcome.states[row.name] = isOn(row.toggle) }
        for (name, allow) in desired {
            guard let row = rows.first(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) else {
                outcome.missing.insert(name)
                continue
            }
            if isOn(row.toggle) != allow {
                AXUIElementPerformAction(row.toggle, kAXPressAction as CFString)
                usleep(500_000)
                if isOn(row.toggle) == allow { outcome.flipped[name] = allow }
                else { outcome.error = "System Settings didn't switch \(name) \(allow ? "on" : "off")." }
            }
            outcome.states[row.name] = isOn(row.toggle)
        }
        return outcome
    }

    private static func settingsApp() -> NSRunningApplication? {
        NSWorkspace.shared.runningApplications.first { $0.bundleIdentifier == settingsID }
    }

    private static func launchSettings() { openPane() }

    /// `-g` keeps it in the background, `-j` launches it hidden.
    private static func openPane() {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        p.arguments = ["-g", "-j", paneURL]
        try? p.run()
        p.waitUntilExit()
    }

    private static func attr(_ e: AXUIElement, _ a: String) -> CFTypeRef? {
        var v: CFTypeRef?
        return AXUIElementCopyAttributeValue(e, a as CFString, &v) == .success ? v : nil
    }

    private struct Node { let role: String; let text: String; let element: AXUIElement }

    private static func flatten(_ root: AXUIElement) -> [Node] {
        var out: [Node] = []
        func walk(_ e: AXUIElement, _ depth: Int) {
            let role = attr(e, kAXRoleAttribute) as? String ?? ""
            if role == "AXStaticText" || role == "AXHeading" {
                let text = (attr(e, kAXValueAttribute) as? String) ?? (attr(e, kAXTitleAttribute) as? String)
                    ?? (attr(e, kAXDescriptionAttribute) as? String) ?? ""
                out.append(Node(role: role, text: text, element: e))
            } else if role == "AXCheckBox" {
                out.append(Node(role: role, text: "", element: e))
            }
            guard depth < 18, let kids = attr(e, kAXChildrenAttribute) as? [AXUIElement] else { return }
            for k in kids { walk(k, depth + 1) }
        }
        walk(root, 0)
        return out
    }

    /// Every "App name" label in the list is followed by its switch.
    private static func parseRows(_ flat: [Node], from start: Int) -> [Row] {
        var rows: [Row] = []
        var pendingName: String?
        for node in flat[(start + 1)...] {
            switch node.role {
            case "AXHeading": return rows   // next section
            case "AXStaticText": if !node.text.isEmpty { pendingName = node.text }
            case "AXCheckBox":
                if let name = pendingName { rows.append(Row(name: name, toggle: node.element)); pendingName = nil }
            default: break
            }
        }
        return rows
    }

    private static func isOn(_ toggle: AXUIElement) -> Bool {
        if let n = attr(toggle, kAXValueAttribute) as? NSNumber { return n.intValue == 1 }
        return false
    }

    private static func findButton(_ e: AXUIElement, title: String, depth: Int = 0) -> AXUIElement? {
        if (attr(e, kAXRoleAttribute) as? String) == "AXButton" {
            let t = (attr(e, kAXTitleAttribute) as? String) ?? (attr(e, kAXDescriptionAttribute) as? String) ?? ""
            if t == title { return e }
        }
        guard depth < 16, let kids = attr(e, kAXChildrenAttribute) as? [AXUIElement] else { return nil }
        for k in kids { if let f = findButton(k, title: title, depth: depth + 1) { return f } }
        return nil
    }
}
