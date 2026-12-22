import AppKit

/// A Chromium window that keeps its own views on stock CEF: a page in a Little Window or a Peek, DevTools, an extension's page.
@MainActor
enum ChromiumOwnWindow {
    private static let compositorClass = "ViewsCompositorSuperview"

    /// Its content view fills it, and the view Chromium draws in fills that. Chromium leaves both to autoresizing: the content
    /// view started below a title bar Cra takes away, and in a window made smaller than that bar the drawing view stayed 18 pt
    /// taller than the window on macOS 12, so the page was drawn 18 pt above the place that took its clicks
    /// (FirstWindowBounds in CraCEF.mm). Only the drawing view: the input view keeps the insets Chromium gives it for a bar
    /// above the page (#241), Cra's own views keep their places.
    static func fit(_ window: NSWindow) {
        guard let content = window.contentView else { return }
        let full = NSRect(origin: .zero, size: window.frame.size)
        // Undocked DevTools have a title bar again; their content view is AppKit's to place.
        if !window.styleMask.contains(.titled), content.frame != full { content.frame = full }
        for view in content.subviews where NSStringFromClass(type(of: view)) == compositorClass && view.frame != content.bounds {
            view.frame = content.bounds
        }
    }

    /// How far a window's picture is from where its clicks land, in points; nil for a window that draws no page itself.
    static func offset(of window: NSWindow) -> CGFloat? {
        guard let content = window.contentView,
              let drawn = content.subviews.first(where: { NSStringFromClass(type(of: $0)) == compositorClass }) else { return nil }
        return max(abs(drawn.frame.height - content.bounds.height), abs(drawn.frame.minY - content.bounds.minY),
                   abs(drawn.frame.width - content.bounds.width))
    }
}
