/// When a browser window puts its panels (status bubble, find bar, Peeks, the floating sidebar) back on top of its other
/// child windows (GitHub #1774). Ordering a child of a window that is on a macOS Space not in front makes macOS switch to
/// that Space: a tab selected in two full-screen windows went back to the other window in the background (#1499) when
/// the window in use switched away from it, that window put its panels back on top, and macOS took the user there; on
/// several displays a display left on a desktop came back to Cra. Such a window reorders them once it is back in sight.
public enum ChildWindowRaise {
    /// Whether the window reorders its children now. A window not on screen at all (being made, put away) is not on
    /// another Space, and orders as before.
    public static func raisesNow(windowVisible: Bool, onActiveSpace: Bool) -> Bool {
        !windowVisible || onActiveSpace
    }

    /// `raisesNow(windowVisible:onActiveSpace:)` for a window that may be held back for a web app's launch (#2072): one
    /// made but not to be shown waits, since ordering a child in orders its parent in first.
    public static func raisesNow(windowVisible: Bool, onActiveSpace: Bool, heldBack: Bool) -> Bool {
        (windowVisible || !heldBack) && raisesNow(windowVisible: windowVisible, onActiveSpace: onActiveSpace)
    }

    /// Whether a shown page's own window, which every page has on stock CEF, goes into the browser window now. A page
    /// draws only while its window is on screen, so the browser window in use of the app in front takes it at once:
    /// macOS is on its way to that Space already. Any other waits as its panels do.
    public static func takesPageNow(windowVisible: Bool, onActiveSpace: Bool, heldBack: Bool, inUse: Bool, appActive: Bool) -> Bool {
        raisesNow(windowVisible: windowVisible, onActiveSpace: onActiveSpace, heldBack: heldBack)
            || (windowVisible && inUse && appActive)
    }
}
