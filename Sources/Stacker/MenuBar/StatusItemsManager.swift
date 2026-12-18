import AppKit
import StackerCore

/// Owns every NSStatusItem Stacker puts in the menu bar: one per top-level group (or a single "Stacker" item while
/// there are no groups). The apps inside the groups are removed from the bar separately (see MenuBarVisibility).
@MainActor
final class StatusItemsManager: NSObject {
    var onGroupClick: ((UUID, NSStatusBarButton) -> Void)?
    var onMenuClick: (() -> Void)?
    var contextMenu: ((UUID?) -> NSMenu)?

    private var menuItem: NSStatusItem?
    private var groupItems: [UUID: NSStatusItem] = [:]
    private var groupSymbols: [UUID: String] = [:]
    private var groupNames: [UUID: String] = [:]

    // MARK: Building

    func rebuild(groups: [ItemGroup]) {
        teardown()
        // Stable autosave names: macOS remembers where the user ⌘-dragged each group icon. A brand-new item would
        // otherwise land at the far left of the bar, where a crowded (notch) menu bar hides it, so new ones start
        // next to Control Center (position 1 = rightmost).
        for (i, g) in groups.enumerated() { Self.seedPosition("stacker.group.\(g.id.uuidString)", Double(groups.count - i)) }
        if groups.isEmpty { Self.seedPosition("stacker.menu", 1) }
        for g in groups.reversed() {
            let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
            item.autosaveName = "stacker.group.\(g.id.uuidString)"
            configure(item.button, identifier: g.id.uuidString)
            groupItems[g.id] = item
            groupSymbols[g.id] = g.symbol
            groupNames[g.id] = g.name
            setIcon(for: g.id, image: nil)
        }
        // The Stacker item only exists while there are no groups; afterwards the group icons carry the
        // same actions in their right-click menu, which saves precious menu bar space.
        if groups.isEmpty {
            let menu = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
            menu.autosaveName = "stacker.menu"
            configure(menu.button, identifier: "menu")
            menu.button?.image = Self.symbol("square.stack.3d.up.fill", 15, "Stacker")
            menu.button?.toolTip = "Stacker"
            menuItem = menu
        }
    }

    private static func seedPosition(_ name: String, _ position: Double) {
        let key = "NSStatusItem Preferred Position \(name)"
        if UserDefaults.standard.object(forKey: key) == nil { UserDefaults.standard.set(position, forKey: key) }
    }

    /// Applies edited names/symbols to the existing items; returns the groups whose look changed.
    @discardableResult
    func update(groups: [ItemGroup]) -> Set<UUID> {
        var changed: Set<UUID> = []
        for g in groups where groupItems[g.id] != nil {
            if groupSymbols[g.id] != g.symbol || groupNames[g.id] != g.name {
                groupSymbols[g.id] = g.symbol
                groupNames[g.id] = g.name
                setIcon(for: g.id, image: nil)
                changed.insert(g.id)
            }
        }
        return changed
    }

    private func teardown() {
        for item in groupItems.values { NSStatusBar.system.removeStatusItem(item) }
        groupItems.removeAll()
        if let menuItem { NSStatusBar.system.removeStatusItem(menuItem) }
        menuItem = nil
    }

    private func configure(_ button: NSStatusBarButton?, identifier: String) {
        guard let button else { return }
        button.identifier = NSUserInterfaceItemIdentifier(identifier)
        button.target = self
        button.action = #selector(clicked(_:))
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        button.imagePosition = .imageOnly
    }

    // MARK: Icons

    /// `nil` restores the group's symbol; otherwise shows the changed child's icon with an "updated" dot.
    func setIcon(for group: UUID, image: ItemSnapshot?) {
        guard let button = groupItems[group]?.button else { return }
        if let image {
            button.image = Self.pipImage(base: Self.symbol(groupSymbols[group] ?? "square.stack.3d.up.fill", 15, groupNames[group]), snap: image)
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

    /// Picture-in-picture: the group's own symbol stays where the user expects it, and the changed app's icon sits
    /// in a small inset at the lower right (with a dot), so the group is still easy to find while it signals.
    private static func pipImage(base: NSImage?, snap: ItemSnapshot) -> NSImage {
        let canvas = NSSize(width: 29, height: 20)
        return NSImage(size: canvas, flipped: false) { rect in
            if let base {
                let k = min(15 / max(base.size.width, 1), 15 / max(base.size.height, 1))
                let size = NSSize(width: base.size.width * k, height: base.size.height * k)
                tinted(base, size).draw(in: NSRect(x: 0, y: rect.height - size.height - 1, width: size.width, height: size.height))
            }
            let chip = NSRect(x: 11, y: 0, width: 17, height: 13)
            let path = NSBezierPath(roundedRect: chip, xRadius: 3.5, yRadius: 3.5)
            NSColor.windowBackgroundColor.withAlphaComponent(0.96).setFill()
            path.fill()
            NSColor.labelColor.withAlphaComponent(0.45).setStroke()
            path.lineWidth = 0.75
            path.stroke()
            let src = snap.image
            let inner = chip.insetBy(dx: 2, dy: 1.5)
            let k = min(inner.width / max(src.size.width, 1), inner.height / max(src.size.height, 1))
            let size = NSSize(width: src.size.width * k, height: src.size.height * k)
            let target = NSRect(x: inner.midX - size.width / 2, y: inner.midY - size.height / 2, width: size.width, height: size.height)
            (snap.isTemplate ? tinted(src, size) : src).draw(in: target)
            let dot = NSRect(x: rect.width - 7, y: rect.height - 7, width: 6, height: 6)
            NSColor.systemBlue.setFill()
            NSBezierPath(ovalIn: dot).fill()
            return true
        }
    }

    private static func tinted(_ image: NSImage, _ size: NSSize) -> NSImage {
        NSImage(size: size, flipped: false) { r in
            image.draw(in: r)
            NSColor.labelColor.set()
            r.fill(using: .sourceAtop)
            return true
        }
    }

    // MARK: Geometry

    /// A group's bar icon in global top-left coordinates (the space Accessibility frames use).
    func groupFrame(for id: UUID) -> CGRect? {
        guard let f = groupItems[id]?.button?.window?.frame, let primary = NSScreen.screens.first else { return nil }
        return CGRect(x: f.minX, y: primary.frame.height - f.maxY, width: f.width, height: f.height)
    }

    // MARK: Actions

    @objc private func clicked(_ sender: NSStatusBarButton) {
        let isRight = NSApp.currentEvent?.type == .rightMouseUp
            || NSApp.currentEvent?.modifierFlags.contains(.control) == true
        let id = sender.identifier?.rawValue ?? ""
        if isRight, let menu = contextMenu?(UUID(uuidString: id)) {
            let host = id == "menu" ? menuItem : groupItems.values.first { $0.button === sender }
            host?.menu = menu
            sender.performClick(nil)
            host?.menu = nil
            return
        }
        if id == "menu" {
            onMenuClick?()
        } else if let gid = UUID(uuidString: id) {
            onGroupClick?(gid, sender)
        }
    }
}
