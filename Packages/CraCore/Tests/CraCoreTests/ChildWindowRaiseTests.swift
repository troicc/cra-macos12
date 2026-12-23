import CraCore
import Testing

struct ChildWindowRaiseTests {
    /// GitHub #1774: a full-screen window on its own Space got its shared page back while another window was in use,
    /// put its panels back on top there, and macOS switched to its Space. It waits until it is back in sight.
    @Test(.bug("https://github.com/crabrowser/cra/issues/1774"))
    func aWindowOnAnotherSpaceWaitsUntilItIsBack() {
        #expect(!ChildWindowRaise.raisesNow(windowVisible: true, onActiveSpace: false))
    }

    /// The window on the Space in front, and one not on screen at all, reorder at once as before.
    @Test func everyOtherWindowRaisesAtOnce() {
        #expect(ChildWindowRaise.raisesNow(windowVisible: true, onActiveSpace: true))
        #expect(ChildWindowRaise.raisesNow(windowVisible: false, onActiveSpace: false))
    }
}

/// On stock CEF a page has a window of its own, a child of the browser window that shows it.
struct PageWindowRaiseTests {
    private func takes(visible: Bool = true, active: Bool = false, heldBack: Bool = false, inUse: Bool = false, appActive: Bool = true) -> Bool {
        ChildWindowRaise.takesPageNow(windowVisible: visible, onActiveSpace: active, heldBack: heldBack, inUse: inUse, appActive: appActive)
    }

    /// The page of a tab open in two full-screen windows goes back to the one not in use: that one's Space isn't in front.
    @Test func aWindowNotInUseOnAnotherSpaceWaits() {
        #expect(!takes())
        #expect(takes(active: true))
        #expect(takes(visible: false))
    }

    /// A link from another app opens a tab in the window in use, and macOS goes to its Space with Cra.
    @Test func theWindowInUseTakesItsPageOnTheWay() {
        #expect(takes(inUse: true))
    }

    /// An agent or a page changes the tab while the person is in another app, on another Space: they stay there.
    @Test func nobodyIsTakenFromAnotherApp() {
        #expect(!takes(inUse: true, appActive: false))
        #expect(takes(active: true, inUse: true, appActive: false))
    }

    /// A window made but not to be shown (#2072) would come up with its page's.
    @Test func aWindowHeldBackWaitsInUseToo() {
        #expect(!takes(visible: false, heldBack: true, inUse: true))
    }
}

/// A browser window a web app's launch holds back (#2072) is made but not shown. Ordering one of its panels in ordered
/// the window in with it (AppKit orders a child's parent first): the browser window came up beside the app's.
struct HeldBackChildWindowRaiseTests {
    @Test(.bug("https://github.com/crabrowser/cra/issues/2072"))
    func aWindowHeldBackForAWebAppWaitsUntilItIsShown() {
        #expect(!ChildWindowRaise.raisesNow(windowVisible: false, onActiveSpace: false, heldBack: true))
        #expect(!ChildWindowRaise.raisesNow(windowVisible: false, onActiveSpace: true, heldBack: true))
    }

    @Test(.bug("https://github.com/crabrowser/cra/issues/2072"))
    func onceShownItRaisesAsAnyWindow() {
        for visible in [false, true] {
            for active in [false, true] {
                #expect(ChildWindowRaise.raisesNow(windowVisible: visible, onActiveSpace: active, heldBack: false)
                    == ChildWindowRaise.raisesNow(windowVisible: visible, onActiveSpace: active))
            }
        }
        #expect(ChildWindowRaise.raisesNow(windowVisible: true, onActiveSpace: true, heldBack: true))
    }
}
