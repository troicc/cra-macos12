import CoreGraphics
import Testing
@testable import CraCore

/// The developer bar in a narrow card: its address keeps room, and no button is pushed past the card's edge.
struct DeveloperBarRoomTests {
    /// The bar with `pins` pinned extensions: what each part frees, in the order they go.
    private func parts(pins: Int) -> [(part: DeveloperBarRoom.Part, width: CGFloat)] {
        var all: [(part: DeveloperBarRoom.Part, width: CGFloat)] = (0..<pins).map { (part: .pin($0), width: 28) }
        all += [(.captures, 73), (.split, 28), (.network, 28), (.extensions, 44), (.inspect, 28), (.copy, 56), (.console, 28)]
        return all
    }

    @Test func aWideBarShowsEverything() {
        #expect(DeveloperBarRoom.hidden(room: 400, needed: 300, parts: parts(pins: 3)).isEmpty)
        #expect(DeveloperBarRoom.hidden(room: 120, needed: 110, parts: parts(pins: 0)).isEmpty, "a short address needs no more than its own width")
    }

    /// Pinned extensions go first, then Capture and Split View; the DevTools buttons stay while the address has a dozen characters.
    @Test func theExtrasMakeWayBeforeTheTools() {
        #expect(DeveloperBarRoom.hidden(room: 130, needed: 400, parts: parts(pins: 2)) == [.pin(0), .pin(1)])
        #expect(DeveloperBarRoom.hidden(room: 100, needed: 400, parts: parts(pins: 1)) == [.pin(0), .captures])
        #expect(DeveloperBarRoom.hidden(room: 60, needed: 400, parts: parts(pins: 0)) == [.captures, .split])
    }

    /// Where the buttons alone don't fit, they go until the address has its minimum: Console last.
    @Test func aCardTooNarrowForItsButtons() {
        #expect(DeveloperBarRoom.hidden(room: -60, needed: 400, parts: parts(pins: 0)) == [.captures, .split, .network, .extensions])
        let all = DeveloperBarRoom.hidden(room: -400, needed: 400, parts: parts(pins: 0))
        #expect(all.last == .console && all.count == 7)
    }
}
