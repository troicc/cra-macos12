import AppKit

/// What moves a Peek as it opens, closes and follows two fingers, through PeekLayout's and PeekSwipe's moments: the card itself
/// (PeekCardMotion), or pictures of it (PeekTransition).
@MainActor
protocol PeekMotion: AnyObject {
    /// Where the last `follow` put the card and its buttons, until it settles or closes.
    var swipeMoment: PeekLayout.Moment? { get }
    /// Out of the link (or the area) to the card's frame; `done` once it has landed.
    func open(done: @escaping () -> Void)
    /// Back into the link (or out to the area); returns how long the motion runs.
    @discardableResult func close(to target: PeekLayout.CloseTarget, done: @escaping () -> Void) -> Double
    /// Where a swipe has the card now, at once.
    func follow(_ moment: PeekLayout.Moment)
    /// Back to its place from `tug`; `done` once it is there.
    func settle(from tug: CGFloat, done: @escaping () -> Void)
    /// Nothing is left of the motion.
    func remove()

    /// The layer whose bounds are the card's frame as it is drawn, and where the opening goes from and to: for the readouts below.
    var frameLayer: CALayer? { get }
    var way: (from: CGRect, to: CGRect) { get }
}

/// What cra://debug asks of the motions, whichever moves.
@MainActor
enum PeekMotionNotes {
    /// `cra://debug?peekBounce=<label>`: the next Peek logs how far past its place the card goes as it opens (#2363).
    static var bounceLabel: String?
    /// `cra://debug?peekMotion=<label>` (off: none): each Peek logs, as it opens and closes, how narrow its card got on the
    /// way against its own width, and whether the page behind moved: "Cra peek motion <label>: opens narrowest=0.21
    /// behind=moves". With Reduce Motion on the card stays at its place (1.00) and the page behind doesn't travel (still).
    static var motionLabel: String?
    /// The page behind was last drawn back or brought home on a spring (PeekTransition.scaleBackdrop).
    static var backdropTravels = false
    /// A frame: what a motion takes to reach the screen.
    fileprivate static let lead: TimeInterval = 1.0 / 60
}

extension PeekMotion {
    /// What `peekBounce` and `peekMotion` want of an opening that runs for `duration`, read from the card as it is drawn.
    func noteOpening(over duration: Double) {
        if let label = PeekMotionNotes.bounceLabel { noteBounce(label, over: duration) }
        noteMotion("opens", over: duration)
    }

    private func noteBounce(_ label: String, over duration: Double) {
        PeekMotionNotes.bounceLabel = nil
        let layer = frameLayer, (from, to) = way
        var widest: CGFloat = 0
        for ms in stride(from: 200, through: Int(duration * 1000), by: 10) {
            DispatchQueue.main.asyncAfter(deadline: .now() + PeekMotionNotes.lead + Double(ms) / 1000) {
                widest = max(widest, layer?.presentation()?.bounds.width ?? 0)
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + PeekMotionNotes.lead + duration + 0.1) {
            let past: CGFloat = 100 * (widest - to.width) / max(1, to.width - from.width)
            let rests: CGFloat = (layer?.bounds.width ?? 0) - to.width
            CraLog.note(String(format: "Cra peek bounce %@: past=%.2f%% rests=%.2f", label, past, rests))
        }
    }

    func noteMotion(_ name: String, over duration: Double) {
        guard let label = PeekMotionNotes.motionLabel else { return }
        let behind = PeekMotionNotes.backdropTravels ? "moves" : "still"
        let layer = frameLayer, width = way.to.width
        var narrowest = CGFloat.greatestFiniteMagnitude
        for ms in stride(from: 0, through: Int(duration * 1000), by: 10) {
            DispatchQueue.main.asyncAfter(deadline: .now() + PeekMotionNotes.lead + Double(ms) / 1000) {
                narrowest = min(narrowest, layer?.presentation()?.bounds.width ?? narrowest)
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + PeekMotionNotes.lead + duration + 0.05) {
            let part: CGFloat = narrowest / max(1, width)
            CraLog.note(String(format: "Cra peek motion %@: %@ narrowest=%.2f behind=%@", label, name, part, behind))
        }
    }
}
