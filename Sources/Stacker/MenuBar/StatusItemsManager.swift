import AppKit
import StackerCore

enum DividerState { case expanded, collapsed }

/// Owns every NSStatusItem Stacker puts in the menu bar:
///
///     [ hidden zone ] [divider] [Stacker ⌃] [group 1] [group 2] …  [other apps] [system]
///
/// Anything physically left of the divider is pushed off-screen when the divider collapses
/// (it becomes 10 000 pt wide) – that's how grouped apps disappear from the bar.
/// If Stacker quits or crashes the divider vanishes and every icon is back, so the failure mode is safe.
@MainActor
final class StatusItemsManager: NSObject {
    var onGroupClick: ((UUID, NSStatusBarButton) -> Void)?
    var onToggleReveal: (() -> Void)?
    var contextMenu: (() -> NSMenu)?

    private(set) var dividerState: DividerState = .expanded
    private var divider: NSStatusItem?
    private var menuItem: NSStatusItem?
    private var groupItems: [UUID: NSStatusItem] = [:]
    private var groupSymbols: [UUID: String] = [:]
    private var groupNames: [UUID: String] = [:]
    private var lastRebuild = Date.distantPast

    private static let collapsedLength: CGFloat = 10_000
    private static let expandedLength: CGFloat = 8

    // MARK: Building

    func rebuild(groups: [ItemGroup]) {
        teardown()
        lastRebuild = Date()

        // Preferred positions are ordinal on current macOS: 1 = right next to Control Center, 2 = next one left…
        // Groups and the divider start at the right edge (always on-screen); arranging drags the divider left.
        // Layout, left → right: divider, g1 … gn, (menu), system items.
        let n = groups.count
        var positions: [String: Double] = [:]
        if groups.isEmpty { positions["stacker.menu"] = 1 }
        for (i, g) in groups.enumerated() { positions[Self.name(for: g.id)] = Double(n - i) }
        positions["stacker.divider"] = Double(n + 1)
        for (name, pos) in positions {
            UserDefaults.standard.set(pos, forKey: "NSStatusItem Preferred Position \(name)")
            UserDefaults.standard.set(true, forKey: "NSStatusItem Visible \(name)")
        }

        // Create right-most first.
        for g in groups.reversed() {
            let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
            item.autosaveName = Self.name(for: g.id)
            configure(item.button, identifier: g.id.uuidString)
            groupItems[g.id] = item
            groupSymbols[g.id] = g.symbol
            groupNames[g.id] = g.name
            setIcon(for: g.id, image: nil)
        }

        // The Stacker menu item only exists while there are no groups; afterwards the group icons carry the
        // same actions in their right-click menu, which saves precious menu bar space.
        if groups.isEmpty {
            let menu = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
            menu.autosaveName = "stacker.menu"
            configure(menu.button, identifier: "menu")
            menuItem = menu
        }

        let div = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        div.autosaveName = "stacker.divider"
        div.button?.isEnabled = false
        divider = div

        applyDividerState()
    }

    private func teardown() {
        for item in groupItems.values { NSStatusBar.system.removeStatusItem(item) }
        groupItems.removeAll()
        if let menuItem { NSStatusBar.system.removeStatusItem(menuItem) }
        if let divider { NSStatusBar.system.removeStatusItem(divider) }
        menuItem = nil
        divider = nil
    }

    private func configure(_ button: NSStatusBarButton?, identifier: String) {
        guard let button else { return }
        button.identifier = NSUserInterfaceItemIdentifier(identifier)
        button.target = self
        button.action = #selector(clicked(_:))
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        button.imagePosition = .imageOnly
    }

    private static func name(for id: UUID) -> String { "stacker.group.\(id.uuidString)" }

    // MARK: Divider

    func setDivider(_ state: DividerState) {
        dividerState = state
        applyDividerState()
    }

    private func applyDividerState() {
        switch dividerState {
        case .expanded:
            divider?.length = Self.expandedLength
            divider?.button?.image = Self.dividerImage
            menuItem?.button?.image = Self.symbol("chevron.right.2", 12, "Hide grouped icons")
            menuItem?.button?.toolTip = "Stacker – click to hide grouped icons"
        case .collapsed:
            divider?.button?.image = nil
            divider?.length = Self.collapsedLength
            menuItem?.button?.image = Self.symbol("chevron.left.2", 12, "Show grouped icons")
            menuItem?.button?.toolTip = "Stacker – click to reveal grouped icons"
        }
    }

    private static var dividerImage: NSImage {
        let img = NSImage(size: NSSize(width: 6, height: 16), flipped: false) { rect in
            NSColor.black.withAlphaComponent(0.45).setFill()
            NSBezierPath(roundedRect: NSRect(x: 2.25, y: 1, width: 1.5, height: 14), xRadius: 0.75, yRadius: 0.75).fill()
            return true
        }
        img.isTemplate = true
        return img
    }

    // MARK: Geometry

    /// Frame of the divider in global top-left coordinates (same space as Accessibility frames).
    func dividerFrame() -> CGRect? { cgFrame(of: divider) }

    /// True unless macOS re-ordered us so the divider is no longer left of the Stacker menu item and every group item.
    func isOrderValid() -> Bool {
        guard let d = cgFrame(of: divider), d.width < 200 else { return true }
        let others = ([menuItem] + groupItems.values.map { Optional($0) }).compactMap { cgFrame(of: $0) }
        return others.allSatisfy { d.maxX <= $0.minX + 1 }
    }

    /// Divider + group items + (menu item when there are no groups).
    var expectedItemCount: Int {
        (divider?.isVisible == true ? 1 : 0) + groupItems.values.filter(\.isVisible).count + (menuItem?.isVisible == true ? 1 : 0)
    }

    /// Temporarily frees menu bar room while arranging.
    func setGroupItemsVisible(_ visible: Bool) {
        for item in groupItems.values { item.isVisible = visible }
        menuItem?.isVisible = visible
    }

    var canRebuildNow: Bool { Date().timeIntervalSince(lastRebuild) > 5 }

    private func cgFrame(of item: NSStatusItem?) -> CGRect? {
        guard let f = item?.button?.window?.frame, let primary = NSScreen.screens.first else { return nil }
        return CGRect(x: f.minX, y: primary.frame.height - f.maxY, width: f.width, height: f.height)
    }

    // MARK: Icons

    /// `nil` restores the group's symbol; otherwise shows the changed child's icon with an "updated" dot.
    func setIcon(for group: UUID, image: ItemSnapshot?) {
        guard let button = groupItems[group]?.button else { return }
        if let image {
            button.image = Self.flashImage(image)
        } else {
            button.image = Self.symbol(groupSymbols[group] ?? "square.stack.3d.up.fill", 15, groupNames[group])
        }
        button.toolTip = groupNames[group]
    }

    func button(for group: UUID) -> NSStatusBarButton? { groupItems[group]?.button }

    private static func symbol(_ name: String, _ size: CGFloat, _ description: String?) -> NSImage? {
        let cfg = NSImage.SymbolConfiguration(pointSize: size, weight: .regular)
        let img = NSImage(systemSymbolName: name, accessibilityDescription: description)?.withSymbolConfiguration(cfg)
        img?.isTemplate = true
        return img
    }

    private static func flashImage(_ snap: ItemSnapshot) -> NSImage {
        let src = snap.image
        let maxH: CGFloat = 16, maxW: CGFloat = 30
        let k = min(maxH / max(src.size.height, 1), maxW / max(src.size.width, 1), 1.5)
        let iconSize = NSSize(width: src.size.width * k, height: src.size.height * k)
        let canvas = NSSize(width: iconSize.width + 4, height: 18)
        return NSImage(size: canvas, flipped: false) { rect in
            let iconRect = NSRect(x: 0, y: (rect.height - iconSize.height) / 2, width: iconSize.width, height: iconSize.height)
            if snap.isTemplate {
                let tinted = NSImage(size: iconSize, flipped: false) { r in
                    src.draw(in: r)
                    NSColor.labelColor.set()
                    r.fill(using: .sourceAtop)
                    return true
                }
                tinted.draw(in: iconRect)
            } else {
                src.draw(in: iconRect)
            }
            let dot = NSRect(x: rect.width - 6, y: rect.height - 6, width: 6, height: 6)
            NSColor.systemBlue.setFill()
            NSBezierPath(ovalIn: dot).fill()
            return true
        }
    }

    // MARK: Actions

    @objc private func clicked(_ sender: NSStatusBarButton) {
        let isRight = NSApp.currentEvent?.type == .rightMouseUp
            || NSApp.currentEvent?.modifierFlags.contains(.control) == true
        let id = sender.identifier?.rawValue ?? ""
        if isRight, let menu = contextMenu?() {
            let host = id == "menu" ? menuItem : groupItems.values.first { $0.button === sender }
            host?.menu = menu
            sender.performClick(nil)
            host?.menu = nil
            return
        }
        if id == "menu" {
            onToggleReveal?()
        } else if let gid = UUID(uuidString: id) {
            onGroupClick?(gid, sender)
        }
    }
}
