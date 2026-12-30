import AppKit

/// The Peek's own card moving with its page in it (PeekCardMotion): the production motion, host views (PeekInWindowHost) and
/// shadow (PeekDimPanel) in a window whose clock the test sets, read from the layers as they are drawn.
@main
enum PeekCardMotionTests {
    private static var checks = 0

    /// A page in the card: it counts how often it is laid out for another size, and what reaches it.
    private final class Page: NSView {
        var sized = 0, presses = 0, scrolls = 0
        /// It has no use for a scroll and hands it up, as the empty view a page starts out with does.
        var handsScrollsUp = false
        override func setFrameSize(_ newSize: NSSize) {
            if newSize != frame.size { sized += 1 }
            super.setFrameSize(newSize)
        }
        override func mouseDown(with event: NSEvent) { presses += 1 }
        override func scrollWheel(with event: NSEvent) {
            scrolls += 1
            // Past 50 it is going round: enough to tell, before the stack runs out.
            if handsScrollsUp, scrolls < 50 { super.scrollWheel(with: event) }
        }
    }

    /// The window's content: what no view in the card had a use for ends up here.
    private final class Root: NSView {
        var scrolls = 0
        override func scrollWheel(with event: NSEvent) { scrolls += 1 }
    }

    @MainActor
    private final class Stage {
        let window: NSWindow
        let page = Page(), shell = NSView(), card: PeekInWindowHost, buttons: PeekInWindowHost, dim: PeekDimPanel, dimHost: PeekInWindowHost
        let panels: [NSPanel]
        static let rest = CGRect(x: 235, y: 12, width: 640, height: 576), column = CGRect(x: 880, y: 440, width: 50, height: 136)
        static let link = CGRect(x: 188, y: 520, width: 121, height: 28)

        init() {
            window = NSWindow(contentRect: NSRect(x: -4000, y: -4000, width: 1000, height: 600), styleMask: .borderless, backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            let root = Root(frame: NSRect(x: 0, y: 0, width: 1000, height: 600)), origin = window.frame.origin
            root.wantsLayer = true
            window.contentView = root
            func panel(at f: CGRect) -> NSPanel {
                let p = NSPanel(contentRect: f.offsetBy(dx: origin.x, dy: origin.y), styleMask: .borderless, backing: .buffered, defer: false)
                p.isReleasedWhenClosed = false
                return p
            }
            shell.frame = CGRect(origin: .zero, size: Self.rest.size)
            shell.wantsLayer = true
            shell.layer?.cornerRadius = PeekLayout.cornerRadius
            shell.layer?.masksToBounds = true
            page.frame = shell.bounds
            page.wantsLayer = true
            page.autoresizingMask = [.width, .height]
            shell.addSubview(page)
            let column = NSView(frame: CGRect(origin: .zero, size: Self.column.size))
            panels = [panel(at: Self.rest), panel(at: Self.column)]
            card = PeekInWindowHost(shell, level: .card, panel: panels[0])
            buttons = PeekInWindowHost(column, level: .controls, panel: panels[1])
            dim = PeekDimPanel(covering: window.frame.insetBy(dx: 3, dy: 3), of: window) {}
            let shade = dim.contentView!
            dim.contentView = NSView()
            dimHost = PeekInWindowHost(shade, level: .dim, panel: dim)
            for host in [dimHost, card, buttons] { host.attach(to: window) }
            dim.castShadow(of: panels[0].frame)
            window.orderBack(nil)
            window.display()
            CATransaction.flush()
            page.sized = 0
        }

        var clock: CALayer { window.contentView!.layer! }

        /// The window's time stands still at `t` from here on.
        func setClock(_ t: Double) {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            clock.speed = 0
            clock.timeOffset = t
            CATransaction.commit()
            CATransaction.flush()
        }

        func motion(from source: CGRect = Stage.link) -> PeekCardMotion {
            PeekCardMotion(card: card, buttons: buttons, shadow: dim.cardShadow, source: source)
        }

        /// The card, what is in it, its buttons and its shadow as they are drawn, in the window.
        var drawn: (card: CGRect, page: CGRect, buttons: CGRect, shadow: CGRect, corner: CGFloat, own: CGFloat, z: CGFloat) {
            let c = card.layer!.presentation()!, b = buttons.layer!.presentation()!, s = dim.cardShadow.presentation()!
            let inside = CATransform3DGetAffineTransform(c.sublayerTransform)
            let page = CGRect(origin: .zero, size: Stage.rest.size).applying(inside).offsetBy(dx: c.frame.minX, dy: c.frame.minY)
            return (c.frame, page, b.frame, s.frame.offsetBy(dx: dimHost.frame.minX, dy: dimHost.frame.minY), c.cornerRadius,
                    shell.layer!.presentation()!.cornerRadius, b.zPosition)
        }

        /// Nothing of a motion is left on any layer.
        var isAtRest: Bool {
            let keys = [card.layer!, shell.layer!, buttons.layer!, dim.cardShadow].flatMap { $0.animationKeys() ?? [] }
            return keys.isEmpty && !card.layer!.masksToBounds && !card.isOnItsWay
        }
    }

    @MainActor
    static func main() {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        ReduceMotion.force(false)
        growsOutOfTheLink()
        landsByItself()
        turnsRoundAndAway()
        followsTwoFingers()
        takesNoPressOnItsWay()
        handsAScrollDownOnce()
        isThereAtOnceWhenItsPlaceMoves()
        staysPutWithReduceMotion()
        print("The Peek's own card: \(checks) checks passed")
    }

    private static func far(_ a: CGRect, _ b: CGRect) -> CGFloat {
        max(abs(a.minX - b.minX), abs(a.minY - b.minY), abs(a.maxX - b.maxX), abs(a.maxY - b.maxY))
    }

    @MainActor private static func turn(until done: () -> Bool, _ seconds: Double = 5) {
        let end = Date().addingTimeInterval(seconds)
        while !done(), Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.005)) }
    }

    /// Frame by frame the card is where Arc's is, 8 pt corners all the way, its page as wide from its top left, buttons and
    /// shadow with it; and its views never move, so the page is laid out once.
    @MainActor
    private static func growsOutOfTheLink() {
        let stage = Stage()
        stage.setClock(100)
        let motion = stage.motion()
        motion.open {}
        for t in [0, 0.01, 0.04, 0.08, 0.12, 0.2, 0.24, 0.3] {
            stage.setClock(100 + t)
            let want = PeekLayout.opening(from: Stage.link, to: Stage.rest, at: t), d = stage.drawn
            expect(far(d.card, want.frame) < 0.6, "\(t) s: the card is where Arc's is: \(d.card) for \(want.frame)")
            expect(d.corner == PeekLayout.cornerRadius && d.own == 0, "\(t) s: one round corner of 8 pt: \(d.corner), \(d.own)")
            expect(abs(d.page.minX - d.card.minX) < 0.01 && abs(d.page.maxY - d.card.maxY) < 0.01 && abs(d.page.width - d.card.width) < 0.01,
                   "\(t) s: the page is as wide as the card, from its top left: \(d.page) in \(d.card)")
            expect(far(d.buttons, PeekLayout.column(Stage.column, card: Stage.rest, frame: d.card)) < 0.01, "\(t) s: the buttons ride its corner")
            expect(far(d.shadow, d.card) < 0.01, "\(t) s: the shadow is the card's: \(d.shadow)")
        }
        expect(stage.drawn.card.width > Stage.rest.width, "0.3 s in it is a little past its place, as Arc's")
        expect(stage.card.frame == Stage.rest && stage.page.sized == 0, "its views stay where they are, and the page keeps its size")
        motion.remove()
        CATransaction.flush()
        expect(stage.isAtRest && stage.drawn.card == Stage.rest && stage.drawn.own == PeekLayout.cornerRadius, "let go, it is the card at rest")
        stage.window.close()
    }

    /// In real time the card lands once, when Arc's does, and is then where AppKit has it.
    @MainActor
    private static func landsByItself() {
        let stage = Stage(), motion = stage.motion()
        var landed: [CFTimeInterval] = []
        let start = CACurrentMediaTime()
        motion.open { landed.append(CACurrentMediaTime() - start) }
        turn(until: { !landed.isEmpty })
        expect(landed.count == 1 && landed[0] >= PeekLayout.openMotionDuration - 0.02, "it lands after the whole motion: \(landed)")
        expect(far(stage.drawn.card, Stage.rest) < 0.01, "in its place, before anything is let go: \(stage.drawn.card)")
        motion.remove()
        turn(until: { false }, 0.05)
        expect(landed.count == 1 && stage.isAtRest, "once")
        stage.window.close()
    }

    /// Closed halfway open it goes home from there, and a link found elsewhere turns it from where it is; only the last way home
    /// ends the Peek.
    @MainActor
    private static func turnsRoundAndAway() {
        let stage = Stage()
        stage.setClock(200)
        let motion = stage.motion()
        motion.open {}
        stage.setClock(200.06)
        let half = stage.drawn.card
        var ends: [String] = []
        let runs = motion.close(to: .link(Stage.link)) { ends.append("first") }
        stage.setClock(200.0601)
        expect(runs == PeekLayout.closeScaleDuration && abs(stage.drawn.card.width - half.width) < 1, "it turns round where it is: \(stage.drawn.card) from \(half)")
        stage.setClock(200.1)
        let turned = stage.drawn.card, elsewhere = CGRect(x: 600, y: 60, width: 80, height: 20)
        expect(turned.width < half.width, "and shrinks from there")
        motion.close(to: .link(elsewhere)) { ends.append("second") }
        stage.setClock(200.1001)
        expect(far(stage.drawn.card, turned) < 1, "its link found elsewhere, it goes on from where it is: \(stage.drawn.card) from \(turned)")
        stage.setClock(200.3)
        let home = stage.card.layer!.presentation()!
        expect(far(home.frame, elsewhere) < 0.01 && home.opacity == 0, "into the link, and stays there unseen: \(home.frame) \(home.opacity)")
        motion.remove()
        stage.window.close()

        // In real time, for who hears of the end. No turn of the run loop between the two ways home: on a slow Mac the first
        // would be over before the second began.
        let live = Stage(), again = live.motion()
        again.open {}
        turn(until: { false }, 0.05)
        ends = []
        again.close(to: .link(Stage.link)) { ends.append("first") }
        again.close(to: .link(elsewhere)) { ends.append("second") }
        turn(until: { !ends.isEmpty })
        turn(until: { false }, 0.3)
        expect(ends == ["second"], "one end: \(ends)")
        live.window.close()
    }

    /// Two fingers have the whole card at once, over its buttons; let go, it settles and they are beside it again.
    @MainActor
    private static func followsTwoFingers() {
        let stage = Stage()
        stage.setClock(300)
        let motion = stage.motion(from: .zero)
        for tug: CGFloat in [6, 36, -3] {
            let want = PeekSwipe.moment(card: Stage.rest, column: Stage.column, tug: tug)
            motion.follow(want)
            CATransaction.flush()
            let d = stage.drawn
            expect(far(d.card, want.frame) < 0.01 && far(d.shadow, want.frame) < 0.01 && far(d.page, want.frame) < 0.01, "tug \(tug): \(d.card) for \(want.frame)")
            expect(far(d.buttons, want.column!) < 0.01 && d.z < stage.card.layer!.zPosition && d.z > stage.dimHost.layer!.zPosition,
                   "tug \(tug): the buttons go their own way, under the card: \(d.buttons) at \(d.z)")
            expect(motion.swipeMoment == want, "what the fingers did last")
        }
        motion.settle(from: -3) {}
        CATransaction.flush()
        expect(motion.swipeMoment == nil && stage.drawn.card.width > Stage.rest.width, "it settles from where it was")
        motion.remove()
        stage.window.close()

        // In real time, home and done.
        let live = Stage(), again = live.motion(from: .zero)
        var settled = false
        again.follow(PeekSwipe.moment(card: Stage.rest, column: Stage.column, tug: -3))
        again.settle(from: -3) { settled = true }
        turn(until: { settled })
        again.remove()
        CATransaction.flush()
        expect(settled && live.isAtRest && live.drawn.card == Stage.rest && live.drawn.z == live.buttons.layer!.zPosition, "and is home, its buttons over all")
        live.window.close()
    }

    /// The second press of a double click on the link meets the card on its way: it is nobody's. Scrolling is the page's.
    @MainActor
    private static func takesNoPressOnItsWay() {
        let stage = Stage(), root = stage.window.contentView!, at = NSPoint(x: 600, y: 300)
        func press() {
            let e = NSEvent.mouseEvent(with: .leftMouseDown, location: at, modifierFlags: [], timestamp: 1, windowNumber: stage.window.windowNumber,
                                       context: nil, eventNumber: 0, clickCount: 2, pressure: 1)!
            root.hitTest(at)?.mouseDown(with: e)
        }
        func scroll() {
            guard let cg = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: -10, wheel2: 0, wheel3: 0),
                  let e = NSEvent(cgEvent: cg) else { return }
            root.hitTest(at)?.scrollWheel(with: e)
        }
        press()
        expect(stage.page.presses == 1, "at rest a press is the page's")
        let motion = stage.motion()
        motion.open {}
        press()
        scroll()
        expect(stage.page.presses == 1, "on its way it isn't")
        expect(stage.page.scrolls == 1, "a scroll is")
        expect(PeekInWindowHost.around(root.hitTest(NSPoint(x: 100, y: 300))) === stage.dimHost, "beside the card the backdrop has it")
        motion.remove()
        press()
        expect(stage.page.presses == 2, "landed, a press is the page's again")
        stage.window.close()
    }

    /// A scroll over the card on its way whose page has no use for it yet goes on up, once, as it does at rest. It went from
    /// the card to the page and back until the stack ran out: Cra crashed on a link opened with the fingers still scrolling.
    @MainActor
    private static func handsAScrollDownOnce() {
        let stage = Stage(), root = stage.window.contentView as! Root, at = NSPoint(x: 600, y: 300)
        stage.page.handsScrollsUp = true
        func scroll() {
            guard let cg = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: -10, wheel2: 0, wheel3: 0),
                  let e = NSEvent(cgEvent: cg) else { return }
            root.hitTest(at)?.scrollWheel(with: e)
        }
        scroll()
        expect(stage.page.scrolls == 1 && root.scrolls == 1, "at rest it goes up from the page")
        let motion = stage.motion()
        motion.open {}
        scroll()
        expect(stage.page.scrolls == 2 && root.scrolls == 2, "on its way too, once: \(stage.page.scrolls - 1) and \(root.scrolls - 1)")
        scroll()
        expect(stage.page.scrolls == 3 && root.scrolls == 3, "and so does the next")
        stage.page.handsScrollsUp = false
        scroll()
        expect(stage.page.scrolls == 4 && root.scrolls == 3, "a page that has a use for it keeps it")
        motion.remove()
        stage.window.close()
    }

    /// The window resized, or its sidebar shown, while the card is on its way: it is in its new place at once, and has landed.
    @MainActor
    private static func isThereAtOnceWhenItsPlaceMoves() {
        let stage = Stage(), motion = stage.motion()
        var landed = 0
        motion.open { landed += 1 }
        CATransaction.flush()
        motion.placeMoved()
        expect(landed == 0 && !stage.isAtRest, "its place as it was: it goes on")
        stage.panels[0].setFrame(stage.panels[0].frame.insetBy(dx: 40, dy: 10), display: false)
        stage.card.follow()
        motion.placeMoved()
        CATransaction.flush()
        expect(landed == 1 && stage.isAtRest && stage.drawn.card == Stage.rest.insetBy(dx: 40, dy: 10), "in its new place, once: \(landed) \(stage.drawn.card)")
        stage.window.close()
    }

    /// Reduce Motion: the card fades in where it is.
    @MainActor
    private static func staysPutWithReduceMotion() {
        ReduceMotion.force(true)
        let stage = Stage()
        stage.setClock(400)
        let motion = stage.motion()
        motion.open {}
        for t in [0.01, 0.07, 0.14] {
            stage.setClock(400 + t)
            let faint = stage.card.layer!.presentation()!.opacity
            expect(stage.drawn.card == Stage.rest && faint > 0 && faint < 1, "\(t) s: in its place, half there: \(stage.drawn.card) \(faint)")
        }
        motion.remove()
        stage.window.close()
        ReduceMotion.force(nil)
    }

    private static func expect(_ condition: @autoclosure () -> Bool, _ message: String) {
        guard condition() else { fatalError(message) }
        checks += 1
    }
}

// What the files under test name in the rest of the app.
enum CraLog { static func note(_ line: String) {} }
enum PeekSource { static var forcedOpening: TimeInterval? }
enum FloatingSidebarController { static let inWindow = true }
final class FloatingSidebarInWindowHost: NSView {}
final class LittleWindow: NSPanel {
    var host: PeekInWindowHost?
    var browserWindow: NSWindow?
    static func cornerRadius(of window: NSWindow) -> CGFloat { 16 }
}
final class FindBarPanel: NSPanel {
    var inWindowHost: PeekInWindowHost?
    var browserWindow: NSWindow?
}
