import Foundation

/// How long a quit waits for its pages. The run loop ends with the last page Chromium says it has closed, and on stock CEF
/// one that never says so (an empty page nobody knew of came with every pop-up for a day, 23 Dec 2026) kept Cra running with
/// no window left, through a restart and the Mac's own shutting down. Looked at every `interval`: as long as pages go on
/// closing it waits, however many there are, and once a whole interval has closed none Cra ends without the rest.
public struct QuitPatience: Equatable, Sendable {
    public static let interval: TimeInterval = 4

    private var open: Int

    /// `open`: how many pages the engine has as the quit begins.
    public init(open: Int) { self.open = open }

    /// Another `interval` later: whether to go on waiting.
    public mutating func waits(open now: Int) -> Bool {
        defer { open = now }
        return now < open
    }
}
