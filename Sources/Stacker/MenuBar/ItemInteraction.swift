import AppKit
import ApplicationServices

/// Input for other apps' status items. Requires the Accessibility permission.
enum ItemInteraction {
    /// Opens the item's menu/popover. `AXPress` is what VoiceOver uses. On recent macOS it often reports
    /// `cannotComplete` (-25204) even though the menu did open, so only clearly unsupported/invalid results
    /// count as failure; sending a click after a "failed" press would just close the menu again.
    static func press(_ item: DiscoveredItem) -> Bool {
        switch AXUIElementPerformAction(item.element.element, kAXPressAction as CFString) {
        case .success, .cannotComplete: return true
        default: return false
        }
    }

    static func click(at point: CGPoint) async {
        let src = CGEventSource(stateID: .hidSystemState)
        func post(_ type: CGEventType, clickState: Int64 = 0) {
            guard let e = CGEvent(mouseEventSource: src, mouseType: type, mouseCursorPosition: point, mouseButton: .left) else { return }
            if clickState > 0 { e.setIntegerValueField(.mouseEventClickState, value: clickState) }
            e.post(tap: .cghidEventTap)
        }
        post(.mouseMoved)
        try? await Task.sleep(for: .milliseconds(40))
        post(.leftMouseDown, clickState: 1)
        try? await Task.sleep(for: .milliseconds(50))
        post(.leftMouseUp, clickState: 1)
    }

    /// ⌘-drags a menu bar item from `start` to `end` (how macOS lets users reorder status items).
    static func commandDrag(from start: CGPoint, to end: CGPoint) async {
        let src = CGEventSource(stateID: .hidSystemState)
        func event(_ type: CGEventType, _ p: CGPoint) -> CGEvent? {
            let e = CGEvent(mouseEventSource: src, mouseType: type, mouseCursorPosition: p, mouseButton: .left)
            e?.flags = .maskCommand
            return e
        }
        event(.mouseMoved, start)?.post(tap: .cghidEventTap)
        try? await Task.sleep(for: .milliseconds(60))
        let down = event(.leftMouseDown, start)
        down?.setIntegerValueField(.mouseEventClickState, value: 1)
        down?.post(tap: .cghidEventTap)
        try? await Task.sleep(for: .milliseconds(80))
        let steps = 12
        for i in 1...steps {
            let t = CGFloat(i) / CGFloat(steps)
            event(.leftMouseDragged, CGPoint(x: start.x + (end.x - start.x) * t, y: start.y + (end.y - start.y) * t))?
                .post(tap: .cghidEventTap)
            try? await Task.sleep(for: .milliseconds(18))
        }
        try? await Task.sleep(for: .milliseconds(80))
        event(.leftMouseUp, end)?.post(tap: .cghidEventTap)
    }
}
