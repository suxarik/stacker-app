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

    private var pixelTracker: ChangeTracker = { var t = ChangeTracker(); t.tolerance = 6; return t }()
    private var textTracker = ChangeTracker()
    private var rateLimiter = ChangeRateLimiter()
    private var pollTask: Task<Void, Never>?
    private var cancellables = Set<AnyCancellable>()
    private var topLevelSignature: [UUID] = []
    private var flashTasks: [UUID: Task<Void, Never>] = [:]
    /// The changed app currently shown on each group's bar icon.
    private var flashedKey: [UUID: ItemKey] = [:]
    private var seenTasks: [UUID: Task<Void, Never>] = [:]

    // Hiding (System Settings → Menu Bar → "Allow in the Menu Bar")
    private var isDuplicate = false
    /// Apps whose switch Stacker turned off: bundle id → name System Settings shows. Persisted so they can be restored.
    private var hiddenByUs: [String: String] = [:]
    /// Apps that are currently off, whether Stacker or the user switched them. Their icons aren't drawn anywhere.
    private var confirmedOff: Set<String> = []
    /// Remembered from the last run but not yet verified against System Settings.
    private var assumedOff: Set<String> = []
    private var reconcileTask: Task<Void, Never>?
    private var reconcileDirty = false
    private var lastReconcile = Date.distantPast
    private var lastTreeChange = Date.distantPast
    private var lastLayout: [ItemKey: CGRect] = [:]
    /// Apps that remove their menu bar item entirely when switched off: switched back on for a moment so they can be opened.
    private var temporarilyShown: Set<String> = []
    private var rehideMonitor: Any?
    private var failedUntil: [String: Date] = [:]
    private var peeking = false
    private var sigterm: DispatchSourceSignal?
    private var lastPeek = Date()

    // MARK: Lifecycle

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Two copies would fight over the menu bar, the groups file and System Settings.
        let id = Bundle.main.bundleIdentifier ?? "app.stacker.Stacker"
        if ProcessInfo.processInfo.environment["STACKER_ALLOW_MULTIPLE"] != "1",
           let other = NSRunningApplication.runningApplications(withBundleIdentifier: id).first(where: { $0 != NSRunningApplication.current }) {
            isDuplicate = true
            other.activate()
            NSApp.terminate(nil)
            return
        }
        // `kill` / logout should restore the hidden icons too, so route SIGTERM through the normal quit path.
        signal(SIGTERM, SIG_IGN)
        sigterm = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        // Not terminate() straight from this dispatch block: its nested run loop couldn't service the main queue.
        sigterm?.setEventHandler { NSApp.perform(#selector(NSApplication.terminate(_:)), with: nil, afterDelay: 0) }
        sigterm?.resume()
        hiddenByUs = UserDefaults.standard.dictionary(forKey: "hiddenByUs") as? [String: String] ?? [:]
        assumedOff = Set(hiddenByUs.keys)   // probably still off from an earlier run: don't capture them, but verify before trusting

        let actions = DrawerActions(
            activate: { [weak self] key in self?.activate(key) },
            openSettings: { [weak self] in self?.openSettings() },
            viewed: { [weak self] id in self?.viewed(id) }
        )
        drawer = DrawerPresenter(model: model, actions: actions)

        status.onGroupClick = { [weak self] id, button in self?.groupClicked(id, button) }
        status.onMenuClick = { [weak self] in self?.openSettings() }
        status.contextMenu = { [weak self] group in self?.makeContextMenu(group: group) ?? NSMenu() }

        topLevelSignature = store.tree.topLevel.map(\.id)
        status.rebuild(groups: store.tree.topLevel)

        store.$tree.dropFirst().sink { [weak self] tree in self?.treeChanged(tree) }.store(in: &cancellables)
        model.$revealAll.dropFirst().sink { [weak self] _ in self?.requestReconcile() }.store(in: &cancellables)

        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                await self?.tick()
                try? await Task.sleep(for: .seconds(1))
            }
        }

        if ProcessInfo.processInfo.environment["STACKER_DEBUG_FLASH"] == "1" {   // test hook: pretend the first grouped app changed
            DispatchQueue.main.asyncAfter(deadline: .now() + 25) { [weak self] in
                guard let self, let key = self.store.tree.assignedItems.first else { return }
                self.flash(key)
            }
        }

        // First run (or missing permissions): open settings so the user can get going.
        if store.tree.groups.isEmpty || !model.permissions.all {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in self?.openSettings() }
        }
    }

    /// Quitting brings every app Stacker hid back into the menu bar (nothing is left hidden with no way to reach it).
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if isDuplicate || hiddenByUs.isEmpty || !Permissions.hasAccessibility { return .terminateNow }
        pollTask?.cancel()
        let names = Dictionary(uniqueKeysWithValues: hiddenByUs.values.map { ($0, true) })
        Task {
            let outcome = await MenuBarVisibility.apply(names)
            NSLog("Stacker: restored %d icon(s) on quit (error: %@)", outcome.flipped.count, outcome.error ?? "none")
            if outcome.error == nil && outcome.missing.isEmpty {
                UserDefaults.standard.removeObject(forKey: "hiddenByUs")   // everything is back on: nothing to remember
            }
            NSApp.reply(toApplicationShouldTerminate: true)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 30) { NSApp.reply(toApplicationShouldTerminate: true) }
        return .terminateLater
    }

    // MARK: Polling

    private func tick() async {
        let perms = PermissionState()
        if perms != model.permissions {
            model.permissions = perms
            if perms.accessibility { requestReconcile() }
        }
        guard perms.accessibility else { return }

        let items = await Task.detached(priority: .userInitiated) { MenuBarScanner.scan() }.value
        if items != model.discovered { model.discovered = items }

        let assigned = store.tree.assignedItems
        pixelTracker.prune(keeping: assigned)
        rateLimiter.forget(keeping: assigned)
        textTracker.prune(keeping: assigned)

        // Icons of switched-off apps aren't drawn anywhere (their Accessibility frame is stale), so only
        // apps that are still in the bar are captured.
        let targets = items.filter { assigned.contains($0.key) }
        // A switched-off app's Accessibility frame is stale and may sit on top of another icon (or Stacker's own), so
        // anything overlapping another item is skipped as well – capturing it would photograph the wrong icon.
        // Icons slide around while the bar rearranges (an app launching, Stacker's own items appearing, parking), and a
        // capture taken mid-slide is clipped or shows a neighbour. Only photograph a layout that held still since last tick.
        let layout = Dictionary(items.map { ($0.key, $0.frame) }, uniquingKeysWith: { a, _ in a })
        let layoutStable = layout == lastLayout
        lastLayout = layout
        let visible = !layoutStable ? [] : targets.filter { t in
            !confirmedOff.contains(t.key.owner) && !assumedOff.contains(t.key.owner)
                && !items.contains { $0.key != t.key && $0.frame.intersection(t.frame).width > 4 && $0.frame.intersection(t.frame).height > 4 }
        }
        var changed = visible.isEmpty ? [] : await captureAndDetect(items: items, targets: visible)

        // Switched-off apps: fall back to whatever text they expose (title, tooltip…).
        var texts: [ItemKey: UInt64] = [:]
        for item in targets where (confirmedOff.contains(item.key.owner) || assumedOff.contains(item.key.owner)) && !item.axText.replacingOccurrences(of: "\u{1F}", with: "").isEmpty {
            texts[item.key] = UInt64(bitPattern: Int64(item.axText.hashValue))
        }
        changed += textTracker.update(texts)
        notify(changed)

        // Apps that still need hiding (new group member, app just launched, earlier attempt failed).
        let pending = pendingOwners(items: items)
        if !pending.isEmpty, Date().timeIntervalSince(lastReconcile) > 3 { requestReconcile() }

        await maybePeek()
    }

    /// Polls until every item in `keys` has held the same position for two consecutive scans (revealed icons slide
    /// into place; capturing mid-slide gives clipped glyphs).
    private func waitForStableItems(_ keys: Set<ItemKey>, attempts: Int = 25) async -> [DiscoveredItem] {
        var previous: [ItemKey: CGRect] = [:]
        var latest: [DiscoveredItem] = []
        for _ in 0..<attempts {
            try? await Task.sleep(for: .milliseconds(120))
            latest = await Task.detached { MenuBarScanner.scan() }.value
            let current = Dictionary(latest.filter { keys.contains($0.key) && $0.isOnScreen }.map { ($0.key, $0.frame) }, uniquingKeysWith: { a, _ in a })
            if current.count == keys.count, current == previous { return latest }
            previous = current
        }
        return latest
    }

    /// Like `waitForStableItems` but tolerant of items that never become visible (overflowed apps): gives up after a while.
    private func waitUntilStill(_ keys: Set<ItemKey>) async -> [DiscoveredItem] {
        var previous: [ItemKey: CGRect] = [:]
        var latest: [DiscoveredItem] = []
        for _ in 0..<12 {
            try? await Task.sleep(for: .milliseconds(250))
            latest = await Task.detached { MenuBarScanner.scan() }.value
            let current = Dictionary(latest.map { ($0.key, $0.frame) }, uniquingKeysWith: { a, _ in a })
            let mine = current.filter { keys.contains($0.key) }
            if !mine.isEmpty, current == previous { return latest }
            previous = current
        }
        return latest
    }

    /// Captures every visible grouped item, refreshes its snapshot and returns the keys whose pixels changed.
    private func captureAndDetect(items: [DiscoveredItem], targets: [DiscoveredItem]) async -> [ItemKey] {
        guard model.permissions.screenRecording else { return [] }
        let scale = NSScreen.screens.first?.backingScaleFactor ?? 2
        let crops = await capturer.capture(items: targets, scale: scale)
        if !targets.filter(\.isOnScreen).isEmpty && crops.isEmpty { NSLog("Stacker: capture returned nothing for %d visible item(s)", targets.filter(\.isOnScreen).count) }
        var fingerprints: [ItemKey: UInt64] = [:]
        for crop in crops {
            guard let snap = IconProcessing.process(crop.value, scale: scale) else { NSLog("Stacker: icon extraction failed for %@", crop.key.description); continue }
            fingerprints[crop.key] = snap.fingerprint
            if model.snapshots[crop.key] != snap { model.snapshots[crop.key] = snap }
        }
        return pixelTracker.update(fingerprints)
    }

    /// Switched-off icons can't be seen, so every `peekSeconds` (when enabled) Stacker switches them on for a few
    /// seconds, compares them with what it saw before and switches them off again.
    private func maybePeek() async {
        guard model.peekSeconds > 0, !peeking, reconcileTask == nil, model.permissions.all, !model.revealAll,
              !confirmedOff.isEmpty, Date().timeIntervalSince(lastPeek) >= model.peekSeconds,
              NSEvent.pressedMouseButtons == 0, !drawer.isShown
        else { return }
        peeking = true
        let owners = confirmedOff.intersection(hiddenByUs.keys)
        let names = owners.compactMap { hiddenByUs[$0] }
        guard !names.isEmpty else { peeking = false; lastPeek = Date(); return }
        let on = await MenuBarVisibility.apply(Dictionary(uniqueKeysWithValues: names.map { ($0, true) }))
        if on.error == nil {
            confirmedOff.subtract(owners)
            let keys = Set(store.tree.assignedItems.filter { owners.contains($0.owner) })
            let items = await waitForStableItems(keys)
            let targets = items.filter { keys.contains($0.key) && $0.isOnScreen }
            let changed = await captureAndDetect(items: items, targets: targets)
            notify(changed)
        }
        _ = await MenuBarVisibility.apply(Dictionary(uniqueKeysWithValues: names.map { ($0, false) }))
        confirmedOff.formUnion(owners)
        lastPeek = Date()
        peeking = false
    }

    // MARK: Change → parent icon

    /// Shows changes on the group icons, except for muted apps and apps that change too often to be meaningful.
    private func notify(_ keys: [ItemKey]) {
        rateLimiter.limit = model.noisyLimit
        for key in keys where !store.mutedItems.contains(key) {
            if rateLimiter.allow(key) { NSLog("Stacker: change %@", key.description); flash(key) }
            else { NSLog("Stacker: ignoring noisy icon %@", key.description) }
        }
    }

    private func flash(_ key: ItemKey) {
        guard let top = store.tree.topLevelGroup(containing: key) else { return }
        let snap = model.snapshots[key] ?? ItemSnapshot(image: AppInfo.resolve(owner: key.owner).icon, isTemplate: false, fingerprint: 0)
        model.unseen.insert(key)
        flashedKey[top] = key
        status.setIcon(for: top, image: snap)
        flashTasks[top]?.cancel()
        guard model.flashSeconds > 0 else { return }
        let seconds = model.flashSeconds
        flashTasks[top] = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled else { return }
            self?.flashedKey[top] = nil
            self?.status.setIcon(for: top, image: nil)
        }
    }

    /// While a group shows a changed app's icon, clicking it opens that app's own menu right away – no drawer
    /// and no bringing the original icon back. Otherwise (or with ⌥ held) it opens the drawer.
    private func groupClicked(_ id: UUID, _ button: NSStatusBarButton) {
        if let key = flashedKey[id], !NSEvent.modifierFlags.contains(.option), !drawer.isShown {
            flashTasks[id]?.cancel()
            flashedKey[id] = nil
            status.setIcon(for: id, image: nil)
            model.unseen.remove(key)
            activate(key)
        } else {
            drawer.toggle(group: id, from: button)
        }
    }

    /// The user opened a group level: revert its bar icon and clear the item dots a moment later.
    private func viewed(_ id: UUID) {
        let tree = store.tree
        let top = tree.topLevelAncestor(of: id)
        if id == top {
            flashTasks[top]?.cancel()
            flashedKey[top] = nil
            status.setIcon(for: top, image: nil)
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

    // MARK: Structure changes

    private func treeChanged(_ tree: GroupTree) {
        lastTreeChange = Date()
        model.noSwitch.formIntersection(Set(tree.assignedItems.map(\.owner)))
        let top = tree.topLevel
        if top.map(\.id) != topLevelSignature {
            topLevelSignature = top.map(\.id)
            status.rebuild(groups: top)
        } else {
            for id in status.update(groups: top) {   // name / symbol edits
                flashTasks[id]?.cancel()
                flashedKey[id] = nil
            }
        }
        requestReconcile()
    }

    // MARK: Hiding / showing apps

    private func wantedHidden() -> Set<String> {
        model.revealAll ? [] : Set(store.tree.assignedItems.map(\.owner)).subtracting(temporarilyShown)
    }

    /// Running grouped apps that still have their icon in the bar.
    private func pendingOwners(items: [DiscoveredItem]) -> Set<String> {
        guard !peeking, reconcileTask == nil else { return [] }
        let running = runningOwners(items)
        let now = Date()
        var pending = wantedHidden().intersection(running).subtracting(confirmedOff)
        pending = pending.filter { (failedUntil[$0] ?? .distantPast) < now }
        let restore = Set(hiddenByUs.keys).subtracting(wantedHidden()).filter { (failedUntil[$0] ?? .distantPast) < now }
        return pending.union(restore)
    }

    /// Hiding drags icons around with the mouse and starts System Settings, either of which would dismiss the Add
    /// popover the user is picking apps in. So wait until a Stacker popover is closed and the last edit is a moment old.
    private func waitUntilUserIsDone() async {
        func popoverOpen() -> Bool {
            NSApp.windows.contains { $0.isVisible && String(describing: type(of: $0)).contains("Popover") }
        }
        var logged = false
        while !Task.isCancelled, popoverOpen() || Date().timeIntervalSince(lastTreeChange) < 4 {
            if !logged, popoverOpen() {
                logged = true
                NSLog("Stacker: waiting, open windows: %@", NSApp.windows.filter(\.isVisible).map { String(describing: type(of: $0)) }.joined(separator: ", "))
            }
            try? await Task.sleep(for: .milliseconds(400))
        }
    }

    /// An app can be running with its icon pushed out of the bar (no Accessibility item), so ask the system too.
    private func runningOwners(_ items: [DiscoveredItem]) -> Set<String> {
        Set(items.map(\.key.owner)).union(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
    }

    private func requestReconcile() {
        reconcileDirty = true
        guard reconcileTask == nil else { return }
        reconcileTask = Task { [weak self] in
            while let self, self.reconcileDirty {
                self.reconcileDirty = false
                await self.reconcile()
            }
            self?.reconcileTask = nil
        }
    }

    private func reconcile() async {
        guard model.permissions.accessibility, !peeking else { return }
        if temporarilyShown.isEmpty { await waitUntilUserIsDone() }   // the user asked for this one: no waiting
        lastReconcile = Date()
        let items = model.discovered
        let running = runningOwners(items)
        let wanted = wantedHidden()

        let toDisable = wanted.intersection(running).subtracting(confirmedOff)
            .filter { (failedUntil[$0] ?? .distantPast) < Date() }
        let toEnable = Set(hiddenByUs.keys).subtracting(wanted).union(temporarilyShown)
            .filter { (failedUntil[$0] ?? .distantPast) < Date() }
        guard !toDisable.isEmpty || !toEnable.isEmpty else { return }

        // Take each icon's picture while it is still in the bar so the drawer can show it afterwards.
        if !toDisable.isEmpty, model.permissions.screenRecording {
            for _ in 0..<8 {
                let missing = model.discovered.contains { toDisable.contains($0.key.owner) && $0.isOnScreen && model.snapshots[$0.key] == nil }
                if !missing { break }
                try? await Task.sleep(for: .milliseconds(500))
            }
        }

        // One careful picture per app, once its icon has stopped moving.
        if !toDisable.isEmpty, model.permissions.screenRecording {
            let keys = Set(store.tree.assignedItems.filter { toDisable.contains($0.owner) })
            let settled = await waitUntilStill(keys)
            _ = await captureAndDetect(items: settled, targets: settled.filter { keys.contains($0.key) && $0.isOnScreen })
        }

        // A switched-off app's menu opens where its icon last was, so park the icon next to the group's own icon first.
        if !toDisable.isEmpty { await parkNextToGroups(owners: toDisable) }

        var request: [String: Bool] = [:]
        var nameOf: [String: String] = [:]
        for owner in toDisable { let n = AppInfo.resolve(owner: owner).name; request[n] = false; nameOf[owner] = n }
        for owner in toEnable { let n = hiddenByUs[owner] ?? AppInfo.resolve(owner: owner).name; request[n] = true; nameOf[owner] = n }

        let outcome = await MenuBarVisibility.apply(request)
        if let error = outcome.error { NSLog("Stacker: %@", error); model.banner = error }
        else { model.banner = nil }

        for owner in toDisable {
            guard let name = nameOf[owner] else { continue }
            if outcome.missing.contains(name) {
                model.noSwitch.insert(owner)
                failedUntil[owner] = Date().addingTimeInterval(3600)   // no row in System Settings (e.g. a system item): don't keep retrying
            } else if outcome.states[name] == false {
                confirmedOff.insert(owner)
                assumedOff.remove(owner)
                if outcome.flipped[name] == false { hiddenByUs[owner] = name }   // only undo what we did ourselves
            } else {
                failedUntil[owner] = Date().addingTimeInterval(60)
            }
        }
        assumedOff.subtract(toEnable)
        for owner in toDisable where !confirmedOff.contains(owner) { assumedOff.remove(owner) }
        for owner in toEnable {
            guard let name = nameOf[owner] else { continue }
            if outcome.states[name] == true || outcome.missing.contains(name) {
                hiddenByUs[owner] = nil
                confirmedOff.remove(owner)
            } else {
                failedUntil[owner] = Date().addingTimeInterval(60)
            }
        }
        UserDefaults.standard.set(hiddenByUs, forKey: "hiddenByUs")
    }

    /// ⌘-drags each visible icon of `owners` to just left of its group's bar icon, so that after the app is switched
    /// off, its menu (anchored at the icon's last position) opens under the Stacker group icon.
    private func parkNextToGroups(owners: Set<String>) async {
        for owner in owners {
            let keys = store.tree.assignedItems.filter { $0.owner == owner }
            for key in keys {
                guard NSEvent.pressedMouseButtons == 0, !drawer.isShown,
                      let top = store.tree.topLevelGroup(containing: key),
                      let group = status.groupFrame(for: top), group.minX > 0 else { continue }
                for attempt in 0..<2 {
                    let items = await Task.detached { MenuBarScanner.scan() }.value
                    guard let item = items.first(where: { $0.key == key && $0.isOnScreen }),
                          let group = status.groupFrame(for: top), group.minX > 0 else { break }
                    if abs(item.frame.maxX - group.minX) < 8 { break }   // already parked
                    NSLog("Stacker: parking %@ next to its group icon (try %d)", item.displayName, attempt + 1)
                    await ItemInteraction.commandDrag(from: CGPoint(x: item.frame.midX, y: item.frame.midY),
                                                      to: CGPoint(x: group.minX + 2, y: group.midY))
                    try? await Task.sleep(for: .milliseconds(900))
                }
            }
        }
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

    /// Hidden apps keep their menu bar item in the Accessibility tree, so pressing it opens the app's menu
    /// without bringing the icon back.
    private func openItem(_ key: ItemKey) async {
        model.itemErrors[key.owner] = nil
        let name = AppInfo.resolve(owner: key.owner).name
        var target = await Task.detached { MenuBarScanner.scan() }.value.first { $0.key == key }
        NSLog("Stacker: open %@ – item found: %d", key.description, target == nil ? 0 : 1)

        // Some apps (Vorssaint, …) remove their menu bar item completely when switched off. Show the icon again just
        // long enough to open the menu, park it by the group icon, and hide it again afterwards.
        if target == nil {
            guard NSWorkspace.shared.runningApplications.contains(where: { $0.bundleIdentifier == key.owner }) else {
                setItemError(key.owner, "\(name) isn't running.")
                return
            }
            temporarilyShown.insert(key.owner)
            confirmedOff.remove(key.owner)
            assumedOff.remove(key.owner)
            requestReconcile()
            for _ in 0..<45 {
                try? await Task.sleep(for: .milliseconds(300))
                target = await Task.detached { MenuBarScanner.scan() }.value.first { $0.key == key && $0.isOnScreen }
                if target != nil { break }
            }
            NSLog("Stacker: temporary reveal of %@: item appeared: %d, on-screen: %d", name, target == nil ? 0 : 1, target?.isOnScreen == true ? 1 : 0)
            guard target != nil else {
                temporarilyShown.remove(key.owner)
                requestReconcile()
                setItemError(key.owner, "Couldn't bring \(name) back to open it. Try \"Show Grouped Icons in Menu Bar\" from Stacker's menu.")
                return
            }
            try? await Task.sleep(for: .milliseconds(350))   // let it settle in the bar
            await parkNextToGroups(owners: [key.owner])
            target = await Task.detached { MenuBarScanner.scan() }.value.first { $0.key == key } ?? target
            scheduleRehide(owner: key.owner)
        }
        NSLog("Stacker: pressing %@ at x=%.0f", name, target?.frame.minX ?? -1)
        guard let target, ItemInteraction.press(target) else {
            setItemError(key.owner, "\(name) didn't respond.")
            return
        }
    }

    private func setItemError(_ owner: String, _ message: String) {
        model.itemErrors[owner] = message
        DispatchQueue.main.asyncAfter(deadline: .now() + 20) { [weak self] in
            if self?.model.itemErrors[owner] == message { self?.model.itemErrors[owner] = nil }
        }
    }

    /// Hides a temporarily shown app again after the user's next click or keystroke (or 30 s, whichever first).
    private func scheduleRehide(owner: String) {
        if let rehideMonitor { NSEvent.removeMonitor(rehideMonitor); self.rehideMonitor = nil }
        let finish: @MainActor () -> Void = { [weak self] in
            guard let self, self.temporarilyShown.contains(owner) else { return }
            if let m = self.rehideMonitor { NSEvent.removeMonitor(m); self.rehideMonitor = nil }
            self.temporarilyShown.remove(owner)
            self.requestReconcile()
        }
        // Skip the click that opened the menu.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
            guard let self, self.temporarilyShown.contains(owner) else { return }
            self.rehideMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .keyDown]) { _ in
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { MainActor.assumeIsolated { finish() } }
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 30) { MainActor.assumeIsolated { finish() } }
    }

    // MARK: Menus & windows

    private func makeContextMenu(group: UUID?) -> NSMenu {
        let menu = NSMenu()
        if let group {
            let open = NSMenuItem(title: "Open Drawer", action: #selector(menuOpenDrawer(_:)), keyEquivalent: "")
            open.target = self
            open.representedObject = group
            menu.addItem(open)
            menu.addItem(.separator())
        }
        let reveal = NSMenuItem(title: model.revealAll ? "Hide Grouped Icons Again" : "Show Grouped Icons in Menu Bar", action: #selector(menuToggleReveal), keyEquivalent: "")
        reveal.target = self
        menu.addItem(reveal)
        menu.addItem(.separator())
        let settings = NSMenuItem(title: "Settings…", action: #selector(menuSettings), keyEquivalent: ",")
        settings.target = self
        menu.addItem(settings)
        let help = NSMenuItem(title: "Help…", action: #selector(menuHelp), keyEquivalent: "")
        help.target = self
        menu.addItem(help)
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit Stacker", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        return menu
    }

    @objc private func menuOpenDrawer(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? UUID, let button = status.button(for: id) else { return }
        drawer.toggle(group: id, from: button)
    }
    @objc private func menuToggleReveal() { model.revealAll.toggle() }
    @objc private func menuSettings() { openSettings() }
    @objc private func menuHelp() { model.settingsTab = .help; openSettings() }

    func openSettings() {
        drawer?.close()
        if settingsWindow == nil {
            let actions = SettingsActions(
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
