import Foundation
import Combine

/// Observable, persisted wrapper around `GroupTree`.
public final class GroupStore: ObservableObject {
    @Published public private(set) var tree: GroupTree
    /// Items whose icon changes should NOT flash their group (clocks, spinners...).
    @Published public private(set) var mutedItems: Set<ItemKey>

    private let fileURL: URL?

    private struct Persisted: Codable {
        var tree: GroupTree
        var muted: [ItemKey]
    }

    public static var defaultURL: URL {
        // Test runs point this somewhere disposable so they never touch the real groups.
        if let override = ProcessInfo.processInfo.environment["STACKER_GROUPS_FILE"] { return URL(fileURLWithPath: override) }
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("Stacker", isDirectory: true).appendingPathComponent("groups.json")
    }

    /// Pass `nil` for an in-memory store (tests).
    public init(fileURL: URL? = GroupStore.defaultURL) {
        self.fileURL = fileURL
        if let fileURL,
           let data = try? Data(contentsOf: fileURL),
           var decoded = try? JSONDecoder().decode(Persisted.self, from: data) {
            decoded.tree.repair()
            tree = decoded.tree
            mutedItems = Set(decoded.muted)
        } else {
            tree = GroupTree()
            mutedItems = []
        }
    }

    public func update(_ change: (inout GroupTree) -> Void) {
        var t = tree
        change(&t)
        t.repair()
        guard t != tree else { return }
        tree = t
        save()
    }

    public func setMuted(_ key: ItemKey, _ muted: Bool) {
        if muted { mutedItems.insert(key) } else { mutedItems.remove(key) }
        save()
    }

    private func save() {
        guard let fileURL else { return }
        let payload = Persisted(tree: tree, muted: mutedItems.sorted { $0.description < $1.description })
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        do {
            try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try encoder.encode(payload).write(to: fileURL, options: .atomic)
        } catch {
            NSLog("Stacker: could not save groups: \(error)")
        }
    }
}
