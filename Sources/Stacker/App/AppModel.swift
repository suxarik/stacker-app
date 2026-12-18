import AppKit
import Combine
import StackerCore

enum SettingsTab: Hashable { case groups, general, help }

@MainActor
final class AppModel: ObservableObject {
    let store: GroupStore
    @Published var snapshots: [ItemKey: ItemSnapshot] = [:]
    /// Items whose icon changed and which the user hasn't looked at yet.
    @Published var unseen: Set<ItemKey> = []
    @Published var discovered: [DiscoveredItem] = []
    @Published var permissions = PermissionState()
    /// Setup mode: keep every grouped app in the menu bar.
    @Published var revealAll = false
    /// Grouped apps (bundle ids) that System Settings has no "Allow in the Menu Bar" switch for.
    @Published var settingsTab: SettingsTab = .groups
    /// Per-app problems from opening a hidden app (bundle id → message), shown only in the group that holds it.
    @Published var itemErrors: [String: String] = [:]
    @Published var noSwitch: Set<String> = []
    @Published var banner: String? { didSet { if let b = banner { NSLog("Stacker banner: %@", b) } } }
    /// 0 = until the group is opened.
    @Published var flashSeconds: Double {
        didSet { UserDefaults.standard.set(flashSeconds, forKey: "flashSeconds") }
    }

    /// How often switched-off icons are briefly switched back on to look for changes. 0 = never.
    @Published var peekSeconds: Double {
        didSet { UserDefaults.standard.set(peekSeconds, forKey: "peekSeconds") }
    }

    /// Drawer tiles show the captured menu bar glyph instead of the app's own icon.
    @Published var drawerGlyphs: Bool {
        didSet { UserDefaults.standard.set(drawerGlyphs, forKey: "drawerGlyphs") }
    }

    /// An app that changes more often than this many times a minute stops changing the group icon. 0 = no limit.
    @Published var noisyLimit: Int {
        didSet { UserDefaults.standard.set(noisyLimit, forKey: "noisyLimit") }
    }

    init(store: GroupStore) {
        self.store = store
        let saved = UserDefaults.standard.object(forKey: "flashSeconds") as? Double
        flashSeconds = saved ?? 30
        drawerGlyphs = UserDefaults.standard.bool(forKey: "drawerGlyphs")
        noisyLimit = UserDefaults.standard.object(forKey: "noisyLimit") as? Int ?? 3
        peekSeconds = UserDefaults.standard.object(forKey: "peekSeconds") as? Double ?? 0
    }

    func hasUnseen(in group: UUID) -> Bool {
        store.tree.allItems(in: group).contains { unseen.contains($0) }
    }
}

struct DrawerActions {
    var activate: (ItemKey) -> Void
    var openSettings: () -> Void
    var viewed: (UUID) -> Void
}

final class DrawerNav: ObservableObject {
    @Published var path: [UUID] = []
    func push(_ id: UUID) { path.append(id) }
    func pop() { if path.count > 1 { path.removeLast() } }
}
