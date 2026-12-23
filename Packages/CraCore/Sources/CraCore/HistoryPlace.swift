import Foundation

/// A page's place in its engine's back and forward list. Stock CEF says that a page moved its own address, not how: to a page of
/// its own in the list (pushState, a link to a part of the page, Back between two of these) or to another address for the same
/// one (replaceState), which Cra's engine tells apart itself. The visit and the title that Cra's history keeps go by it
/// (HistoryTitle.movedWithinPage), and here the list says which it was.
public struct HistoryPlace: Equatable, Sendable {
    /// Chromium's list holds this many (kMaxSessionHistoryEntries). A new page in a full one drops the first, and neither the
    /// place nor the count moves.
    static let full = 50

    /// From 0, the first page.
    public var index: Int
    public var count: Int
    /// The address before it in the list, "" for the first.
    public var before: String

    public init(index: Int = -1, count: Int = 0, before: String = "") { (self.index, self.count, self.before) = (index, count, before) }

    /// Whether this is the page that was at `last` under `address`, at another address now.
    public func renames(_ last: HistoryPlace, at address: String) -> Bool {
        guard index == last.index, count == last.count else { return false }
        return count < Self.full || before != address
    }
}
