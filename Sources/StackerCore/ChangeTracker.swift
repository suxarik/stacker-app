import Foundation

/// Detects which menu bar icons changed between two captures.
///
/// A capture failure leaves the previous fingerprint in place (no phantom change when the
/// icon reappears). When most icons change at once the cause is almost always system-wide
/// (light/dark switch, wallpaper tint), so that burst is swallowed instead of flashing every group.
public struct ChangeTracker {
    public private(set) var fingerprints: [ItemKey: UInt64] = [:]
    public var massChangeFraction: Double = 0.6
    public var minItemsForMassCheck: Int = 3
    /// How many fingerprint bits may differ before it counts as a change (0 = exact match). Perceptual hashes of
    /// icons use a few bits of slack so capture noise doesn't read as a change.
    public var tolerance: Int = 0

    public init() {}

    /// Feeds the latest fingerprints; returns the keys whose icon visibly changed.
    public mutating func update(_ latest: [ItemKey: UInt64]) -> [ItemKey] {
        var changed: [ItemKey] = []
        var comparable = 0
        for (key, fp) in latest {
            if let old = fingerprints[key] {
                comparable += 1
                if (old ^ fp).nonzeroBitCount > tolerance { changed.append(key) }
            }
            if let old = fingerprints[key], (old ^ fp).nonzeroBitCount <= tolerance { continue }   // keep the reference stable
            fingerprints[key] = fp
        }
        if comparable >= minItemsForMassCheck,
           Double(changed.count) / Double(comparable) >= massChangeFraction {
            return []
        }
        return changed
    }

    /// Forgets items that are no longer tracked.
    public mutating func prune(keeping keys: Set<ItemKey>) {
        fingerprints = fingerprints.filter { keys.contains($0.key) }
    }
}
