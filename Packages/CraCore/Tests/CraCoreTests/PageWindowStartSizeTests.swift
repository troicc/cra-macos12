import CoreGraphics
import CraCore
import Testing

/// Which page windows were never laid out, on stock CEF (docs/macos12.md): a tab opened behind gets the page area's size
/// before its site loads, one that has been on screen keeps the size it had.
struct PageWindowStartSizeTests {
    @Test func aWindowIsNewUntilItIsLaidOut() {
        #expect(PageWindowStart.isNew(CGSize(width: 10, height: 40)), "as FirstWindowBounds makes it")
        #expect(!PageWindowStart.isNew(CGSize(width: 1062, height: 860)))
        #expect(!PageWindowStart.isNew(CGSize(width: 164, height: 748)), "a narrow split pane")
    }
}
