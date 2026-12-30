import CraCore
import Foundation
import Testing

/// A page whose site held back its style sheets or scripts (Cloudflare's challenge) is loaded once more when that helps.
struct HeldBackFilesTests {
    private let t = Date(timeIntervalSince1970: 1_798_000_000)
    private func at(_ s: Double) -> Date { t.addingTimeInterval(s) }

    @Test func knowsTheAnswer() {
        #expect(HeldBackFiles.isHeldBack(status: 403, mitigated: "challenge"))
        #expect(HeldBackFiles.isHeldBack(status: 503, mitigated: " Challenge"))
        // A file that is simply forbidden, or gone, stays that however often it is asked for.
        #expect(!HeldBackFiles.isHeldBack(status: 403, mitigated: ""))
        #expect(!HeldBackFiles.isHeldBack(status: 404, mitigated: "challenge"))
        #expect(!HeldBackFiles.isHeldBack(status: 200, mitigated: "challenge"))
    }

    /// The log-in page: its style sheets at 0.3 s, the site's check passed at 4.6 s.
    @Test func loadsAgainOnceTheCheckIsPassed() {
        var h = HeldBackFiles()
        h.heldBack(page: 3, now: at(0.3))
        h.heldBack(page: 3, now: at(0.4))
        #expect(h.count == 2)
        #expect(h.step(page: 3, isLoading: true, now: at(1)) == .wait(1))
        h.passedCheck(page: 3, now: at(4.6))
        #expect(h.step(page: 3, isLoading: false, now: at(4.6)) == .wait(1))
        #expect(h.step(page: 3, isLoading: false, now: at(5.6)) == .load)
        // Still loading then: the page first.
        #expect(h.step(page: 3, isLoading: true, now: at(5.6)) == .wait(1))
    }

    @Test func withoutACheckAWhileLater() {
        var h = HeldBackFiles()
        h.heldBack(page: 1, now: at(0))
        #expect(h.step(page: 1, isLoading: false, now: at(2)) == .wait(4))
        #expect(h.step(page: 1, isLoading: false, now: at(6)) == .load)
        // A page that never ends loading.
        #expect(h.step(page: 1, isLoading: true, now: at(14)) == .wait(1))
        #expect(h.step(page: 1, isLoading: true, now: at(15)) == .load)
    }

    @Test func anotherPageIsAnotherMatter() {
        var h = HeldBackFiles()
        #expect(h.step(page: 0, isLoading: false, now: at(0)) == .nothing)
        h.passedCheck(page: 0, now: at(0))
        #expect(h.step(page: 0, isLoading: false, now: at(9)) == .nothing)
        h.heldBack(page: 1, now: at(0))
        #expect(h.step(page: 2, isLoading: false, now: at(9)) == .nothing)
        h.heldBack(page: 2, now: at(20))
        #expect(h.count == 1)
        #expect(h.step(page: 2, isLoading: false, now: at(21)) == .wait(5))
        // The check of the page before.
        h.passedCheck(page: 1, now: at(21))
        #expect(h.step(page: 2, isLoading: false, now: at(23)) == .wait(3))
    }

    /// A site that goes on refusing isn't loaded for ever.
    @Test func givesUpOnASiteThatGoesOnRefusing() {
        var budget = HeldBackFiles.Budget()
        func mayLoad(_ site: String, at seconds: Double) -> Bool { budget.take(site, now: at(seconds)) }
        #expect(mayLoad("a.example", at: 0))
        #expect(mayLoad("a.example", at: 10))
        #expect(!mayLoad("a.example", at: 20))
        #expect(mayLoad("b.example", at: 20))
        #expect(!mayLoad("a.example", at: 599))
        #expect(mayLoad("a.example", at: 601))
        #expect(!mayLoad("a.example", at: 602))
    }
}
