import AppKit
import CraEngine

/// The page class of a stock CEF (Sources/Cra/Services/CEF/StockPage.swift, docs/macos12.md) on the bridge's real header, with a
/// stand-in for Chromium that answers what each test says. The rules themselves are CraCore's (KeptHistoryTests, PageSoundTests).
enum PageScript { static let world = "cra" }
@MainActor protocol WebKitPageDelegate: AnyObject {
    func webKitPage(_ browser: CraBrowser, opensLinkTabWithURL url: String, inBackground background: Bool)
}
@MainActor enum PageLastClick {
    static func last(in page: NSView) -> (age: TimeInterval, modifiers: UInt) { (-1, 0) }
    static func taken() {}
}
extension CraBrowser { @MainActor var pageInputView: NSView { NSView() } }
enum CraLog { static func note(_ line: String) { StubEngine.log.add("note " + line) } }

@main
@MainActor
enum StockPageTests {
    static var failures = 0

    static func expect(_ ok: Bool, _ what: String) {
        print("\(ok ? "ok" : "FAILED"): \(what)")
        if !ok { failures += 1; print("  log: \(StubEngine.log)") }
    }

    /// Until `done` holds; given up after `seconds`, which a passing test never reaches however busy the Mac is.
    static func spin(_ seconds: TimeInterval = 30, until done: () -> Bool = { false }) {
        let end = Date().addingTimeInterval(seconds)
        while !done(), Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
    }

    static func page(_ url: String) -> StockPage {
        StockPage(frame: .zero, url: url, delegate: nil, incognito: false, profilePath: nil)
    }

    static func own(_ urls: [String], at current: Int) -> String {
        let entries = urls.enumerated().map { "{\"id\":\($0.offset + 1),\"url\":\"\($0.element)\",\"title\":\"\"}" }
        return "{\"currentIndex\":\(current),\"entries\":[\(entries.joined(separator: ","))]}"
    }

    static func history(_ urls: [String], at index: Int, scrolled: Double) -> [String: Any] {
        let pages = urls.enumerated().map { KeptHistory.Page(url: $0.element, title: "", scrolled: $0.offset == index ? scrolled : nil) }
        return ["history": try! JSONEncoder().encode(pages).base64EncodedString(), "index": index]
    }

    static func main() {
        backAfterARelaunch()
        backWithinThePage()
        aPageThatNeverComes()
        whatNobodyAnswers()
        sound()
        reasonsToStayAwake()
        filesHeldBack()
        print(failures == 0 ? "StockPage: all passed" : "StockPage: \(failures) failed")
        exit(failures == 0 ? 0 : 1)
    }

    /// Cloudflare lets a new visitor's page through and holds back its style sheets until its check in the page has run: a log-in
    /// form stood there bare in every incognito window. When it helps, and only then, the page is loaded once more.
    static func filesHeldBack() {
        var used = false
        StubEngine.answer = { method, _ in method == "Runtime.evaluate" ? "{\"result\":{\"value\":\(used)}}" : "{}" }
        func visit(_ site: String, posted: Bool = false, inUse: Bool = false, leaves: Bool = false) -> Bool {
            let p = page("https://\(site)/login")
            StubEngine.commit("https://\(site)/login", in: p, started: true, back: false, forward: false)
            spin(0.05)
            StubEngine.log.removeAllObjects()
            used = inUse
            p.siteHeldBackFile("https://\(site)/form.css", posted: posted)
            p.siteHeldBackFile("https://\(site)/form.js", posted: posted)
            if !posted { p.sitePassedCheck() }
            if leaves { StubEngine.commit("https://\(site)/", in: p, started: true, back: true, forward: false) }
            spin(posted || leaves ? 1.6 : 30, until: { StubEngine.log.contains { ($0 as? String)?.hasPrefix("note") == true } })
            return StubEngine.log.contains("reload")
        }
        expect(visit("a.example"), "a page without its style sheets is loaded again once the site's check is passed")
        expect(StubEngine.log.contains("note page a.example: the site held back 2 of its files, loads again"), "and the log says why")
        expect(!visit("b.example", inUse: true), "not under the hands of someone who has clicked or typed in it")
        expect(!visit("c.example", posted: true), "not the answer to a form, which would be sent again")
        expect(!visit("d.example", leaves: true), "not when another page is on screen since")
        expect(visit("a.example") && !visit("a.example"), "a site that goes on refusing is left alone after two loads")
    }

    static func backAfterARelaunch() {
        let (a, b, c) = ("https://a.example/", "https://b.example/", "https://c.example/")
        var list = own([c], at: 0)
        StubEngine.answer = { method, _ in
            switch method {
            case "Page.getNavigationHistory": return list
            case "Page.getLayoutMetrics": return #"{"cssLayoutViewport":{"pageY":400}}"#
            case "Page.resetNavigationHistory": list = own([b], at: 0); return "{}"
            default: return "{}"
            }
        }
        let p = page(c)
        p.keep(history([a, b, c], at: 2, scrolled: 1500))
        StubEngine.commit(c, in: p, started: true, back: false, forward: false)
        spin(until: { StubEngine.log.contains("script …})(1500)") })
        expect(StubEngine.log.contains("script …})(1500)"), "a page opens where it was scrolled to")
        expect(p.canGoBack && !p.canGoForward, "what was behind it still is")
        p.goBack()
        spin(until: { StubEngine.log.contains("load \(b)") })
        expect(StubEngine.log.contains("load \(b)") && !StubEngine.log.contains("goBack"), "Back loads the kept page")
        // Chromium's own list has both for a moment.
        list = own([c, b], at: 1)
        StubEngine.commit(b, in: p, started: true, back: true, forward: false)
        // Saved at that very moment, it is one list still.
        var saved = ""
        p.sendDevToolsMethod("Cra.getHistory", params: "{}") { reply, _ in saved = reply ?? "" }
        spin(until: { !saved.isEmpty })
        let object = (try? JSONSerialization.jsonObject(with: Data(saved.utf8))) as? [String: Any]
        expect(object?["index"] as? Int == 1 && object?["url"] as? String == b, "a list saved as the page comes is whole")
        expect(StubEngine.log.contains("Page.resetNavigationHistory") && p.canGoBack && p.canGoForward, "it goes on on both sides of the page")
    }

    /// The kept page is another part of the document on screen (a mailbox's list and one of its mails, "#inbox" and "#inbox/1"):
    /// Chromium only moves there, and no navigation starts.
    static func backWithinThePage() {
        let (list, mail, next) = ("https://mail.example/#inbox", "https://mail.example/#inbox/1", "https://mail.example/#inbox/2")
        var entries = own([mail], at: 0)
        StubEngine.answer = { method, _ in
            switch method {
            case "Page.getNavigationHistory": return entries
            case "Page.resetNavigationHistory": entries = own([list], at: 0); return "{}"
            default: return "{}"
            }
        }
        let p = page(mail)
        p.keep(history([list, mail], at: 1, scrolled: 0))
        StubEngine.commit(mail, in: p, started: true, back: false, forward: false)
        spin(0.1)
        StubEngine.log.removeAllObjects()
        p.goBack()
        spin(5, until: { StubEngine.log.contains("load \(list)") })
        entries = own([mail, list], at: 1)
        StubEngine.move(p, to: list, index: 1, count: 2, after: mail)
        spin(5, until: { StubEngine.log.contains("Page.resetNavigationHistory") && !p.canGoBack })
        expect(!p.canGoBack && p.canGoForward, "Back to another part of the same page has arrived")
        entries = own([list, next], at: 1)
        StubEngine.move(p, to: next, index: 1, count: 2, after: list)
        StubEngine.log.removeAllObjects()
        p.goBack()
        spin(5, until: { StubEngine.log.contains("goBack") })
        expect(StubEngine.log.contains("goBack"), "and from the page opened there Back is Chromium's own")
    }

    /// A download, or Stop: nothing has moved, and Back tries again.
    static func aPageThatNeverComes() {
        let (file, c) = ("https://files.example/a.zip", "https://c.example/")
        StubEngine.answer = { method, _ in method == "Page.getNavigationHistory" ? own([c], at: 0) : "{}" }
        let p = page(c)
        p.keep(history([file, c], at: 1, scrolled: 0))
        StubEngine.commit(c, in: p, started: true, back: false, forward: false)
        for turn in 1...2 {
            StubEngine.log.removeAllObjects()
            p.goBack()
            spin(until: { StubEngine.log.contains("load \(file)") })
            p.mainFrameStayed(file)
            expect(StubEngine.log.contains("load \(file)") && p.canGoBack && !p.canGoForward, "a page that never comes changes nothing (\(turn))")
        }
    }

    /// Chromium hands a method it doesn't know to a page that may not be there yet: no answer. StockPage says no at once.
    static func whatNobodyAnswers() {
        StubEngine.log.removeAllObjects()
        StubEngine.answer = { _, _ in nil }
        var error: String?
        page("https://a.example/").sendDevToolsMethod("Cra.discard", params: "{}") { _, e in error = e }
        expect(error != nil && StubEngine.log.count == 0, "a method of Cra's own engine gets its error at once")
        page("https://a.example/").takeSpare(withURL: "https://a.example/", history: history(["https://a.example/"], at: 0, scrolled: 0))
        expect(StubEngine.log.contains("spare"), "the bridge isn't handed a list no engine takes")
    }

    static func sound() {
        StubEngine.log.removeAllObjects()
        var answer: Int? = 3
        StubEngine.answer = { method, _ in
            switch method {
            case "DOM.resolveNode": return #"{"object":{"objectId":"o"}}"#
            case "Runtime.callFunctionOn": return answer.map { "{\"result\":{\"value\":\($0)}}" }
            default: return "{}"
            }
        }
        let p = page("https://music.example/")
        StubEngine.commit("https://music.example/", in: p, started: true, back: false, forward: false)
        spin(until: { StubEngine.log.contains("Media.enable") })
        p.mediaEvent("Media.playerCreated", params: #"{"player":{"playerId":"A"}}"#)
        spin(until: { StubEngine.log.contains("Media.disable") })
        expect(StubEngine.log.contains("Media.disable"), "a player without its element has the domain list them")
        p.mediaEvent("Media.playerCreated", params: #"{"player":{"playerId":"A","domNodeId":5}}"#)
        spin(until: { StubEngine.log.contains("sound") })
        expect(StubEngine.log.contains("sound"), "a playing one is heard")
        // Asked just before a round comes: that it hasn't answered yet says nothing.
        spin(PageSound.interval - 0.05)
        for _ in 0..<10 {
            p.mediaEvent("Media.playerEventsAdded", params: #"{"playerId":"A","events":[{"value":"{\"event\":\"kBufferingStateChanged\"}"}]}"#)
            spin(0.01)
        }
        spin(PageSound.interval)
        expect(!StubEngine.log.contains("silence"), "it stays heard through the rounds")
        var handled = ""
        p.sendDevToolsMethod("Cra.mediaSession", params: #"{"action":"pause"}"#) { reply, _ in handled = reply ?? "" }
        spin(until: { !handled.isEmpty })
        expect(handled.contains("true"), "the card's Pause goes to it")
        answer = 1
        spin(until: { StubEngine.log.contains("silence") })
        expect(StubEngine.log.contains("silence"), "muted, it falls silent")
        StubEngine.log.removeAllObjects()
        answer = 3
        spin(until: { StubEngine.log.contains("sound") })
        expect(StubEngine.log.contains("sound"), "and is heard again once its sound is on, which no event says")
        answer = nil
        spin(until: { StubEngine.log.contains("silence") })
        expect(StubEngine.log.contains("silence"), "a page that no longer answers is silent")
    }

    static func reasonsToStayAwake() {
        var notifies = "true", connected = "true"
        StubEngine.answer = { method, params in
            switch method {
            case "Runtime.evaluate" where (params["expression"] as? String)?.contains("Notification") == true: return "{\"result\":{\"value\":\(notifies)}}"
            case "Runtime.evaluate": return #"{"result":{"objectId":"prototype"}}"#
            case "Runtime.queryObjects": return #"{"objects":{"objectId":"all"}}"#
            case "Runtime.callFunctionOn": return "{\"result\":{\"value\":\(connected)}}"
            default: return "{}"
            }
        }
        func reasons() -> String {
            var got = ""
            let p = page("https://chat.example/")
            p.sendDevToolsMethod("Cra.getFreezingState", params: "{}") { reply, _ in got = reply ?? "" }
            spin(until: { !got.isEmpty })
            return withExtendedLifetime(p) { got }
        }
        let both = reasons()
        expect(both.contains("has notification permission") && both.contains("has an active WebRTC connection"), "a site that may notify and a call are said")
        (notifies, connected) = ("false", "false")
        expect(reasons() == #"{"reasons":[]}"#, "and nothing else is")
    }
}
