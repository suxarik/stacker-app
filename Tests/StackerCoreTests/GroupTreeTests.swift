import XCTest
@testable import StackerCore

final class GroupTreeTests: XCTestCase {
    let slack = ItemKey(owner: "com.slack")
    let dropbox = ItemKey(owner: "com.dropbox")
    let wifi = ItemKey(owner: "com.apple.controlcenter", title: "WiFi")

    func testItemBelongsToOneGroupOnly() {
        var t = GroupTree()
        let a = t.createGroup(name: "A")
        let b = t.createGroup(name: "B")
        t.assign(slack, to: a)
        t.assign(slack, to: b)
        XCTAssertEqual(t.groupContaining(slack), b)
        XCTAssertEqual(t.group(a)?.members, [])
        t.assign(slack, to: nil)
        XCTAssertNil(t.groupContaining(slack))
    }

    func testNestingAndTopLevelResolution() {
        var t = GroupTree()
        let root = t.createGroup(name: "Root")
        let mid = t.createGroup(name: "Mid", in: root)
        let leaf = t.createGroup(name: "Leaf", in: mid)
        t.assign(slack, to: leaf)
        t.assign(dropbox, to: root)

        XCTAssertEqual(t.topLevel.map(\.id), [root])
        XCTAssertEqual(t.topLevelGroup(containing: slack), root)
        XCTAssertEqual(t.parent(of: leaf), mid)
        XCTAssertEqual(t.descendants(of: root), [mid, leaf])
        XCTAssertEqual(t.allItems(in: root), [slack, dropbox])
        XCTAssertEqual(t.assignedItems, [slack, dropbox])
    }

    func testCannotCreateCycles() {
        var t = GroupTree()
        let a = t.createGroup(name: "A")
        let b = t.createGroup(name: "B", in: a)
        let c = t.createGroup(name: "C", in: b)
        XCTAssertFalse(t.canNest(a, in: c))
        XCTAssertFalse(t.move(group: a, into: c))
        XCTAssertFalse(t.move(group: a, into: a))
        XCTAssertEqual(t.topLevel.map(\.id), [a])
        XCTAssertTrue(t.move(group: c, into: a))
        XCTAssertEqual(t.parent(of: c), a)
    }

    func testMovingGroupOutMakesItTopLevel() {
        var t = GroupTree()
        let a = t.createGroup(name: "A")
        let b = t.createGroup(name: "B", in: a)
        XCTAssertTrue(t.move(group: b, into: nil))
        XCTAssertEqual(Set(t.topLevel.map(\.id)), [a, b])
    }

    func testDeletePromotesSubgroupsAndReleasesItems() {
        var t = GroupTree()
        let root = t.createGroup(name: "Root")
        let mid = t.createGroup(name: "Mid", in: root)
        let leaf = t.createGroup(name: "Leaf", in: mid)
        t.assign(slack, to: mid)
        t.deleteGroup(mid)
        XCTAssertNil(t.group(mid))
        XCTAssertEqual(t.parent(of: leaf), root)
        XCTAssertNil(t.groupContaining(slack))
    }

    func testDeleteTopLevelPromotesChildrenToTopLevel() {
        var t = GroupTree()
        let root = t.createGroup(name: "Root")
        let child = t.createGroup(name: "Child", in: root)
        t.deleteGroup(root)
        XCTAssertEqual(t.topLevel.map(\.id), [child])
    }

    func testReorderMembers() {
        var t = GroupTree()
        let g = t.createGroup(name: "G")
        t.assign(slack, to: g)
        t.assign(dropbox, to: g)
        t.assign(wifi, to: g)
        t.moveMembers(in: g, from: IndexSet(integer: 2), to: 0)
        XCTAssertEqual(t.group(g)?.members, [.item(wifi), .item(slack), .item(dropbox)])
        t.moveMembers(in: g, from: IndexSet(integer: 0), to: 3)
        XCTAssertEqual(t.group(g)?.members, [.item(slack), .item(dropbox), .item(wifi)])
    }

    func testReorderTopLevelKeepsNestedGroupsInPlace() {
        var t = GroupTree()
        let a = t.createGroup(name: "A")
        let inner = t.createGroup(name: "Inner", in: a)
        let b = t.createGroup(name: "B")
        t.moveTopLevel(from: IndexSet(integer: 1), to: 0)
        XCTAssertEqual(t.topLevel.map(\.id), [b, a])
        XCTAssertEqual(t.parent(of: inner), a)
    }

    func testRepairDropsDanglingDuplicatesAndCycles() {
        let a = ItemGroup(name: "A")
        let b = ItemGroup(name: "B")
        var a2 = a, b2 = b
        a2.members = [.group(b.id), .item(slack), .group(UUID())]
        b2.members = [.group(a.id), .item(slack)]   // cycle + duplicate item
        let t = GroupTree(groups: [a2, b2])
        XCTAssertEqual(t.assignedItems, [slack])
        for g in t.groups { XCTAssertFalse(t.descendants(of: g.id).contains(g.id)) }
        XCTAssertFalse(t.topLevel.isEmpty)
    }

    func testCodableRoundTrip() throws {
        var t = GroupTree()
        let a = t.createGroup(name: "A")
        let b = t.createGroup(name: "B", symbol: "bolt.fill", in: a)
        t.assign(wifi, to: b)
        let data = try JSONEncoder().encode(t)
        let back = try JSONDecoder().decode(GroupTree.self, from: data)
        XCTAssertEqual(back, t)
    }

    func testStorePersists() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("stacker-\(UUID()).json")
        defer { try? FileManager.default.removeItem(at: url) }
        let s1 = GroupStore(fileURL: url)
        var gid: UUID!
        s1.update { gid = $0.createGroup(name: "Persisted"); $0.assign(self.slack, to: gid) }
        s1.setMuted(slack, true)
        let s2 = GroupStore(fileURL: url)
        XCTAssertEqual(s2.tree.group(gid)?.name, "Persisted")
        XCTAssertEqual(s2.tree.groupContaining(slack), gid)
        XCTAssertTrue(s2.mutedItems.contains(slack))
    }
}

final class ChangeTrackerTests: XCTestCase {
    let k1 = ItemKey(owner: "a"), k2 = ItemKey(owner: "b"), k3 = ItemKey(owner: "c"), k4 = ItemKey(owner: "d")

    func testFirstSightIsNotAChange() {
        var t = ChangeTracker()
        XCTAssertEqual(t.update([k1: 1]), [])
    }

    func testDetectsSingleChange() {
        var t = ChangeTracker()
        _ = t.update([k1: 1, k2: 1, k3: 1, k4: 1])
        XCTAssertEqual(t.update([k1: 1, k2: 2, k3: 1, k4: 1]), [k2])
        XCTAssertEqual(t.update([k1: 1, k2: 2, k3: 1, k4: 1]), [])
    }

    func testMassChangeIsSwallowed() {
        var t = ChangeTracker()
        _ = t.update([k1: 1, k2: 1, k3: 1, k4: 1])
        XCTAssertEqual(t.update([k1: 2, k2: 2, k3: 2, k4: 1]), [])
        // ...but the new fingerprints are adopted, so the next real change is seen.
        XCTAssertEqual(t.update([k1: 3, k2: 2, k3: 2, k4: 1]), [k1])
    }

    func testMissingCaptureKeepsOldFingerprint() {
        var t = ChangeTracker()
        _ = t.update([k1: 1])
        XCTAssertEqual(t.update([:]), [])
        XCTAssertEqual(t.update([k1: 1]), [])
        XCTAssertEqual(t.update([k1: 2]), [k1])
    }

    func testToleranceIgnoresSmallFingerprintNoise() {
        var t = ChangeTracker()
        t.tolerance = 4
        let k = ItemKey(owner: "a", title: "")
        _ = t.update([k: 0b1111_0000])
        XCTAssertTrue(t.update([k: 0b1111_0011]).isEmpty)          // 2 bits: noise
        XCTAssertEqual(t.update([k: 0b0000_1111_0000_1111]), [k])  // many bits: a real change
    }
}
