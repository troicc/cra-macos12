import CoreGraphics

/// Where a Peek's own card and its buttons are at one moment of its motion (PeekLayout.opening and closing, PeekSwipe.moment),
/// as their layers take it (PeekCardMotion). Arc's card is a view in its window, scaled out of the link and back with the page
/// drawing in it (docs/arc-reverse-engineering.md, "Peek's springs": `cardView`), and so is Cra's.
///
/// Frames are in the browser window's coordinates, y up. The page keeps the size it has in the card at rest the whole way, so it
/// is laid out once: it is drawn scaled by the frame's width, pinned to the frame's top left, and the frame cuts off the rest.
public struct PeekCardPose: Equatable, Sendable {
    /// Whether the card itself can move: it is drawn in the browser window, and its page draws in it. A page in a window of its own
    /// (beside docked DevTools on stock CEF) or a card in one stays behind, so pictures of the card move there (PeekTransition).
    public static func movesCard(drawnInWindow: Bool, pageInCard: Bool) -> Bool { drawnInWindow && pageInCard }

    /// The card's frame, which cuts off what is in it, and that frame's round corners.
    public let frame: CGRect
    public let cornerRadius: CGFloat
    public let opacity: Double
    /// What is in the card: a transform of the layers in the card's, about its anchor.
    public let content: CGAffineTransform
    /// The buttons beside it: a transform of their own layer, about its anchor.
    public let column: CGAffineTransform
    public let columnOpacity: Double

    /// `card` and `column` are their frames at rest; the anchors are their layers', AppKit's 0, 0.
    public init(_ moment: PeekLayout.Moment, card: CGRect, column: CGRect, cardAnchor: CGPoint = .zero, columnAnchor: CGPoint = .zero) {
        frame = moment.frame
        cornerRadius = min(PeekLayout.cornerRadius, moment.frame.width / 2, moment.frame.height / 2)
        opacity = moment.cardOpacity
        columnOpacity = moment.buttonsOpacity
        content = Self.carry(CGRect(origin: .zero, size: card.size), to: PeekLayout.content(in: moment.frame, card: card),
                             about: CGPoint(x: moment.frame.width * cardAnchor.x, y: moment.frame.height * cardAnchor.y))
        let beside = moment.column ?? PeekLayout.column(column, card: card, frame: moment.frame)
        self.column = Self.carry(column, to: beside,
                                 about: CGPoint(x: column.minX + column.width * columnAnchor.x, y: column.minY + column.height * columnAnchor.y))
    }

    /// The transform, applied about `anchor`, that draws `from` at `to`, scaled by their widths.
    static func carry(_ from: CGRect, to: CGRect, about anchor: CGPoint) -> CGAffineTransform {
        let s = from.width > 0 ? to.width / from.width : 1
        return CGAffineTransform(a: s, b: 0, c: 0, d: s, tx: to.minX - anchor.x - (from.minX - anchor.x) * s,
                                 ty: to.minY - anchor.y - (from.minY - anchor.y) * s)
    }
}
