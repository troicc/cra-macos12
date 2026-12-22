import AppKit

/// Room for a window's traffic lights below AppKit's own title bar, on macOS 12 and 13.
///
/// Cra moves the lights down into its title row: centred 24 pt from the top, 28 in the Library, 29 in the floating sidebar,
/// 23 in a Little Window. AppKit's title bar is 28 pt tall, and before macOS 14 every view is cut off at its superview's
/// edge: the title bar (NSTitlebarView) cut the 12 pt discs by 2 pt in the window, by half in the Library, by 7 pt in the
/// floating sidebar and by 1 pt in a Little Window, and a press on what was cut off went to the view behind.
///
/// So the title bar's container is made as tall as the row, as Electron does for its own light positions. Only that view:
/// AppKit's title bar height stays 28, and with it contentLayoutRect, the safe area, where sheets hang and full screen's
/// bar. The taller view draws nothing, and presses beside the lights go through it to the row's own buttons.
///
/// It needs CraMonterey's rule for window drags: AppKit 12 asks every view under this container, as tall as it is, whether
/// a press on it moves the window, and by its own rule that is any view that doesn't take the keyboard. And it must end
/// where the row does: a list scrolled up under it would answer for its rows out of sight.
///
/// AppKit puts the container back, and the lights in its corner, whenever it lays the title bar out: a resize, a new
/// title, light or dark. The window's layout in the same turn brings both back before anything is drawn.
@MainActor
enum TitleBarRoom {
    /// From macOS 14 a view draws past its superview: there the lights only have to be moved.
    nonisolated static let isNeeded: Bool = {
        if #available(macOS 14.0, *) { return false }
        return true
    }()

    /// Makes `window`'s title bar as tall as its title row. False while the bar isn't the window's to place: in full
    /// screen, and on the way in and out, it is in a window of AppKit's own, and the lights stay where AppKit has them.
    static func make(_ row: CGFloat, in window: NSWindow) -> Bool {
        guard isNeeded else { return true }
        guard let bar = window.standardWindowButton(.closeButton)?.superview, let container = bar.superview,
              let frameView = window.contentView?.superview, container.superview === frameView else { return false }
        let own = window.frame.height - window.contentLayoutRect.maxY
        let tall = max(own, row)
        let target = NSRect(x: 0, y: frameView.bounds.height - tall, width: frameView.bounds.width, height: tall)
        // The bar in it follows at once (its autoresizing mask), so the lights can be placed in it right away.
        if container.frame != target { container.frame = target }
        return true
    }

    /// The ×, − and + come out for a pointer in one of two hover areas on macOS 12 and 13, the frame's own and the title
    /// bar's, each laid out where AppKit put the lights. Moved lights lost them again at the edge of an area left behind,
    /// and on the right never had them. Both are laid out where the lights are now.
    static func refitHover(in window: NSWindow) {
        guard isNeeded, let frame = window.contentView?.superview else { return }
        let ask = NSSelectorFromString("_updateMouseTracking")
        if frame.responds(to: ask) { frame.perform(ask) }
        window.standardWindowButton(.closeButton)?.superview?.updateTrackingAreas()
    }

    /// Once the lights have stopped moving, so a resize or a slide counts as one move.
    static func refitHoverOnceStill(in window: NSWindow) {
        guard isNeeded else { return }
        let id = ObjectIdentifier(window)
        refits[id]?.cancel()
        refits[id] = Task { [weak window] in
            try? await Task.sleep(nanoseconds: 100_000_000)
            guard !Task.isCancelled else { return }
            refits[id] = nil
            if let window = window { refitHover(in: window) }
        }
    }
    private static var refits: [ObjectIdentifier: Task<Void, Never>] = [:]

    /// For readouts and tests: how much of the shown lights' discs is drawn, in percent (100 when no view cuts one off).
    static func shown(_ window: NSWindow) -> Int {
        var all = 0, seen = 0
        for type in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
            guard let light = window.standardWindowButton(type), !light.isHiddenOrHasHiddenAncestor else { continue }
            let disc = light.convert(light.bounds, to: nil), r = min(disc.width, disc.height) / 2 - 1
            for dy in stride(from: 0.25 - r, to: r, by: 0.5) {
                for dx in stride(from: 0.25 - r, to: r, by: 0.5) where dx * dx + dy * dy <= r * r {
                    all += 1
                    let p = NSPoint(x: disc.midX + dx, y: disc.midY + dy)
                    var view = light.superview, cut = false
                    while let v = view, !cut {
                        cut = v.layer?.masksToBounds == true && !v.bounds.contains(v.convert(p, from: nil))
                        view = v.superview
                    }
                    if !cut { seen += 1 }
                }
            }
        }
        return all == 0 ? 100 : 100 * seen / all
    }
}
