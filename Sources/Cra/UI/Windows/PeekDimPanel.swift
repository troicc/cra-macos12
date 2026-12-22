import AppKit

/// Covers a browser window's page area while a Peek shows on it; a click on it ends the Peek. It
/// leaves the window's edge band uncovered (PeekLayout.dismissArea), so a press there resizes the
/// window and the Peek stays, as in Arc, where the Peek is a card inside the window, and the
/// sidebar, whose rows open their tabs while the Peek waits on its own (#242). Two fingers on the trackpad
/// over it are Arc's swipe to dismiss the Peek (PeekSwipe, #944): the page under it doesn't scroll in Arc either.
final class PeekDimPanel: NSPanel {
    private final class Shade: NSView {
        var onClick: () -> Void = {}
        var peekOpens = false
        var onScroll: (NSEvent) -> Void = { _ in }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override var mouseDownCanMoveWindow: Bool { false }
        override func mouseDown(with event: NSEvent) { if !(peekOpens && event.clickCount > 1) { onClick() } }
        override func rightMouseDown(with event: NSEvent) { onClick() }
        override func scrollWheel(with event: NSEvent) { onScroll(event) }
    }

    init(covering area: NSRect, of parent: NSWindow, onClick: @escaping () -> Void, onScroll: @escaping (NSEvent) -> Void = { _ in }) {
        super.init(contentRect: area, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        isMovable = false
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        let shade = Shade(frame: NSRect(origin: .zero, size: area.size))
        shade.onClick = onClick
        shade.onScroll = onScroll
        shade.wantsLayer = true
        // The page fades instead (MainWindowController.showPeekVeil); this only catches the click,
        // and a window passes clicks through where it is fully clear.
        shade.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.01).cgColor
        shade.layer?.cornerRadius = LittleWindow.cornerRadius(of: parent)
        shade.layer?.cornerCurve = .continuous
        shade.autoresizingMask = [.width, .height]
        contentView = shade
        self.shade = shade
        cardShadow.shadowColor = NSColor.black.cgColor
        cardShadow.shadowOpacity = PeekLayout.shadowOpacity
        cardShadow.shadowRadius = PeekLayout.shadowRadius
        cardShadow.shadowOffset = CGSize(width: 0, height: -PeekLayout.shadowDrop)
        cardShadow.isHidden = true
        shade.layer?.addSublayer(cardShadow)
        roundCorners(of: parent)
    }

    /// The Peek card's shadow, cast here behind it rather than by the window server, whose shadow drew a line round
    /// the card that Arc's has none of (#2005). Only its shape draws: the layer itself is clear. PeekCardMotion moves it with the card.
    let cardShadow = CALayer()
    private weak var shade: Shade?

    /// The Peek is opening: the second press of a double click on its link, beside where the card will be, doesn't close it.
    var peekOpens = false { didSet { shade?.peekOpens = peekOpens } }

    /// With the Peek in the browser window (PeekInWindow.swift), the view there that holds what this panel shows, and what
    /// follows its frame.
    var inWindowHost: NSView?
    var onFrame: (() -> Void)?
    override func setFrame(_ frameRect: NSRect, display flag: Bool) {
        super.setFrame(frameRect, display: flag)
        onFrame?()
    }

    private var shadowCard: NSRect?

    /// The card's frame on screen while it shows, nil while it doesn't.
    func castShadow(of card: NSRect?) {
        shadowCard = card
        placeShadow()
    }

    private func placeShadow() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        guard let card = shadowCard, card.width > 0, card.height > 0 else { cardShadow.isHidden = true; return }
        let local = NSRect(x: card.minX - frame.minX, y: card.minY - frame.minY, width: card.width, height: card.height)
        cardShadow.frame = local
        cardShadow.shadowPath = Self.outline(of: local.size)
        cardShadow.isHidden = false
    }

    /// The shape a card of `size` casts its shadow in.
    static func outline(of size: CGSize) -> CGPath {
        let r = min(PeekLayout.cornerRadius, size.width / 2, size.height / 2)
        return CGPath(roundedRect: CGRect(origin: .zero, size: size), cornerWidth: r, cornerHeight: r, transform: nil)
    }

    /// cra://debug?peekShadow (#2005): the shadow cast for the card, from the card's own frame.
    var shadowReadout: String { shadowReadout(of: nil) }

    /// The same for a card on its way (PeekCardMotion): both as they are drawn now, the card at `drawn` on screen.
    func shadowReadout(of drawn: NSRect?) -> String {
        guard let card = drawn ?? shadowCard, !cardShadow.isHidden else { return "none" }
        let f = drawn == nil ? cardShadow.frame : cardShadow.presentation()?.frame ?? cardShadow.frame
        let dx = f.minX + frame.minX - card.minX, dy = f.minY + frame.minY - card.minY
        return String(format: "%.0fx%.0f off the card by %.1f,%.1f radius %.1f opacity %.2f drop %.1f", f.width, f.height, dx, dy,
                      cardShadow.shadowRadius, cardShadow.shadowOpacity, -cardShadow.shadowOffset.height)
    }

    /// Follows the browser window as it moves or resizes under the Peek, and its sidebar.
    func reposition(covering area: NSRect, of parent: NSWindow) {
        if frame != area { setFrame(area, display: true) }
        roundCorners(of: parent)
        placeShadow()
    }

    /// Only the corners on the window's own edge are rounded; beside the sidebar it is straight.
    private func roundCorners(of parent: NSWindow) {
        let besideSidebar = frame.minX > parent.frame.minX + PeekLayout.dismissInset + 0.5
        shade?.layer?.maskedCorners = besideSidebar ? [.layerMaxXMinYCorner, .layerMaxXMaxYCorner]
            : [.layerMinXMinYCorner, .layerMaxXMinYCorner, .layerMinXMaxYCorner, .layerMaxXMaxYCorner]
    }

    /// A scroll event as the window server hands one to the panel (cra://debug?peekSwipe).
    func scroll(_ event: NSEvent) { shade?.scrollWheel(with: event) }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}
