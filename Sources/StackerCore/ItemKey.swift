import Foundation

/// Stable identity of a third-party menu bar item.
///
/// `owner` is the bundle identifier of the owning app (falling back to its process
/// name); `title` disambiguates apps that publish several status items.
public struct ItemKey: Hashable, Codable, Sendable, CustomStringConvertible {
    public var owner: String
    public var title: String

    public init(owner: String, title: String = "") {
        self.owner = owner
        self.title = title
    }

    public var description: String { title.isEmpty ? owner : "\(owner) · \(title)" }
}
