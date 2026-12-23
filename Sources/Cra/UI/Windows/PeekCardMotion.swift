import AppKit

/// The Peek's own card moving, its page drawing in it from the first frame to the last, as Arc's does (PeekCardPose): out of the
/// link, back into it, and under two fingers. For a card drawn in the browser window with its page in it; pictures of the card
/// move everywhere else (PeekTransition).
///
/// The card's, its buttons' and its shadow's layers are moved by animations alone. Where they are at rest stays AppKit's to say,
/// so a card that has landed is in its place already: nothing is swapped, and neither the card nor its page is ever laid out for
/// a smaller size. The frame of the card's host cuts off the page, with the card's round corners the whole way; the card's own,
/// scaled with it, take over as it rests.
@MainActor
final class PeekCardMotion: PeekMotion {
    private let card: PeekInWindowHost
    private let buttons: PeekInWindowHost?
    /// What casts the card's shadow, under it (PeekDimPanel).
    private let shadow: CALayer?
    private let source: CGRect
    /// The motion under way; an older one's end counts for nothing.
    private var turn = 0
    /// Where the card is at rest as that one began, and what follows its end.
    private var bound: (rest: CGRect, done: () -> Void)?
    private var opened: CFTimeInterval = 0
    private(set) var swipeMoment: PeekLayout.Moment?
    /// Where two fingers left the buttons, under the card: from there they no longer ride its corner.
    private var columnAside: CGRect?

    /// `source`: the link the card grows out of, or the whole area, in the browser window's coordinates, as the hosts' frames are.
    init(card: PeekInWindowHost, buttons: PeekInWindowHost?, shadow: CALayer?, source: CGRect) {
        self.card = card
        self.buttons = buttons
        self.shadow = shadow
        self.source = source
    }

    var frameLayer: CALayer? { card.layer }
    var way: (from: CGRect, to: CGRect) { (source, card.frame) }

    func open(done: @escaping () -> Void) {
        opened = CACurrentMediaTime()
        let still = ReduceMotion.isOn, to = card.frame
        let moments = PeekLayout.samples(over: PeekLayout.openDuration(reduceMotion: still)) {
            PeekLayout.opening(from: self.source, to: to, at: $0, reduceMotion: still)
        }
        let runs = PeekSource.forcedOpening ?? PeekLayout.openDuration(reduceMotion: still)
        run(moments, over: runs, holds: false, done: done)
        noteOpening(over: runs)
    }

    /// The page is there while the card still opens. It is in the card, so the card shows it as it is.
    func pageShows() {
        // 0: it was there before the card began to move.
        CraLog.note("peek opening card shows the page after \(opened > 0 ? Int((CACurrentMediaTime() - opened) * 1000) : 0) ms")
    }

    @discardableResult
    func close(to target: PeekLayout.CloseTarget, done: @escaping () -> Void) -> Double {
        let start = now, swiped = swipeMoment != nil, still = ReduceMotion.isOn
        let duration = PeekLayout.closeDuration(to: target, swiped: swiped, reduceMotion: still)
        let moments = PeekLayout.samples(over: duration) {
            PeekLayout.closing(from: start, to: target, swiped: swiped, at: $0, reduceMotion: still)
        }
        swipeMoment = nil
        // Held at its end, out of sight, until the card goes.
        run(moments, over: duration, holds: true, done: done)
        noteMotion("closes", over: duration)
        return duration
    }

    func follow(_ moment: PeekLayout.Moment) {
        swipeMoment = moment
        columnAside = moment.column
        run([moment, moment], over: 0.01, holds: true, done: {})
    }

    func settle(from tug: CGFloat, done: @escaping () -> Void) {
        let rest = card.frame, column = buttons?.frame ?? .zero
        let moments = PeekLayout.samples(over: PeekSwipe.settleDuration) {
            PeekSwipe.moment(card: rest, column: column, tug: PeekSwipe.settling(from: tug, at: $0))
        }
        swipeMoment = nil
        run(moments, over: PeekSwipe.settleDuration, holds: false, done: done)
    }

    /// The card's place moved while it was on its way there (⌘S, the window's size): it is there at once. Under two fingers it
    /// goes by the new place from their next move on.
    func placeMoved() {
        guard swipeMoment == nil, let bound, bound.rest != card.frame else { return }
        remove()
        bound.done()
    }

    func remove() {
        turn += 1
        bound = nil
        swipeMoment = nil
        columnAside = nil
        for layer in [card.layer, card.content.layer, buttons?.layer, shadow].compactMap({ $0 }) {
            for key in layer.animationKeys() ?? [] where key.hasPrefix(Self.key) { layer.removeAnimation(forKey: key) }
        }
        card.layer?.masksToBounds = false
        card.isOnItsWay = false
    }

    /// The card's frame as it is drawn now.
    var drawnFrame: CGRect { card.layer?.presentation()?.frame ?? card.frame }

    /// The card as it is on screen now: what a close goes on from, also one that comes while it opens or finds its link elsewhere.
    private var now: PeekLayout.Moment {
        if let swipeMoment { return swipeMoment }
        guard let drawn = card.layer?.presentation() else { return .init(frame: card.frame, sourceOpacity: 0, buttonsOpacity: 1) }
        return .init(frame: drawn.frame, sourceOpacity: 1 - Double(drawn.opacity),
                     buttonsOpacity: Double(buttons?.layer?.presentation()?.opacity ?? 1), column: columnAside)
    }

    private static let key = "peekCard."

    /// `moments`, evenly spaced over `duration`, on every layer, from the frame these changes reach the screen in. `holds`: the last
    /// one stays until `remove`; else the layers are where AppKit has them again, which is where a motion home ends.
    private func run(_ moments: [PeekLayout.Moment], over duration: Double, holds: Bool, done: @escaping () -> Void) {
        guard let layer = card.layer, let shell = card.content.layer else { done(); return }
        turn += 1
        let turn = turn, rest = card.frame, column = buttons?.frame ?? .zero
        let poses = moments.map {
            PeekCardPose($0, card: rest, column: column, cardAnchor: layer.anchorPoint, columnAnchor: buttons?.layer?.anchorPoint ?? .zero)
        }
        func play(_ layer: CALayer, _ keyPath: String, _ values: [Any]) {
            let a = CAKeyframeAnimation(keyPath: keyPath)
            a.values = values
            a.calculationMode = .linear
            a.duration = duration
            a.fillMode = .both
            a.isRemovedOnCompletion = !holds
            layer.add(a, forKey: Self.key + keyPath)
        }
        func play(_ layer: CALayer, frames: [CGRect]) {
            let anchor = layer.anchorPoint
            play(layer, "bounds", frames.map { NSValue(rect: CGRect(origin: .zero, size: $0.size)) })
            play(layer, "position", frames.map { NSValue(point: CGPoint(x: $0.minX + $0.width * anchor.x, y: $0.minY + $0.height * anchor.y)) })
        }
        bound = (rest, done)
        card.isOnItsWay = true
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        CATransaction.setCompletionBlock { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.turn == turn else { return }
                done()
            }
        }
        layer.cornerCurve = .continuous
        layer.masksToBounds = true
        play(layer, frames: poses.map(\.frame))
        play(layer, "cornerRadius", poses.map(\.cornerRadius))
        play(layer, "opacity", poses.map(\.opacity))
        play(layer, "sublayerTransform", poses.map { NSValue(caTransform3D: CATransform3DMakeAffineTransform($0.content)) })
        play(shell, "cornerRadius", [0, 0])
        if let buttons = buttons?.layer {
            play(buttons, "transform", poses.map { NSValue(caTransform3D: CATransform3DMakeAffineTransform($0.column)) })
            play(buttons, "opacity", poses.map(\.columnOpacity))
            // A card taken by two fingers goes over its buttons (Arc), and so into its link from there.
            if columnAside != nil { play(buttons, "zPosition", [layer.zPosition - 0.5, layer.zPosition - 0.5]) }
        }
        if let shadow {
            // Where the card's frame is in the layer around the shadow.
            let by = CGPoint(x: shadow.frame.minX - rest.minX, y: shadow.frame.minY - rest.minY)
            play(shadow, frames: poses.map { $0.frame.offsetBy(dx: by.x, dy: by.y) })
            play(shadow, "shadowPath", poses.map { PeekDimPanel.outline(of: $0.frame.size) })
            play(shadow, "opacity", poses.map(\.opacity))
        }
        CATransaction.commit()
    }
}
