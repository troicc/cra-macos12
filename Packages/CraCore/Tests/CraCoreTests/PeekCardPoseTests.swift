import CoreGraphics
import CraCore
import Testing

/// The Peek's own card on its way, page and buttons with it (PeekCardPose), against the places PeekLayout and PeekSwipe give Arc's.
struct PeekCardPoseTests {
    static let card = PeekLayout.card(in: PeekLayout.area(window: CGSize(width: 1728, height: 1084), contentMinX: 347))
    static let column = PeekLayout.column(beside: card)
    static let link = CGRect(x: 407, y: 921, width: 68, height: 31)
    static let area = PeekLayout.area(window: CGSize(width: 1728, height: 1084), contentMinX: 347)

    /// Where a layer's transform, applied about `anchor`, draws `rect`.
    static func drawn(_ rect: CGRect, by transform: CGAffineTransform, about anchor: CGPoint) -> CGRect {
        rect.offsetBy(dx: -anchor.x, dy: -anchor.y).applying(transform).offsetBy(dx: anchor.x, dy: anchor.y)
    }

    static func far(_ a: CGRect, _ b: CGRect) -> CGFloat {
        max(abs(a.minX - b.minX), abs(a.minY - b.minY), abs(a.maxX - b.maxX), abs(a.maxY - b.maxY))
    }

    /// A point of a layer's bounds, as its anchor point names it.
    static func at(_ anchor: CGPoint, in frame: CGRect) -> CGPoint {
        CGPoint(x: frame.minX + frame.width * anchor.x, y: frame.minY + frame.height * anchor.y)
    }

    /// All the way out of the link and out of the whole area, whatever point the layers turn about: the page has the card's full
    /// size, drawn as wide as the frame from its top left, and the buttons ride the frame's corner.
    @Test(arguments: [CGPoint.zero, CGPoint(x: 0.5, y: 0.5), CGPoint(x: 0, y: 1)])
    func thePageAndTheButtonsGoWithTheCard(anchor: CGPoint) {
        for source in [Self.link, Self.area] {
            for m in PeekLayout.samples(over: PeekLayout.openDuration, { PeekLayout.opening(from: source, to: Self.card, at: $0) }) {
                let pose = PeekCardPose(m, card: Self.card, column: Self.column, cardAnchor: anchor, columnAnchor: anchor)
                #expect(pose.frame == m.frame && pose.opacity == m.cardOpacity && pose.columnOpacity == m.buttonsOpacity)
                let page = Self.drawn(CGRect(origin: .zero, size: Self.card.size), by: pose.content,
                                      about: Self.at(anchor, in: CGRect(origin: .zero, size: m.frame.size)))
                #expect(Self.far(page, PeekLayout.content(in: m.frame, card: Self.card)) < 1e-9)
                #expect(abs(page.minX) < 1e-9 && abs(page.maxY - m.frame.height) < 1e-9 && abs(page.width - m.frame.width) < 1e-9)
                let buttons = Self.drawn(Self.column, by: pose.column, about: Self.at(anchor, in: Self.column))
                #expect(Self.far(buttons, PeekLayout.column(Self.column, card: Self.card, frame: m.frame)) < 1e-9)
            }
        }
    }

    /// The last moment is the card at rest to the bit, so letting its layers go changes nothing on screen.
    @Test func itLandsExactlyInItsPlace() throws {
        let opened = try #require(PeekLayout.samples(over: PeekLayout.openDuration) { PeekLayout.opening(from: Self.link, to: Self.card, at: $0) }.last)
        let settled = try #require(PeekLayout.samples(over: PeekSwipe.settleDuration) {
            PeekSwipe.moment(card: Self.card, column: Self.column, tug: PeekSwipe.settling(from: 9, at: $0))
        }.last)
        for m in [opened, settled] {
            let pose = PeekCardPose(m, card: Self.card, column: Self.column)
            #expect(pose.frame == Self.card && pose.content == .identity && pose.column == .identity)
            #expect(pose.cornerRadius == PeekLayout.cornerRadius && pose.opacity == 1 && pose.columnOpacity == 1)
        }
    }

    /// The corners are 8 pt however far the card is scaled, and never more than half of a small link.
    @Test func theCornersStayRoundTheWholeWay() {
        for m in PeekLayout.samples(over: PeekLayout.openDuration, { PeekLayout.opening(from: Self.link, to: Self.card, at: $0) }) {
            #expect(PeekCardPose(m, card: Self.card, column: Self.column).cornerRadius == 8)
        }
        let word = CGRect(x: 500, y: 500, width: 40, height: 12)
        let start = PeekLayout.opening(from: word, to: Self.card, at: 0)
        #expect(PeekCardPose(start, card: Self.card, column: Self.column).cornerRadius == 6)
    }

    /// Under two fingers the whole card shrinks about its middle, and the buttons go their own way at their own size.
    @Test(.bug("https://github.com/crabrowser/cra/issues/944"), arguments: [6, 36, -36] as [CGFloat])
    func twoFingersHaveTheCardAndItsButtons(tug: CGFloat) throws {
        let m = PeekSwipe.moment(card: Self.card, column: Self.column, tug: tug)
        let pose = PeekCardPose(m, card: Self.card, column: Self.column)
        #expect(pose.frame == PeekSwipe.card(Self.card, tug: tug) && pose.opacity == 1 && pose.columnOpacity == 1)
        let page = Self.drawn(CGRect(origin: .zero, size: Self.card.size), by: pose.content, about: .zero)
        #expect(Self.far(page, CGRect(origin: .zero, size: m.frame.size)) < 1e-9)
        let buttons = Self.drawn(Self.column, by: pose.column, about: Self.column.origin)
        #expect(Self.far(buttons, try #require(m.column)) < 1e-9 && abs(buttons.width - Self.column.width) < 1e-9)
    }

    /// The card moves itself only with its page in it and both in the browser window: DevTools docked on stock CEF take the page
    /// back into a window of its own, which no layer of the card's can carry.
    @Test func onlyACardWithItsPageInItMoves() {
        #expect(PeekCardPose.movesCard(drawnInWindow: true, pageInCard: true))
        #expect(!PeekCardPose.movesCard(drawnInWindow: true, pageInCard: false))
        #expect(!PeekCardPose.movesCard(drawnInWindow: false, pageInCard: true))
    }

    // MARK: Moments in between

    /// Core Animation draws straight between two samples: they start and end on the motion's own moments, evenly spaced, and lie
    /// close enough for a display that draws between them.
    @Test func aMotionIsSampledCloselyAndToItsEnd() {
        let runs: [Double] = [PeekLayout.openDuration, PeekLayout.closeScaleDuration, PeekLayout.originCloseDuration, PeekSwipe.settleDuration, 0.15, 3]
        for d in runs {
            var times: [Double] = []
            _ = PeekLayout.samples(over: d) { times.append($0); return .init(frame: .zero, sourceOpacity: 0, buttonsOpacity: 0) }
            #expect(times.first == 0 && times.last == d)
            let gaps = zip(times, times.dropFirst()).map { $1 - $0 }
            #expect(gaps.allSatisfy { $0 > 0 && $0 <= 1.0 / 240 + 1e-9 && abs($0 - gaps[0]) < 1e-9 }, "\(d) s")
        }
        let open = PeekLayout.samples(over: PeekLayout.openDuration) { PeekLayout.opening(from: Self.link, to: Self.card, at: $0) }
        let step = PeekLayout.openDuration / Double(open.count - 1)
        for i in open.indices.dropLast(2) where step * Double(i) >= 0.03 {
            let exact = PeekLayout.opening(from: Self.link, to: Self.card, at: step * (Double(i) + 0.5)).frame
            let a = open[i].frame, b = open[i + 1].frame
            #expect(abs((a.width + b.width) / 2 - exact.width) < 0.3 && abs((a.height + b.height) / 2 - exact.height) < 0.65, "\(i)")
        }
    }

    /// Closed while it still opens, the card turns round where it is, as faint as it is there, and is home in the usual time;
    /// from a picture of the whole card it jumped to its full size first.
    @Test func aCloseGoesOnFromHalfwayOpen() {
        for t in [0.02, 0.05, 0.1, 0.2] {
            let half = PeekLayout.opening(from: Self.link, to: Self.card, at: t)
            let begins = PeekLayout.closing(from: half, to: .link(Self.link), swiped: false, at: 0)
            #expect(Self.far(begins.frame, half.frame) < 1e-9)
            #expect(abs(begins.cardOpacity - half.cardOpacity) < 1e-9 && abs(begins.buttonsOpacity - half.buttonsOpacity) < 1e-9)
            let ends = PeekLayout.closing(from: half, to: .link(Self.link), swiped: false, at: PeekLayout.closeScaleDuration)
            #expect(ends.frame == Self.link && ends.cardOpacity == 0 && ends.buttonsOpacity == 0)
            // With Reduce Motion on it fades from as faint as it is.
            let still = PeekLayout.opening(from: Self.link, to: Self.card, at: t / 2, reduceMotion: true)
            let fades = PeekLayout.closing(from: still, to: .link(Self.link), swiped: false, at: 0, reduceMotion: true)
            #expect(fades.frame == Self.card && abs(fades.cardOpacity - still.cardOpacity) < 1e-9)
        }
    }

    /// The link a page names as the button goes down is the Peek's only for that click: under a second old, the pointer still on it.
    @Test func aPressStandsForItsOwnClick() {
        let press = CGPoint(x: 400, y: 300)
        #expect(PeekLayout.pressStands(at: press, pointer: CGPoint(x: 402, y: 302), sincePress: 0.12))
        #expect(!PeekLayout.pressStands(at: press, pointer: CGPoint(x: 405, y: 300), sincePress: 0.12))
        #expect(!PeekLayout.pressStands(at: press, pointer: press, sincePress: PeekLayout.clickRecency))
    }
}
