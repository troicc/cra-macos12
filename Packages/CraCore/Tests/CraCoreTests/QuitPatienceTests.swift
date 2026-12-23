import CraCore
import Testing

struct QuitPatienceTests {
    /// Sixty tabs on a busy Mac close over several looks: each one that finds fewer waits for the next.
    @Test func pagesThatStillCloseAreWaitedFor() {
        var patience = QuitPatience(open: 60)
        let waited = [41, 12, 1, 0].map { patience.waits(open: $0) }
        #expect(waited == [true, true, true, true])
    }

    /// One page that never says it has closed: the first look that finds nothing changed ends it.
    @Test func aPageThatNeverClosesDoesntHoldTheQuit() {
        var patience = QuitPatience(open: 4)
        let waited = [1, 1].map { patience.waits(open: $0) }
        #expect(waited == [true, false])
    }

    /// Every page closed, and the run loop still runs a whole interval later: that is stuck too.
    @Test func noPageLeftAndStillRunningIsStuck() {
        var patience = QuitPatience(open: 2)
        let waited = [0, 0].map { patience.waits(open: $0) }
        #expect(waited == [true, false])
    }
}
