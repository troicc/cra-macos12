import CoreGraphics

extension PageWindowStart {
    /// How wide stock CEF makes a page's window before Cra lays it out (FirstWindowBounds in CraCEF.mm, docs/macos12.md).
    static let width: CGFloat = 10

    /// Whether nothing has laid the window out yet. A tab opened behind takes a page made ahead (SparePage), whose window is
    /// out of sight from the start: left at this size, the site loaded for a page 10 pt wide, and a video page came up
    /// scrolled past its player.
    public static func isNew(_ size: CGSize) -> Bool { size.width <= width }
}
