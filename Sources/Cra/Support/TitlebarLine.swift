import AppKit

/// macOS 12 and 13 draw a light line and a shade along a title bar's top edge, over everything in the window
/// (`_NSTitlebarDecorationView`), brighter than the edge on the other three sides. On a dark theme it read as a bright
/// hairline. A page's Chrome window keeps its title bar's views without `.titled`, so there it was drawn along the top of
/// the page card, square over the card's round top corners: a pale right angle where the card's shadow belongs. That
/// window is left out of screen capture (EmbeddedPages.markHost), so no screenshot ever showed it.
enum TitlebarLine {
    static func setHidden(_ hidden: Bool, in window: NSWindow) {
        if #available(macOS 14.0, *) { return }
        guard let frameView = window.contentView?.superview else { return }
        for container in frameView.subviews where NSStringFromClass(type(of: container)) == "NSTitlebarContainerView" {
            for view in container.subviews where NSStringFromClass(type(of: view)) == "_NSTitlebarDecorationView" {
                if view.isHidden != hidden { view.isHidden = hidden }
            }
        }
    }
}
