import AppKit
import CraEngine
import ImageIO
import UniformTypeIdentifiers

/// A Chromium page on stock CEF, the engine Cra has on macOS 12 (docs/macos12.md). Upstream's engine answers the `Cra.*`
/// methods in code of its own; this one knows none of them. What can be said or done from outside the engine is answered
/// here, the way a WebKit page answers them (WebKitBrowser). The rest gets its error at once, and each caller has a path for
/// that: a tab Chromium can't discard closes and loads again when it is shown, for one.
final class StockPage: CraBrowser {
    /// The tab's back and forward list where Chromium's own ends (KeptHistory).
    private var kept = KeptHistory()
    /// The navigation that takes the page to a kept one, by `navigationStarts`, and its address.
    private var arrival: (start: Int, url: String)?
    /// The page the list was saved with hasn't come up yet.
    private var opensKept = false
    /// The page's place in Chromium's own list, as of its last address.
    private var place = HistoryPlace()

    /// The page's players that make sound (PageSound).
    private var sound = PageSound()
    private var listensAgain: DispatchWorkItem?
    /// The elements asked in the last round that haven't answered yet.
    private var unanswered: Set<Int> = []
    private var listsSoon = false

    override func takeSpare(withURL url: String, history: [String: Any]?) {
        super.takeSpare(withURL: url, history: nil)
        keep(history)
    }

    // MARK: Back and forward

    override var canGoBack: Bool { kept.canGoBack(own: super.canGoBack) }
    override var canGoForward: Bool { kept.canGoForward(ownBack: super.canGoBack, ownForward: super.canGoForward) }

    override func goBack() {
        if super.canGoBack, !kept.isMoving { super.goBack() } else { step(.back) }
    }

    override func goForward() {
        if super.canGoForward, !kept.isMoving { super.goForward() } else { step(.forward) }
    }

    override func loadURL(_ url: String) {
        kept.gaveUp()
        super.loadURL(url)
    }

    /// The tab's saved list (PageHistory), for a page made with nothing but its address: the bridge would wait for an engine
    /// that takes one.
    func keep(_ history: [String: Any]?) {
        guard let history, let encoded = history["history"] as? String, let state = Data(base64Encoded: encoded) else { return }
        let list = KeptHistory(state: state, index: history["index"] as? Int ?? 0)
        kept = list ?? KeptHistory()
        opensKept = true
        // Once the tab knows its page.
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.delegate?.browser?(self, didRestoreHistoryEntries: list?.count ?? 0, error: list == nil ? "saved by another engine" : nil)
        }
    }

    /// Duplicate Tab: what is behind and ahead of `source`'s page. Its session storage stays its own.
    func keepHistory(of source: CraBrowser) {
        source.sendDevToolsMethod("Cra.getHistory", params: "{}") { [weak self] reply, _ in self?.keep(Self.object(reply)) }
    }

    private func step(_ direction: BackForwardMenu.Direction) {
        here { [weak self] own, _ in
            guard let self, let own, let page = self.kept.step(direction, with: own) else { return }
            self.go(to: page)
        }
    }

    /// An ordinary load of the page's address, as if typed.
    private func go(to page: KeptHistory.Page) {
        arrival = (navigationStarts + 1, page.url)
        super.loadURL(page.url)
    }

    override func mainFrame(at url: String, index: Int, count: Int, after before: String, newDocument: Bool) {
        let last = place
        place = HistoryPlace(index: index, count: count, before: before)
        guard !newDocument else { return }
        delegate?.browser?(self, didNavigateWithinPageToURL: url, replaced: place.renames(last, at: currentURL))
        // The kept page is another part of the document on screen (#inbox from #inbox/1): Chromium only moves there, and no
        // navigation starts or commits. Still taken for on its way, it left Back dead or a page too far for the rest of the tab.
        guard arrival?.url == url else { return }
        arrival = nil
        DispatchQueue.main.async { [weak self] in self?.settleHistory() }
    }

    override func mainFrameChanged() {
        let arrives = arrival?.start == navigationStarts
        // Before it has started, the page being left only changed its own address.
        if let arrival, navigationStarts >= arrival.start {
            self.arrival = nil
            if !arrives { kept.gaveUp() }   // another address took its place
        }
        // A turn later: Chromium is still telling everyone of the new page, its own DevTools too, which would ask the old one.
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.ask("Media.enable", [:]) { _ in }
            if arrives { self.settleHistory() }
            guard self.opensKept else { return }
            self.opensKept = false
            if self.currentURL == self.kept.shown?.url { self.scrollBack() }
        }
    }

    override func mainFrameStayed(_ url: String) {
        guard let arrival, navigationStarts >= arrival.start || url == arrival.url else { return }
        self.arrival = nil
        kept.gaveUp()
    }

    /// The page asked for is on screen: Chromium's list shrinks to it, and what was there is kept here.
    private func settleHistory() {
        ask("Page.resetNavigationHistory", [:]) { [weak self] reply in
            // Asked for yet another page meanwhile, that one settles the list.
            guard let self, self.arrival == nil else { return }
            guard reply != nil else { return self.kept.gaveUp() }
            guard self.kept.arrived() else { return }
            self.historyWasCut()
            self.place = HistoryPlace(index: 0, count: 1)
            self.scrollBack()
        }
    }

    private func scrollBack() {
        guard let down = kept.shown?.scrolled, down > 0 else { return }
        evaluate(inIsolatedWorld: PageScript.world, params: Self.json(["expression": KeptHistory.scrollScript(to: down)])) { _, _ in }
    }

    /// Chromium's own list, as it is now.
    private func ownHistory(_ done: @escaping (KeptHistory.Own?, String?) -> Void) {
        super.sendDevToolsMethod("Page.getNavigationHistory", params: "{}") { reply, error in done(reply.flatMap { KeptHistory.Own(reply: $0) }, error) }
    }

    /// The same with how far down the page on screen is scrolled, which only the page knows: one that hangs doesn't hold up a
    /// tab's close or Cra's quit. The list comes last, so it is the one `kept` stands beside.
    private func here(_ done: @escaping (KeptHistory.Own?, String?) -> Void) {
        var answered = false
        func answer(_ down: Double?) {
            guard !answered else { return }
            answered = true
            ownHistory { own, error in
                guard var own else { return done(nil, error) }
                own.entries[own.current].page.scrolled = down
                done(own, nil)
            }
        }
        ask("Page.getLayoutMetrics", [:]) { answer(($0?["cssLayoutViewport"] as? [String: Any])?["pageY"] as? Double) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { answer(nil) }
    }

    // MARK: Files the site held back

    private var heldBack = HeldBackFiles()
    private var loadsAgain: DispatchWorkItem?
    @MainActor private static var loadedAgain = HeldBackFiles.Budget()

    override func siteHeldBackFile(_ url: String, posted: Bool) {
        heldBack.heldBack(page: navigationStarts, now: Date())
        if !posted { MainActor.assumeIsolated { bringTheRest() } }
    }

    override func sitePassedCheck() {
        heldBack.passedCheck(page: navigationStarts, now: Date())
        MainActor.assumeIsolated { bringTheRest() }
    }

    /// The page once more, when that brings what is missing (HeldBackFiles).
    @MainActor private func bringTheRest() {
        loadsAgain?.cancel()
        loadsAgain = nil
        guard !isClosed else { return }
        switch heldBack.step(page: navigationStarts, isLoading: isLoading, now: Date()) {
        case .nothing: break
        case .wait(let seconds):
            let work = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.bringTheRest() } }
            loadsAgain = work
            DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
        case .load:
            let page = navigationStarts, missing = heldBack.count, site = URL(string: currentURL)?.host ?? ""
            heldBack = HeldBackFiles()
            guard !isAudible, !isCapturingMedia else { return }
            // Someone is at it already: what they typed isn't thrown away, bare as the page is.
            ask("Runtime.evaluate", ["expression": "navigator.userActivation.hasBeenActive", "returnByValue": true]) { [weak self] reply in
                let used = (reply?["result"] as? [String: Any])?["value"] as? Bool ?? true
                MainActor.assumeIsolated {
                    guard let self, !self.isClosed, self.navigationStarts == page else { return }
                    let goes = !used && Self.loadedAgain.take(site, now: Date())
                    CraLog.note("page \(self.isIncognito ? "(incognito)" : site): the site held back \(missing) of its files, "
                                + (goes ? "loads again" : used ? "left as it is: in use" : "left as it is: it goes on refusing"))
                    if goes { self.reload() }
                }
            }
        }
    }

    // MARK: Links

    /// Chrome makes a clicked link's tab itself, and upstream's engine hands it over (popupHostForURL). CEF only says that the
    /// link wants one, as WebKit does, so it goes where a link's from a page on Safari's engine goes, which are the same places:
    /// where Settings ▸ Links puts it, its tab's group, or the Little Window it is in.
    override func linkWantsTab(_ url: String, inBackground background: Bool) -> Bool {
        MainActor.assumeIsolated { opensLinkTab(url, inBackground: background) }
    }

    @MainActor private func opensLinkTab(_ url: String, inBackground background: Bool) -> Bool {
        guard let delegate, let pages = delegate as? WebKitPageDelegate else { return false }
        // Chromium 150 asks for a tab for a ⌥⌘-click too, and any Chromium for a ⌥⇧⌘-click: the click's own keys say what it is.
        let click = PageLastClick.last(in: pageInputView)
        if delegate.browser?(self, opensLittleWindowForURL: url, clickModifiers: click.modifiers, clickAge: click.age) == true { return true }
        if LinkSplitClick.opensSplit(clickOf: url, clickModifiers: click.modifiers, clickAge: click.age),
           delegate.responds(to: #selector(CraBrowserDelegate.browser(_:requestsSplitPaneWithURL:))) {
            PageLastClick.taken()
            // Once Chromium's call has returned: the pane makes a page of its own.
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.delegate?.browser?(self, requestsSplitPaneWithURL: url)
            }
            return true
        }
        pages.webKitPage(self, opensLinkTabWithURL: url, inBackground: background)
        return true
    }

    // MARK: Sound

    override func mediaEvent(_ method: String, params: String) {
        switch sound.event(method, params: params) {
        case .ask(let element): listen(to: element)
        case .list: listPlayers()
        case nil: break
        }
    }

    /// Once for all the players a page makes in a moment.
    private func listPlayers() {
        guard !listsSoon else { return }
        listsSoon = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            guard let self else { return }
            self.listsSoon = false
            self.ask("Media.disable", [:]) { _ in }
            self.ask("Media.enable", [:]) { _ in }
        }
    }

    private func listen(to element: Int) {
        call(PageSound.question, on: element) { [weak self] answer in
            guard let self else { return }
            self.unanswered.remove(element)
            self.heard(element, (answer as? Int).flatMap { PageSound.Answer(rawValue: $0) })
        }
    }

    private func heard(_ element: Int, _ answer: PageSound.Answer?) {
        let before = sound
        sound.answered(element, answer)
        if sound.isPlaying != before.isPlaying || sound.isOnlyDing != before.isOnlyDing { reportSound(sound.isPlaying, ding: sound.isOnlyDing) }
        if !sound.watched.isEmpty, listensAgain == nil { listenLater() }
    }

    private func listenLater() {
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            for element in self.sound.watched {
                if self.unanswered.insert(element).inserted {
                    self.listen(to: element)
                } else {
                    // Its page hangs, or its process ended.
                    self.unanswered.remove(element)
                    self.heard(element, nil)
                }
            }
            self.listensAgain = nil
            if !self.sound.watched.isEmpty { self.listenLater() }
        }
        listensAgain = work
        DispatchQueue.main.asyncAfter(deadline: .now() + PageSound.interval, execute: work)
    }

    /// Calls `function` on each element, players outside the document too. `done` gets how many did it.
    private func act(_ function: String, on elements: [Int], done: @escaping (Int) -> Void) {
        guard !elements.isEmpty else { return done(0) }
        var left = elements.count, did = 0
        for element in elements {
            call(function, on: element) { answer in
                left -= 1
                if answer != nil { did += 1 }
                if left == 0 { done(did) }
            }
        }
    }

    /// `function`'s answer for an element as Chromium names it (DOM.BackendNodeId); nil when it is gone.
    private func call(_ function: String, on element: Int, done: @escaping (Any?) -> Void) {
        ask("DOM.resolveNode", ["backendNodeId": element]) { [weak self] reply in
            guard let self, let object = (reply?["object"] as? [String: Any])?["objectId"] as? String else { return done(nil) }
            self.call(function, onObject: object, done: done)
        }
    }

    private func call(_ function: String, onObject object: String, done: @escaping (Any?) -> Void) {
        let params: [String: Any] = ["objectId": object, "functionDeclaration": function, "returnByValue": true, "silent": true]
        ask("Runtime.callFunctionOn", params) { [weak self] reply in
            self?.ask("Runtime.releaseObject", ["objectId": object]) { _ in }
            done((reply?["result"] as? [String: Any])?["value"])
        }
    }

    // MARK: Pictures

    /// A screenshot of a page that Chromium leaves clear where the page paints no background, over the colour that shows through
    /// on screen (ClearPicture). Every reader gets it so: the toolbar's colour, ⌃Tab's cards, a Peek's picture, captures, agents.
    private func filledPicture(_ method: String, _ params: String, _ done: @escaping (String?, String?) -> Void) {
        let asked = Self.object(params), under = fillColor
        let format = asked["format"] as? String ?? "png", quality = asked["quality"] as? Int ?? 80
        super.sendDevToolsMethod(method, params: Self.json(asked.merging(["format": "png"]) { $1 })) { reply, error in
            DispatchQueue.global(qos: .userInitiated).async {
                let picture = (Self.object(reply)["data"] as? String).flatMap { Data(base64Encoded: $0) }
                    .flatMap { Self.filled($0, with: under, jpegQuality: format == "jpeg" ? quality : nil) }
                let answer = picture.map { Self.json(["data": $0.base64EncodedString()]) } ?? reply
                DispatchQueue.main.async { done(answer, error) }
            }
        }
    }

    /// `png` over `colour`, as a JPEG or a PNG. Unfiltered, a page's PNG takes a third of the time.
    private static func filled(_ png: Data, with colour: String, jpegQuality: Int?) -> Data? {
        guard let source = CGImageSourceCreateWithData(png as CFData, nil), let clear = CGImageSourceCreateImageAtIndex(source, 0, nil),
              let picture = ClearPicture.filled(clear, with: colour) else { return nil }
        var type = UTType.png, options: [CFString: Any] = [kCGImagePropertyPNGDictionary: [kCGImagePropertyPNGCompressionFilter: IMAGEIO_PNG_FILTER_NONE]]
        if let quality = jpegQuality { (type, options) = (.jpeg, [kCGImageDestinationLossyCompressionQuality: Double(quality) / 100]) }
        let data = NSMutableData()
        guard let file = CGImageDestinationCreateWithData(data, type.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(file, picture, options as CFDictionary)
        return CGImageDestinationFinalize(file) ? data as Data : nil
    }

    // MARK: Cra's own methods

    override func sendDevToolsMethod(_ method: String, params: String, completion: @escaping (String?, String?) -> Void) {
        switch method {
        case "Page.getNavigationHistory" where !kept.isEmpty:
            ownHistory { [weak self] own, error in
                let reply = own.flatMap { own in self?.kept.reply(with: own) }
                completion(reply, reply == nil ? error ?? "no history" : nil)
            }
        case "Page.navigateToHistoryEntry" where KeptHistory.isKept(Self.object(params)["entryId"] as? Int ?? 0):
            let id = Self.object(params)["entryId"] as? Int ?? 0
            here { [weak self] own, error in
                guard let self, let own, let page = self.kept.pick(id, with: own) else { return completion(nil, error ?? "no history entry \(id)") }
                self.go(to: page)
                completion("{}", nil)
            }
        case "Page.captureScreenshot" where hasClearBackground:
            filledPicture(method, params, completion)
        case "Cra.getHistory":
            here { [weak self] own, error in
                guard let self, let own, let saved = self.kept.saved(with: own) else { return completion(nil, error ?? "nothing to save") }
                completion(Self.json(["history": saved.state.base64EncodedString(), "index": saved.index, "url": self.currentURL]), nil)
            }
        case "Cra.mediaSession":
            // Play and pause go to the players themselves. The page's own handlers (next, previous) are out of reach.
            let play = "function () { this.play().catch(() => {}); return 1 }", pause = "function () { this.pause(); return 1 }"
            let action = Self.object(params)["action"] as? String
            guard action == "play" || action == "pause" else { return completion(nil, "no media session") }
            act(action == "play" ? play : pause, on: action == "play" ? sound.latest : sound.elements) { count in
                completion(Self.json(["handled": count > 0]), nil)
            }
        case "Cra.pauseMedia":
            act("function () { this.pause(); return 1 }", on: sound.elements) { count in
                completion(Self.json(["playing": count > 0, "session": false, "paused": count, "resisted": 0]), nil)
            }
        case "Cra.getFreezingState":
            freezingReasons { completion(Self.json(["reasons": $0]), nil) }
        case "Cra.reclaimMemory":
            completion("{}", nil)   // left to Chromium
        case _ where method.hasPrefix("Cra."):
            // Chromium hands a method it doesn't know to the page's renderer, which a page still being made doesn't have: no answer.
            completion(nil, "\(method) needs Cra's own engine")
        default:
            super.sendDevToolsMethod(method, params: params, completion: completion)
        }
    }

    /// Why tab sleeping must leave the page alone, in the words of Chromium's freezing policy (TabSleepPolicy.refusal), as far
    /// as the page itself can be asked: its site may show notifications (GitHub #1310), or it is in a call.
    private func freezingReasons(_ done: @escaping ([String]) -> Void) {
        ask("Runtime.evaluate", ["expression": "globalThis.Notification?.permission === 'granted'", "returnByValue": true]) { [weak self] reply in
            guard let self else { return done([]) }
            let allowed = (reply?["result"] as? [String: Any])?["value"] as? Bool == true
            self.anyObject("RTCPeerConnection", "c => c.connectionState === 'connected'") { call in
                done((allowed ? ["has notification permission"] : []) + (call ? ["has an active WebRTC connection"] : []))
            }
        }
    }

    /// Whether the page has an object of `type` for which `condition` holds. Chromium collects the page's garbage for this.
    private func anyObject(_ type: String, _ condition: String, done: @escaping (Bool) -> Void) {
        ask("Runtime.evaluate", ["expression": "globalThis.\(type)?.prototype"]) { [weak self] reply in
            guard let self, let prototype = (reply?["result"] as? [String: Any])?["objectId"] as? String else { return done(false) }
            self.ask("Runtime.queryObjects", ["prototypeObjectId": prototype]) { [weak self] reply in
                guard let self, let list = (reply?["objects"] as? [String: Any])?["objectId"] as? String else { return done(false) }
                self.call("function () { return this.some(\(condition)) }", onObject: list) { done($0 as? Bool == true) }
            }
        }
    }

    /// Chromium's answer to `method`; nil for an error.
    private func ask(_ method: String, _ params: [String: Any], _ done: @escaping ([String: Any]?) -> Void) {
        super.sendDevToolsMethod(method, params: Self.json(params)) { reply, _ in done(reply.map { Self.object($0) }) }
    }

    private static func object(_ json: String?) -> [String: Any] {
        json.flatMap { try? JSONSerialization.jsonObject(with: Data($0.utf8)) as? [String: Any] } ?? [:]
    }

    private static func json(_ object: [String: Any]) -> String {
        (try? JSONSerialization.data(withJSONObject: object)).map { String(decoding: $0, as: UTF8.self) } ?? "{}"
    }
}

extension CraBrowser {
    /// Drawn by Chromium, on either engine: not Safari's engine, not an easel.
    var isChromiumPage: Bool { isMember(of: CraBrowser.self) || self is StockPage }
}
