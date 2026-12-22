import Foundation

/// A tab's back and forward list on an engine that can't be handed one. Cra's Chromium puts the saved list into the new
/// page (`Cra.restoreHistory`, GitHub #273); stock CEF has no way to. There the page loads its own address at once, as any
/// new page does, and the pages saved on either side of it wait here: Back at the start of the page's own list goes to the
/// nearest one behind, Forward at its end to the nearest one ahead. Nothing loads before it is asked for.
///
/// Going to one of these is an ordinary load of its address. Once it has committed, the page's own list is emptied down to
/// it (`Page.resetNavigationHistory`) and what was there joins the pages kept here, so the order stays the user's.
///
/// What a page can tell: `history.length` starts at 1 again, and its own `history.back()` ends at the start of its own list.
public struct KeptHistory: Equatable, Sendable {
    public struct Page: Codable, Equatable, Sendable {
        public var url: String
        public var title: String
        /// How far down it was scrolled as it was left. Known only of the page on screen when the list was saved or left.
        public var scrolled: Double?

        public init(url: String, title: String, scrolled: Double? = nil) { (self.url, self.title, self.scrolled) = (url, title, scrolled) }
    }

    /// The page's own list as Chromium has it (`Page.getNavigationHistory`).
    public struct Own: Equatable, Sendable {
        public struct Entry: Equatable, Sendable {
            public var id: Int
            public var page: Page

            public init(id: Int, page: Page) { (self.id, self.page) = (id, page) }
        }

        public var entries: [Entry]
        public var current: Int

        public init(entries: [Entry], current: Int) { (self.entries, self.current) = (entries, current) }

        /// From the protocol's reply; nil for anything else, and for a page that has shown nothing yet.
        public init?(reply json: String) {
            guard let object = (try? JSONSerialization.jsonObject(with: Data(json.utf8))) as? [String: Any],
                  let current = object["currentIndex"] as? Int, let list = object["entries"] as? [[String: Any]],
                  list.indices.contains(current) else { return nil }
            entries = list.map { e in
                Entry(id: e["id"] as? Int ?? -1, page: Page(url: e["url"] as? String ?? "", title: e["title"] as? String ?? ""))
            }
            self.current = current
        }
    }

    /// The pages before the page's own first entry, oldest first.
    public private(set) var behind: [Page]
    /// The pages after the page's own last entry, nearest first. They count only while the page's own list is the one page it
    /// opened with: a link followed from there ends what was ahead, as in any browser.
    public private(set) var ahead: [Page]
    /// The kept page on screen: the one the list was saved with, then the last one asked for that came.
    public private(set) var shown: Page?

    /// A page asked for and not shown yet, with what will be on either side of it.
    private struct Move: Equatable, Sendable {
        var page: Page
        var behind: [Page]
        var ahead: [Page]
    }
    private var move: Move?
    /// A page asked for is still on its way.
    public var isMoving: Bool { move != nil }

    public init(behind: [Page] = [], ahead: [Page] = []) { (self.behind, self.ahead) = (behind, ahead) }

    public var isEmpty: Bool { behind.isEmpty && ahead.isEmpty && move == nil }

    // MARK: Saving

    /// The most pages saved on each side of the current one.
    public static let limit = 25
    /// A longer address (a whole document in a data: URL) is left out of the list.
    static let longestAddress = 8192

    /// The list as it is saved (PageHistory.state) and the current page's place in it; nil while the page has nothing to save.
    public func saved(with own: Own) -> (state: Data, index: Int, url: String)? {
        let all = combined(with: own)
        guard all.pages.indices.contains(all.current), !all.pages[all.current].url.isEmpty else { return nil }
        func keeps(_ p: Page) -> Bool { !p.url.isEmpty && p.url != "about:blank" && p.url.utf8.count <= Self.longestAddress }
        let before = Array(all.pages[..<all.current].filter(keeps).suffix(Self.limit))
        let after = Array(all.pages[(all.current + 1)...].filter(keeps).prefix(Self.limit))
        guard let state = try? JSONEncoder().encode(before + [all.pages[all.current]] + after) else { return nil }
        return (state, before.count, all.pages[all.current].url)
    }

    /// A list saved by `saved(with:)`; nil for one another engine wrote.
    public init?(state: Data, index: Int) {
        guard let pages = try? JSONDecoder().decode([Page].self, from: state), pages.indices.contains(index) else { return nil }
        self.init(behind: Array(pages[..<index]), ahead: Array(pages[(index + 1)...]))
        shown = pages[index]
    }

    /// How many pages the list has, the one on screen among them.
    public var count: Int { behind.count + 1 + ahead.count }

    // MARK: Going back and forward

    /// Whether the page can go back or forward, from what its own list says.
    public func canGoBack(own: Bool) -> Bool { own || !(move?.behind ?? behind).isEmpty }
    public func canGoForward(ownBack: Bool, ownForward: Bool) -> Bool {
        ownForward || !(move?.ahead ?? (ownBack ? [] : ahead)).isEmpty
    }

    /// Back or Forward beyond the page's own list: the page to load now, nil at the very end. A press while the last one is
    /// still loading goes on from there.
    public mutating func step(_ direction: BackForwardMenu.Direction, with own: Own) -> Page? {
        go(to: combined(with: own).current + (direction == .back ? -1 : 1), with: own)
    }

    /// The page asked for is on screen: what is on either side of it is its own now. False when none was asked for.
    public mutating func arrived() -> Bool {
        guard let m = move else { return false }
        (behind, ahead, shown, move) = (m.behind, m.ahead, m.page, nil)
        return true
    }

    /// The page asked for never came (a download, a stop, another address): everything stays as it was.
    public mutating func gaveUp() { move = nil }

    private mutating func go(to position: Int, with own: Own) -> Page? {
        let all = combined(with: own)
        guard all.pages.indices.contains(position), position != all.current else { return nil }
        let page = all.pages[position]
        move = Move(page: page, behind: Array(all.pages[..<position]), ahead: Array(all.pages[(position + 1)...]))
        return page
    }

    private func combined(with own: Own) -> (pages: [Page], current: Int) {
        if let m = move { return (m.behind + [m.page] + m.ahead, m.behind.count) }
        let ahead = own.entries.count == 1 ? ahead : []
        return (behind + own.entries.map(\.page) + ahead, behind.count + own.current)
    }

    /// The script that puts a page back where it was scrolled to, as Chromium does with its own list: once it is long enough,
    /// at the latest a moment after it has loaded, and not over the user's own scrolling or a page that does it itself.
    public static func scrollScript(to down: Double) -> String {
        """
        (down => {
          if (history.scrollRestoration === 'manual') return;
          let own = false, loaded = 0;
          for (const e of ['wheel', 'touchmove', 'keydown', 'pointerdown'])
            addEventListener(e, () => { own = true; }, { capture: true, passive: true, once: true });
          (function look() {
            if (own) return;
            const room = (document.scrollingElement?.scrollHeight ?? 0) - innerHeight;
            if (document.readyState === 'complete') loaded ||= Date.now();
            if (room >= down || loaded && Date.now() - loaded > 2000) scrollTo({ top: Math.min(down, room), behavior: 'instant' });
            else setTimeout(look, 50);
          })();
        })(\(Int(max(0, down).rounded())))
        """
    }

    // MARK: The history menu

    /// The ids kept pages have in the menu's list, far above Chromium's own.
    static let firstID = 1_000_000_000

    /// `Page.getNavigationHistory`'s reply with the kept pages around the page's own.
    public func reply(with own: Own) -> String {
        let all = combined(with: own)
        let entries: [[String: Any]] = all.pages.enumerated().map { place, page in
            let ownPlace = place - behind.count
            let id = move == nil && own.entries.indices.contains(ownPlace) ? own.entries[ownPlace].id : Self.firstID + place
            return ["id": id, "url": page.url, "userTypedURL": page.url, "title": page.title, "transitionType": "link"]
        }
        let object: [String: Any] = ["currentIndex": all.current, "entries": entries]
        return (try? JSONSerialization.data(withJSONObject: object)).map { String(decoding: $0, as: UTF8.self) } ?? "{}"
    }

    /// Whether the menu's entry `id` is one of the kept pages, not one of Chromium's.
    public static func isKept(_ id: Int) -> Bool { id >= firstID }

    /// A kept page picked in the menu: the page to load now.
    public mutating func pick(_ id: Int, with own: Own) -> Page? { Self.isKept(id) ? go(to: id - Self.firstID, with: own) : nil }
}
