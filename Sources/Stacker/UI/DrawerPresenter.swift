import AppKit
import SwiftUI
import StackerCore

/// Shows the group popover anchored to a menu bar icon. A real NSPopover, so it gets the
/// system material, arrow, shadow and dismissal behaviour for free.
@MainActor
final class DrawerPresenter: NSObject, NSPopoverDelegate {
    private let popover = NSPopover()
    private let nav = DrawerNav()
    private var current: UUID?

    init(model: AppModel, actions: DrawerActions) {
        super.init()
        let host = NSHostingController(rootView: DrawerView(model: model, store: model.store, nav: nav, actions: actions))
        host.sizingOptions = [.preferredContentSize]
        popover.contentViewController = host
        popover.behavior = .transient
        popover.animates = true
        popover.delegate = self
        self.actions = actions
    }

    private var actions: DrawerActions!

    func toggle(group id: UUID, from button: NSStatusBarButton) {
        if popover.isShown {
            popover.performClose(nil)
            if current == id { return }
        }
        current = id
        nav.path = [id]
        actions.viewed(id)
        NSApp.activate()
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
    }

    var isShown: Bool { popover.isShown }

    func close() { if popover.isShown { popover.performClose(nil) } }

    func popoverDidClose(_ notification: Notification) { current = nil }
}
