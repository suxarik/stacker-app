import Foundation

/// Decides whether an icon change may show on its group's bar icon. An app that changes more than `limit` times
/// within `window` seconds is "noisy": its changes are swallowed until it has been quiet for a full window,
/// so a constantly changing icon can't make the group icon flicker.
public struct ChangeRateLimiter {
    public var limit: Int
    public var window: TimeInterval
    private var history: [ItemKey: [Date]] = [:]

    public init(limit: Int = 3, window: TimeInterval = 60) {
        self.limit = limit
        self.window = window
    }

    /// Records a change at `now`; returns true if it may be shown.
    public mutating func allow(_ key: ItemKey, at now: Date = Date()) -> Bool {
        var times = (history[key] ?? []).filter { now.timeIntervalSince($0) < window }
        times.append(now)
        history[key] = times
        return limit <= 0 || times.count <= limit
    }

    public mutating func forget(keeping keys: Set<ItemKey>) {
        history = history.filter { keys.contains($0.key) }
    }
}
