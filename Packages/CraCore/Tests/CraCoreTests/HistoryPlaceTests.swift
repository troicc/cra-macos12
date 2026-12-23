import CraCore
import Foundation
import Testing

/// How a page moved its own address, from its place in the engine's list, for an engine that doesn't say (stock CEF,
/// docs/macos12.md): history-title-pushstate and pinned-away-shows-page-title read the titles that go by it.
struct HistoryPlaceTests {
    private let home = HistoryPlace(index: 2, count: 3, before: "https://example.com/news")

    @Test func pushStateIsAPageOfItsOwn() {
        #expect(!HistoryPlace(index: 3, count: 4, before: "https://example.com/").renames(home, at: "https://example.com/"))
    }

    @Test func replaceStateIsTheSamePage() {
        #expect(home.renames(home, at: "https://example.com/"))
    }

    /// Back, or Forward, between two pages that the page pushed itself.
    @Test func goingBackIsAnotherPage() {
        #expect(!HistoryPlace(index: 1, count: 3, before: "https://example.com/start").renames(home, at: "https://example.com/"))
    }

    /// A page pushed after going back takes the place of what was ahead: the list can be as long as before.
    @Test func aPagePushedAfterGoingBackIsAPageOfItsOwn() {
        let back = HistoryPlace(index: 1, count: 3, before: "https://example.com/start")
        #expect(!HistoryPlace(index: 2, count: 3, before: "https://example.com/news").renames(back, at: "https://example.com/news"))
    }

    /// A tab used all day (a mail or a video site's): each new page drops the first, so only the one behind it says it is new.
    @Test func aFullListStillTellsThemApart() {
        let last = HistoryPlace(index: 49, count: 50, before: "https://example.com/watch?v=1")
        #expect(!HistoryPlace(index: 49, count: 50, before: "https://example.com/watch?v=2").renames(last, at: "https://example.com/watch?v=2"))
        #expect(last.renames(last, at: "https://example.com/watch?v=2"))
    }

    /// The first address a page has, and one after Cra cut the list (KeptHistory).
    @Test func withNothingBeforeItIsAPageOfItsOwn() {
        #expect(!HistoryPlace(index: 0, count: 1).renames(HistoryPlace(), at: ""))
        #expect(HistoryPlace(index: 0, count: 1).renames(HistoryPlace(index: 0, count: 1), at: "https://example.com/"))
    }
}
