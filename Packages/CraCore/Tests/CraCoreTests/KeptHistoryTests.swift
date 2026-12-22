import CraCore
import Foundation
import Testing

/// Back and forward across a relaunch on an engine that can't be handed a list (stock CEF, docs/macos12.md): the saved
/// pages wait beside the page's own list and join its ends (GitHub #273).
struct KeptHistoryTests {
    private typealias Page = KeptHistory.Page
    private func page(_ name: String) -> Page { Page(url: "https://example.com/\(name)", title: name.uppercased()) }

    /// Chromium's list with the pages named, the one at `current` on screen.
    private func own(_ names: String..., current: Int? = nil) -> KeptHistory.Own {
        .init(entries: names.enumerated().map { .init(id: 40 + $0.offset, page: page($0.element)) }, current: current ?? names.count - 1)
    }

    private func names(_ pages: [Page]) -> String { pages.map { $0.title.lowercased() }.joined(separator: " ") }

    /// What a relaunch does: the list saved with the page on screen goes to a new page that has only its own address.
    private func relaunched(_ kept: KeptHistory = .init(), with own: KeptHistory.Own) throws -> KeptHistory {
        let saved = try #require(kept.saved(with: own))
        return try #require(KeptHistory(state: saved.state, index: saved.index))
    }

    @Test(.bug("https://github.com/crabrowser/cra/issues/273"))
    func backGoesWhereItWentBeforeTheRelaunch() throws {
        var kept = try relaunched(with: own("a", "b", "c"))
        #expect(kept.canGoBack(own: false) && !kept.canGoForward(ownBack: false, ownForward: false))
        #expect(kept.step(.back, with: own("c"))?.url == "https://example.com/b")
        #expect(kept.isMoving)
        let came = kept.arrived()
        #expect(came && !kept.isMoving)
        #expect(names(kept.behind) == "a" && names(kept.ahead) == "c")
        // And on to the first page, where Back ends.
        #expect(kept.step(.back, with: own("b"))?.title == "A")
        _ = kept.arrived()
        #expect(!kept.canGoBack(own: false))
        #expect(kept.step(.back, with: own("a")) == nil)
        #expect(names(kept.ahead) == "b c")
    }

    @Test func forwardComesBackTheSameWay() throws {
        var kept = try relaunched(with: own("a", "b", "c", current: 0))
        #expect(kept.canGoForward(ownBack: false, ownForward: false) && !kept.canGoBack(own: false))
        #expect(kept.step(.forward, with: own("a"))?.title == "B")
        _ = kept.arrived()
        #expect(names(kept.behind) == "a" && names(kept.ahead) == "c")
    }

    /// A link followed after the relaunch ends what was ahead, as in any browser; the pages behind stay.
    @Test func aLinkFollowedEndsWhatWasAhead() throws {
        var kept = try relaunched(with: own("a", "b", "c", current: 1))
        #expect(names(kept.behind) == "a" && names(kept.ahead) == "c")
        #expect(!kept.canGoForward(ownBack: true, ownForward: false))
        // Back at the start of Chromium's own two pages: both are ahead now, the old one isn't.
        #expect(kept.step(.back, with: own("b", "new", current: 0))?.title == "A")
        _ = kept.arrived()
        #expect(names(kept.ahead) == "b new")
        let again = try #require(kept.saved(with: own("a")))
        #expect(names(try JSONDecoder().decode([Page].self, from: again.state)) == "a b new" && again.index == 0)
    }

    /// Back pressed twice before the first page is there goes two pages back.
    @Test func aSecondPressGoesOnFromTheFirst() throws {
        var kept = try relaunched(with: own("a", "b", "c"))
        _ = kept.step(.back, with: own("c"))
        #expect(kept.canGoBack(own: false) && kept.canGoForward(ownBack: false, ownForward: false))
        #expect(kept.step(.back, with: own("c"))?.title == "A")
        _ = kept.arrived()
        #expect(kept.behind.isEmpty && names(kept.ahead) == "b c")
    }

    /// A page asked for that never came (a download, Stop) leaves the list as it was.
    @Test func aPageThatNeverCameChangesNothing() throws {
        var kept = try relaunched(with: own("a", "b"))
        let before = kept
        _ = kept.step(.back, with: own("b"))
        kept.gaveUp()
        #expect(kept == before)
        let came = kept.arrived()
        #expect(!came)
    }

    /// The history menu lists the kept pages around Chromium's own, and a pick goes straight to one.
    @Test(.bug("https://github.com/crabrowser/cra/issues/416"))
    func theMenuListsThemAll() throws {
        var kept = try relaunched(with: own("a", "b", "c"))
        let here = own("c", "d")
        let back = BackForwardMenu.rows(history: kept.reply(with: here), direction: .back)
        #expect(back.map(\.title) == ["C", "B", "A"])
        #expect(back[0].entryID == 40 && !KeptHistory.isKept(back[0].entryID), "Chromium's own entry keeps its id")
        #expect(KeptHistory.isKept(back[2].entryID))
        #expect(kept.pick(40, with: here) == nil)
        #expect(kept.pick(back[2].entryID, with: here)?.title == "A")
        _ = kept.arrived()
        #expect(names(kept.ahead) == "b c d")
    }

    /// Saved again it is the whole list, 25 pages on each side at most, without blank pages and documents in an address.
    @Test func whatIsSavedStaysSmall() throws {
        let long = (0..<40).map { "p\($0)" }
        let entries = long.enumerated().map { KeptHistory.Own.Entry(id: $0.offset, page: page($0.element)) }
        var list = KeptHistory.Own(entries: entries, current: 39)
        var saved = try #require(KeptHistory().saved(with: list))
        #expect(saved.index == KeptHistory.limit && saved.url == "https://example.com/p39")
        list.entries[38].page.url = "about:blank"
        list.entries[37].page.url = "data:text/html," + String(repeating: "x", count: 9000)
        saved = try #require(KeptHistory().saved(with: list))
        let pages = try JSONDecoder().decode([Page].self, from: saved.state)
        #expect(pages.count == 26 && pages.allSatisfy { $0.url.hasPrefix("https:") } && pages[24].title == "P36")
        #expect(KeptHistory().saved(with: .init(entries: [.init(id: 1, page: Page(url: "", title: ""))], current: 0)) == nil)
    }

    /// Where a page was scrolled to is saved with it and known again when it opens, after a relaunch or sleep.
    @Test(.bug("https://github.com/crabrowser/cra/issues/273"))
    func theScrollComesBackWithThePage() throws {
        var here = own("a", "b")
        here.entries[1].page.scrolled = 1500
        var kept = try relaunched(with: here)
        #expect(kept.shown == Page(url: "https://example.com/b", title: "B", scrolled: 1500))
        // Left for the page behind it, scrolled on meanwhile: Forward finds it where it was left.
        var now = own("b")
        now.entries[0].page.scrolled = 1700
        _ = kept.step(.back, with: now)
        _ = kept.arrived()
        #expect(kept.shown?.title == "A" && kept.shown?.scrolled == nil)
        #expect(kept.step(.forward, with: own("a"))?.scrolled == 1700)
        #expect(KeptHistory.scrollScript(to: 1499.6).hasSuffix("})(1500)"))
    }

    /// Another engine's own serialization isn't a list of pages: the page then opens without it.
    @Test func anotherEnginesListIsLeftAlone() {
        #expect(KeptHistory(state: Data([3, 0, 0, 0, 9]), index: 0) == nil)
        #expect(KeptHistory(state: Data("[]".utf8), index: 0) == nil)
        #expect(KeptHistory.Own(reply: "{}") == nil)
        #expect(KeptHistory.Own(reply: #"{"currentIndex":0,"entries":[{"id":7,"url":"https://a.example/","title":"A"}]}"#)?.entries.first?.id == 7)
    }
}
