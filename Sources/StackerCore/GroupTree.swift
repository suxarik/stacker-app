import Foundation

/// A child of a group: either a menu bar item or another group.
public enum Member: Hashable, Codable, Sendable {
    case item(ItemKey)
    case group(UUID)
}

public struct ItemGroup: Identifiable, Hashable, Codable, Sendable {
    public var id: UUID
    public var name: String
    /// SF Symbol shown in the menu bar while nothing has changed.
    public var symbol: String
    public var members: [Member]

    public init(id: UUID = UUID(), name: String, symbol: String = "square.stack.3d.up.fill", members: [Member] = []) {
        self.id = id
        self.name = name
        self.symbol = symbol
        self.members = members
    }
}

/// The whole forest of groups. Pure value type; every mutation keeps the invariants:
///  - an item belongs to at most one group,
///  - a group has at most one parent,
///  - there are no cycles.
/// Groups that are nobody's member are "top level" and get their own menu bar icon.
public struct GroupTree: Codable, Equatable, Sendable {
    public private(set) var groups: [ItemGroup]

    public init(groups: [ItemGroup] = []) {
        self.groups = groups
        repair()
    }

    // MARK: Queries

    public func group(_ id: UUID) -> ItemGroup? { groups.first { $0.id == id } }

    private func index(of id: UUID) -> Int? { groups.firstIndex { $0.id == id } }

    public func childGroups(of id: UUID) -> [UUID] {
        guard let g = group(id) else { return [] }
        return g.members.compactMap { if case .group(let c) = $0 { return c } else { return nil } }
    }

    /// Groups that are not nested in another group, in display order (left to right).
    public var topLevel: [ItemGroup] {
        let nested = Set(groups.flatMap { childGroups(of: $0.id) })
        return groups.filter { !nested.contains($0.id) }
    }

    public func parent(of id: UUID) -> UUID? {
        groups.first { $0.members.contains(.group(id)) }?.id
    }

    public func topLevelAncestor(of id: UUID) -> UUID {
        var current = id
        var hops = 0
        while let p = parent(of: current), hops <= groups.count {
            current = p
            hops += 1
        }
        return current
    }

    public func descendants(of id: UUID) -> Set<UUID> {
        var result = Set<UUID>()
        var stack = [id]
        while let g = stack.popLast() {
            for child in childGroups(of: g) where result.insert(child).inserted {
                stack.append(child)
            }
        }
        return result
    }

    public func groupContaining(_ item: ItemKey) -> UUID? {
        groups.first { $0.members.contains(.item(item)) }?.id
    }

    /// The group whose menu bar icon represents `item`.
    public func topLevelGroup(containing item: ItemKey) -> UUID? {
        groupContaining(item).map(topLevelAncestor(of:))
    }

    /// All items under a group, depth first, in member order.
    public func allItems(in id: UUID) -> [ItemKey] {
        var out: [ItemKey] = []
        var visited = Set<UUID>()
        func walk(_ gid: UUID) {
            guard visited.insert(gid).inserted, let g = group(gid) else { return }
            for m in g.members {
                switch m {
                case .item(let k): out.append(k)
                case .group(let c): walk(c)
                }
            }
        }
        walk(id)
        return out
    }

    public var assignedItems: Set<ItemKey> {
        Set(groups.flatMap { $0.members.compactMap { if case .item(let k) = $0 { return k } else { return nil } } })
    }

    public func canNest(_ child: UUID, in parent: UUID) -> Bool {
        child != parent && !descendants(of: child).contains(parent)
    }

    // MARK: Mutations

    @discardableResult
    public mutating func createGroup(name: String, symbol: String = "square.stack.3d.up.fill", in parent: UUID? = nil) -> UUID {
        let g = ItemGroup(name: name, symbol: symbol)
        groups.append(g)
        if let parent, let i = index(of: parent) { groups[i].members.append(.group(g.id)) }
        return g.id
    }

    /// Removes a group. Its items become ungrouped; its subgroups move up one level.
    public mutating func deleteGroup(_ id: UUID) {
        guard let i = index(of: id) else { return }
        let removed = groups.remove(at: i)
        if let p = groups.firstIndex(where: { $0.members.contains(.group(id)) }),
           let at = groups[p].members.firstIndex(of: .group(id)) {
            let promoted = removed.members.filter { if case .group = $0 { return true } else { return false } }
            groups[p].members.replaceSubrange(at...at, with: promoted)
        }
    }

    public mutating func rename(_ id: UUID, to name: String) {
        if let i = index(of: id) { groups[i].name = name }
    }

    public mutating func setSymbol(_ id: UUID, to symbol: String) {
        if let i = index(of: id) { groups[i].symbol = symbol }
    }

    /// Puts an item into `target` (removing it from wherever it was). `nil` ungroups it.
    public mutating func assign(_ item: ItemKey, to target: UUID?, at position: Int? = nil) {
        removeMember(.item(item))
        guard let target, let i = index(of: target) else { return }
        let pos = min(max(position ?? groups[i].members.count, 0), groups[i].members.count)
        groups[i].members.insert(.item(item), at: pos)
    }

    /// Nests `id` inside `parent` (or makes it top level when `parent` is nil).
    /// Returns false, changing nothing, if that would create a cycle.
    @discardableResult
    public mutating func move(group id: UUID, into parent: UUID?, at position: Int? = nil) -> Bool {
        guard index(of: id) != nil else { return false }
        if let parent {
            guard index(of: parent) != nil, canNest(id, in: parent) else { return false }
        }
        removeMember(.group(id))
        if let parent, let i = index(of: parent) {
            let pos = min(max(position ?? groups[i].members.count, 0), groups[i].members.count)
            groups[i].members.insert(.group(id), at: pos)
        }
        return true
    }

    /// Reorders members of a group (same semantics as SwiftUI's `onMove`).
    public mutating func moveMembers(in id: UUID, from offsets: IndexSet, to destination: Int) {
        guard let i = index(of: id) else { return }
        groups[i].members = Self.moved(groups[i].members, from: offsets, to: destination)
    }

    /// Reorders the top-level groups, i.e. the left-to-right order of their menu bar icons.
    public mutating func moveTopLevel(from offsets: IndexSet, to destination: Int) {
        let nested = Set(groups.flatMap { childGroups(of: $0.id) })
        let slots = groups.indices.filter { !nested.contains(groups[$0].id) }
        let reordered = Self.moved(slots.map { groups[$0] }, from: offsets, to: destination)
        for (slot, g) in zip(slots, reordered) { groups[slot] = g }
    }

    private mutating func removeMember(_ m: Member) {
        for i in groups.indices { groups[i].members.removeAll { $0 == m } }
    }

    private static func moved<T>(_ array: [T], from offsets: IndexSet, to destination: Int) -> [T] {
        var out = array
        let sorted = offsets.sorted().filter { $0 < array.count }
        let moving = sorted.map { array[$0] }
        let dest = destination - sorted.filter { $0 < destination }.count
        for o in sorted.reversed() { out.remove(at: o) }
        out.insert(contentsOf: moving, at: min(max(dest, 0), out.count))
        return out
    }

    // MARK: Integrity

    /// Drops dangling references and duplicates, and breaks cycles. Cheap; called after load and every edit.
    public mutating func repair() {
        let ids = Set(groups.map(\.id))
        var seenItems = Set<ItemKey>()
        var seenGroups = Set<UUID>()
        for i in groups.indices {
            let own = groups[i].id
            groups[i].members = groups[i].members.filter { m in
                switch m {
                case .item(let k): return seenItems.insert(k).inserted
                case .group(let g): return g != own && ids.contains(g) && seenGroups.insert(g).inserted
                }
            }
        }
        // A group that can reach itself is in a cycle: detach it from its parent.
        for _ in 0..<groups.count {
            guard let bad = groups.first(where: { descendants(of: $0.id).contains($0.id) }) else { break }
            removeMember(.group(bad.id))
        }
    }
}
