import AppKit
import Combine
import SwiftUI
import StackerCore

@MainActor
final class AppController: NSObject, NSApplicationDelegate {
    private let store = GroupStore()
    private lazy var model = AppModel(store: store)
    private let status = StatusItemsManager()
    private let capturer = MenuBarCapturer()
    private var drawer: DrawerPresenter!
    private var settingsWindow: NSWindow?

    private var pixelTracker = ChangeTracker()
    private var textTracker = ChangeTracker()
    private var pollTask: Task<Void, Never>?
    private var arrangeTask: Task<Void, Never>?
    private var arranging = false
    private var peeking = false
    private var lastPeek = Date.distantPast
    /// Collapsing is only allowed after an arrange pass proved the divider is on-screen, sits left of every icon
    /// that must stay visible, and every grouped app is left of it. Reset whenever the items are rebuilt.
    private var dividerVerified = false
    private var revealedForClick = false
    private var rehideMonitor: Any?
    private var cancellables = Set<AnyCancellable>()
    private var topLevelSignature: [UUID] = []
    private var assignedSignature: Set<ItemKey> = []
    private var flashTasks: [UUID: Task<Void, Never>] = [:]
    private var seenTasks: [UUID: Task<Void, Never>] = [:]

    // MARK: Lifecycle

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Two copies would fight over the menu bar and the groups file.
        let id = Bundle.main.bundleIdentifier ?? "app.stacker.Stacker"
        if let other = NSRunningApplication.runningApplications(withBundleIdentifier: id).first(where: { $0 != NSRunningApplication.current }) {
            other.activate()
            NSApp.terminate(nil)
            return
        }
        let actions = DrawerActions(
            activate: { [weak self] key in self?.activate(key) },
            openSettings: { [weak self] in self?.openSettings() },
            viewed: { [weak self] id in self?.viewed(id) }
        )
        drawer = DrawerPresenter(model: model, actions: actions)

        status.onGroupClick = { [weak self] id, button in self?.drawer.toggle(group: id, from: button) }
        status.onToggleReveal = { [weak self] in self?.toggleReveal() }
        status.contextMenu = { [weak self] in self?.makeContextMenu() ?? NSMenu() }

        topLevelSignature = store.tree.topLevel.map(\.id)
        assignedSignature = store.tree.assignedItems
        status.rebuild(groups: store.tree.topLevel)

        store.$tree.dropFirst().sink { [weak self] tree in self?.treeChanged(tree) }.store(in: &cancellables)
        model.$revealAll.dropFirst().sink { [weak self] _ in self?.applyDividerPolicy() }.store(in: &cancellables)

        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                await self?.tick()
                try? await Task.sleep(for: .seconds(1))
            }
        }

        // First run (or missing permissions): open settings so the user can get going.
        if store.tree.groups.isEmpty || !model.permissions.all {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in self?.openSettings() }
        }
        scheduleArrange(delay: 1.5)
    }

    func applicationWillTerminate(_ notification: Notification) {
        pollTask?.cancel()
        // Removing the divider (process exit) brings every hidden icon back.
    }

    // MARK: Polling

    private func tick() async {
        let perms = PermissionState()
        if perms != model.permissions {
            model.permissions = perms
            applyDividerPolicy()
            if perms.accessibility { scheduleArrange(delay: 0.5) }
        }
        guard perms.accessibility else { return }

        let items = await Task.detached(priority: .userInitiated) { MenuBarScanner.scan() }.value
        if items != model.discovered { model.discovered = items }

        if !status.isOrderValid(), status.canRebuildNow, !arranging {
            dividerVerified = false
            status.rebuild(groups: store.tree.topLevel)
            refreshAllIcons()
        }

        let assigned = store.tree.assignedItems
        let targets = items.filter { assigned.contains($0.key) }
        pixelTracker.prune(keeping: assigned)
        textTracker.prune(keeping: assigned)
        guard !targets.isEmpty else { return }

        var changed = await captureAndDetect(items: items, targets: targets)

        // Hidden items can't be captured; fall back to whatever text the app exposes (title, tooltip…).
        var texts: [ItemKey: UInt64] = [:]
        for item in targets where !item.isOnScreen && !item.axText.replacingOccurrences(of: "\u{1F}", with: "").isEmpty {
            texts[item.key] = UInt64(bitPattern: Int64(item.axText.hashValue))
        }
        changed += textTracker.update(texts)

        for key in changed where !store.mutedItems.contains(key) { flash(key) }

        await maybePeek()
    }

    /// Captures every visible grouped item, refreshes its snapshot and returns the keys whose pixels changed.
    private func captureAndDetect(items: [DiscoveredItem], targets: [DiscoveredItem]) async -> [ItemKey] {
        guard model.permissions.screenRecording else { return [] }
        let scale = NSScreen.screens.first?.backingScaleFactor ?? 2
        let crops = await capturer.capture(items: targets, scale: scale)
        var fingerprints: [ItemKey: UInt64] = [:]
        for crop in crops {
            guard let snap = IconProcessing.process(crop.value, scale: scale) else { continue }
            fingerprints[crop.key] = snap.fingerprint
            if model.snapshots[crop.key] != snap { model.snapshots[crop.key] = snap }
        }
        return pixelTracker.update(fingerprints)
    }

    /// Hidden icons aren't drawn anywhere, so the only way to see them change is to bring them back for a
    /// moment. Runs every `peekSeconds` (and when a drawer opens), skipped while the user is clicking.
    private func maybePeek(force: Bool = false) async {
        guard model.permissions.all, status.dividerState == .collapsed, !peeking, !arranging, !revealedForClick,
              !store.tree.assignedItems.isEmpty
        else { return }
        let since = Date().timeIntervalSince(lastPeek)
        if force {
            guard since > 3 else { return }
        } else {
            guard model.peekSeconds > 0, since >= model.peekSeconds, NSEvent.pressedMouseButtons == 0, !drawer.isShown else { return }
        }
        lastPeek = Date()
        peeking = true
        status.setDivider(.expanded)

        let assigned = store.tree.assignedItems
        var items: [DiscoveredItem] = []
        for _ in 0..<12 {
            try? await Task.sleep(for: .milliseconds(70))
            items = await Task.detached { MenuBarScanner.scan() }.value
            let targets = items.filter { assigned.contains($0.key) }
            if !targets.isEmpty && targets.allSatisfy(\.isOnScreen) { break }
        }
        let targets = items.filter { assigned.contains($0.key) && $0.isOnScreen }
        let changed = await captureAndDetect(items: items, targets: targets)
        for key in changed where !store.mutedItems.contains(key) { flash(key) }

        peeking = false
        applyDividerPolicy()
    }

    // MARK: Change → parent icon

    private func flash(_ key: ItemKey) {
        guard let top = store.tree.topLevelGroup(containing: key) else { return }
        let snap = model.snapshots[key] ?? ItemSnapshot(image: AppInfo.resolve(owner: key.owner).icon, isTemplate: false, fingerprint: 0)
        model.unseen.insert(key)
        status.setIcon(for: top, image: snap)
        flashTasks[top]?.cancel()
        guard model.flashSeconds > 0 else { return }
        let seconds = model.flashSeconds
        flashTasks[top] = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled else { return }
            self?.status.setIcon(for: top, image: nil)
        }
    }

    /// The user opened a group level: revert its bar icon and clear the item dots a moment later.
    private func viewed(_ id: UUID) {
        let tree = store.tree
        let top = tree.topLevelAncestor(of: id)
        if id == top {
            flashTasks[top]?.cancel()
            status.setIcon(for: top, image: nil)
            Task { await maybePeek(force: true) }   // refresh hidden icons for the drawer
        }
        let direct = Set((tree.group(id)?.members ?? []).compactMap { m -> ItemKey? in
            if case .item(let k) = m { return k } else { return nil }
        })
        seenTasks[id]?.cancel()
        seenTasks[id] = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.5))
            guard !Task.isCancelled else { return }
            self?.model.unseen.subtract(direct)
        }
    }

    private func refreshAllIcons() {
        for g in store.tree.topLevel { status.setIcon(for: g.id, image: nil) }
    }

    // MARK: Structure changes

    private func treeChanged(_ tree: GroupTree) {
        let top = tree.topLevel
        if top.map(\.id) != topLevelSignature {
            topLevelSignature = top.map(\.id)
            dividerVerified = false
            status.rebuild(groups: top)
        } else {
            refreshAllIcons()   // name / symbol edits
        }
        if tree.assignedItems != assignedSignature {
            assignedSignature = tree.assignedItems
            scheduleArrange(delay: 1.0)
        }
        applyDividerPolicy()
    }

    // MARK: Hiding / revealing

    private func applyDividerPolicy() {
        let wantsCollapse = ProcessInfo.processInfo.environment["STACKER_NO_ARRANGE"] != "1"
            && !store.tree.assignedItems.isEmpty
            && model.permissions.all
            && !model.revealAll
            && !revealedForClick
            && !arranging
            && !peeking
            && dividerVerified
        status.setDivider(wantsCollapse ? .collapsed : .expanded)
    }

    private func toggleReveal() {
        model.revealAll.toggle()
    }

    private func scheduleArrange(delay: Double) {
        arrangeTask?.cancel()
        arrangeTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled else { return }
            await self?.arrange()
        }
    }

    /// Puts the divider left of every kept icon and grouped apps left of the divider (⌘-drag emulation), then verifies.
    private func arrange() async {
        guard !arranging, ProcessInfo.processInfo.environment["STACKER_NO_ARRANGE"] != "1" else { return }
        guard model.permissions.accessibility else { applyDividerPolicy(); return }
        arranging = true
        dividerVerified = false
        model.banner = nil
        status.setDivider(.expanded)
        try? await Task.sleep(for: .milliseconds(500))

        // Snapshot freshly grouped icons while they're still visible.
        for _ in 0..<6 {
            let missing = model.discovered.contains { store.tree.assignedItems.contains($0.key) && $0.isOnScreen && model.snapshots[$0.key] == nil }
            if !missing || !model.permissions.screenRecording { break }
            try? await Task.sleep(for: .milliseconds(500))
        }

        // Stacker's own group icons take room too. Remove them while we work so icons that overflowed off the
        // left edge come back and can be reached; they return at the end.
        let needsWork = !store.tree.assignedItems.isEmpty
        if needsWork {
            status.setGroupItemsVisible(false)
            try? await Task.sleep(for: .milliseconds(700))
        }

        let placed = await placeDivider()
        var failed = Set<ItemKey>()
        if placed {
            for _ in 0..<30 {
                guard let div = status.dividerFrame(), div.width < 200 else { break }
                let assigned = store.tree.assignedItems
                let items = await Task.detached { MenuBarScanner.scan() }.value
                guard let item = items.first(where: { item in
                    guard !failed.contains(item.key), item.isOnScreen else { return false }
                    let inHiddenZone = item.frame.maxX <= div.minX + 2
                    return assigned.contains(item.key) != inHiddenZone
                }) else { break }

                let toHide = assigned.contains(item.key)
                let f = item.frame
                NSLog("Stacker: arranging %@ -> %@ (divider x=%.0f..%.0f, item x=%.0f)", item.displayName, toHide ? "hidden zone" : "visible zone", div.minX, div.maxX, f.minX)
                // Hidden zone = left half of the divider; visible zone = right half.
                let target = CGPoint(x: toHide ? div.minX + 1 : div.maxX - 1, y: f.midY)
                await ItemInteraction.commandDrag(from: CGPoint(x: f.midX, y: f.midY), to: target)
                try? await Task.sleep(for: .milliseconds(600))

                let after = await Task.detached { MenuBarScanner.scan() }.value.first { $0.key == item.key }?.frame
                let nowHidden = after.map { $0.maxX <= (status.dividerFrame()?.minX ?? 0) + 2 } ?? true
                NSLog("Stacker: %@ now at x=%@ (%@)", item.displayName, after.map { String(format: "%.0f", $0.minX) } ?? "gone", nowHidden == toHide ? "ok" : "wrong side")
                if after != nil && after?.minX == f.minX { failed.insert(item.key) }
            }
        }

        status.setGroupItemsVisible(true)
        try? await Task.sleep(for: .milliseconds(700))

        if !failed.isEmpty {
            let names = failed.map { AppInfo.resolve(owner: $0.owner).name }.sorted().joined(separator: ", ")
            model.banner = "Couldn't move \(names). ⌘-drag \(failed.count == 1 ? "its" : "their") icon next to the ▏divider by hand."
        }
        if placed && failed.isEmpty {
            let own = await Task.detached { MenuBarScanner.scan(excluding: -1).filter { $0.pid == getpid() } }.value
            if own.count >= status.expectedItemCount && own.allSatisfy(\.isOnScreen) {
                dividerVerified = true
            } else {
                model.banner = "The menu bar is too full for Stacker (\(own.count) of \(status.expectedItemCount) Stacker items fit). Quit or hide a few menu bar apps, then choose Arrange Icons Now. Grouped apps stay visible until then."
            }
        }
        arranging = false
        applyDividerPolicy()
    }

    /// Everything left of the divider disappears on collapse, so the divider must sit left of every icon that
    /// is not grouped. It starts at the right edge (preferred position) where it is guaranteed to be on-screen;
    /// we ⌘-drag it left of the leftmost kept icon.
    private func placeDivider() async -> Bool {
        let force = ProcessInfo.processInfo.environment["STACKER_DEBUG_DRAG"] == "1"
        guard !store.tree.assignedItems.isEmpty || force else { return true }
        for attempt in 0..<4 {
            guard let div = status.dividerFrame(), div.width < 200 else { return false }
            let own = await Task.detached { MenuBarScanner.scan(excluding: -1).filter { $0.pid == getpid() } }.value
            if own.isEmpty || own.contains(where: { !$0.isOnScreen }) {
                model.banner = "The menu bar is too full to show Stacker's ▏divider. Quit or hide a few menu bar apps, then choose Arrange Icons Now. Grouped apps stay visible until then."
                return false
            }
            let assigned = store.tree.assignedItems
            let items = await Task.detached { MenuBarScanner.scan() }.value
            let strays = items.filter { !assigned.contains($0.key) && $0.isOnScreen && $0.frame.maxX <= div.minX + 2 }
            guard let leftmost = strays.map(\.frame.minX).min() else { return true }
            if attempt == 3 { break }
            NSLog("Stacker: moving divider (x=%.0f) left of %d kept item(s), to x=%.0f", div.minX, strays.count, leftmost)
            await ItemInteraction.commandDrag(from: CGPoint(x: div.midX, y: div.midY), to: CGPoint(x: leftmost + 2, y: div.midY))
            try? await Task.sleep(for: .milliseconds(700))
        }
        model.banner = "Couldn't move the ▏divider left of your other icons. ⌘-drag it there yourself, then choose Arrange Icons Now."
        return false
    }

    // MARK: Opening a hidden app

    private func activate(_ key: ItemKey) {
        drawer.close()
        guard Permissions.hasAccessibility else {
            model.banner = "Accessibility access is needed to open hidden icons."
            Permissions.requestAccessibility()
            return
        }
        Task { await openItem(key) }
    }

    private func openItem(_ key: ItemKey) async {
        revealedForClick = true
        status.setDivider(.expanded)

        var target: DiscoveredItem?
        for _ in 0..<20 {
            try? await Task.sleep(for: .milliseconds(80))
            let items = await Task.detached { MenuBarScanner.scan() }.value
            if let hit = items.first(where: { $0.key == key }), hit.isOnScreen {
                target = hit
                break
            }
        }
        guard let target else {
            revealedForClick = false
            applyDividerPolicy()
            model.banner = "Couldn't reach that icon – the menu bar may be too full. Free some space and try again."
            return
        }
        if !ItemInteraction.press(target) {
            await ItemInteraction.click(at: CGPoint(x: target.frame.midX, y: target.frame.midY))
        }
        scheduleRehide()
    }

    /// Hides the revealed icons again after the user's next click or keystroke (or 30 s, whichever first).
    private func scheduleRehide() {
        if let rehideMonitor { NSEvent.removeMonitor(rehideMonitor) }
        let finish: @MainActor () -> Void = { [weak self] in
            guard let self, self.revealedForClick else { return }
            if let m = self.rehideMonitor { NSEvent.removeMonitor(m); self.rehideMonitor = nil }
            self.revealedForClick = false
            self.applyDividerPolicy()
        }
        // Skip the click we just synthesised.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
            guard let self, self.revealedForClick else { return }
            self.rehideMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .keyDown]) { _ in
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { MainActor.assumeIsolated { finish() } }
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 30) { MainActor.assumeIsolated { finish() } }
    }

    // MARK: Menus & windows

    private func makeContextMenu() -> NSMenu {
        let menu = NSMenu()
        let reveal = NSMenuItem(title: model.revealAll ? "Hide Grouped Icons" : "Show All Grouped Icons", action: #selector(menuToggleReveal), keyEquivalent: "")
        reveal.target = self
        menu.addItem(reveal)
        let arrange = NSMenuItem(title: "Arrange Icons Now", action: #selector(menuArrange), keyEquivalent: "")
        arrange.target = self
        menu.addItem(arrange)
        menu.addItem(.separator())
        let settings = NSMenuItem(title: "Settings…", action: #selector(menuSettings), keyEquivalent: ",")
        settings.target = self
        menu.addItem(settings)
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit Stacker", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        return menu
    }

    @objc private func menuToggleReveal() { toggleReveal() }
    @objc private func menuArrange() { scheduleArrange(delay: 0) }
    @objc private func menuSettings() { openSettings() }

    func openSettings() {
        drawer?.close()
        if settingsWindow == nil {
            let actions = SettingsActions(
                arrange: { [weak self] in self?.scheduleArrange(delay: 0) },
                requestScreenRecording: { Permissions.requestScreenRecording() },
                requestAccessibility: { Permissions.requestAccessibility() }
            )
            let host = NSHostingController(rootView: SettingsView(model: model, store: store, actions: actions))
            let window = NSWindow(contentViewController: host)
            window.title = "Stacker"
            window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
            window.setContentSize(NSSize(width: 820, height: 580))
            window.isReleasedWhenClosed = false
            window.center()
            settingsWindow = window
        }
        NSApp.activate()
        settingsWindow?.makeKeyAndOrderFront(nil)
    }
}
