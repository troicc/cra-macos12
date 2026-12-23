import CraCore
import Testing

struct QuitPatienceTests {
    /// Sixty tabs on a busy Mac close over several looks: each one that finds fewer waits for the next.
    @Test func pagesThatStillCloseAreWaitedFor() {
        var patience = QuitPatience(open: 60)
        #expect(patience.waits(open: 41))
        #expect(patience.waits(open: 12))
        #expect(patience.waits(open: 1))
        #expect(patience.waits(open: 0))
    }

    /// One page that never says it has closed: the first look that finds nothing changed ends it.
    @Test func aPageThatNeverClosesDoesntHoldTheQuit() {
        var patience = QuitPatience(open: 4)
        #expect(patience.waits(open: 1))
        #expect(!patience.waits(open: 1))
    }

    /// Every page closed, and the run loop still runs a whole interval later: that is stuck too.
    @Test func noPageLeftAndStillRunningIsStuck() {
        var patience = QuitPatience(open: 2)
        #expect(patience.waits(open: 0))
        #expect(!patience.waits(open: 0))
    }
}
