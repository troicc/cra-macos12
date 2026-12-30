import AppKit
import CraEngine
import SwiftUI

/// Peek: the window over its parent, and swiping it away (#944).
/// Split from LittleWindowController.swift so that an edit compiles this part, not all of it (docs/development.md).
extension LittleWindowController {
    // MARK: Peek

    /// The click catcher, the Peek and its buttons, in their order above the parent's other children.
    /// None with the Peek in the browser window: they are never ordered in (PeekInWindow.swift).
    var peekWindows: [NSWindow] { isParked || drawnInWindow ? [] : [dim, window, controls].compactMap { $0 } }

    /// Arc's Peek: the card grows out of the link clicked in `tabID`'s page (without one, from the
    /// whole area right of the sidebar) to its own frame, its buttons riding its corner, while the
    /// page behind fades to 28 % (GitHub #204). The card itself moves, its page drawing in it
    /// (PeekCardMotion). One that can't (cardMotion) waits at its place with its buttons, invisible,
    /// and takes over from PeekTransition's pictures when they land.
    /// `reopenedAt`: ⇧⌘T brought it back with the pointer there (screen coordinates): it grows from the pointer and
    /// closes back into it, not from a link (#944).
    func showAsPeek(fromTab tabID: UUID?, reopenedAt pointer: NSPoint? = nil) {
        guard !isParked, !closingPeek, let window, let parent = peekParent, let pw = parent.window else { return }
        drawnInWindow = PeekInWindowHost.isOn && !parent.pageLiesOverWindow
        // Known at once (the pointer, or a link asked for as the button went down), the card moves off with this turn, once
        // the panels are ready.
        var known: PeekSource??, ready = false
        parent.peekSource(fromTab: tabID, reopenedAt: pointer) { [weak self] source in
            if ready { DispatchQueue.main.async { self?.startPeek(from: source) } } else { known = .some(source) }
        }
        // The backdrop can start while Chromium finds the link and prepares its first frame.
        parent.showPeekVeil(for: peekID)
        let dim = PeekDimPanel(covering: parent.peekDismissArea(), of: pw,
                               onClick: { [weak self] in self?.attemptPeekClose(.background) },
                               onScroll: { [weak self] in self?.peekScrolled($0) })
        self.dim = dim
        (window as? LittleWindow)?.onCardChange = { [weak self] in self?.syncPeekShadow(); self?.syncPermissionCard() }
        hostPeekPanel(dim, in: pw)
        hostPeekPanel(window, in: pw)
        syncBarFocusWatch()
        attachPeekPanel(dim, to: pw)
        if !drawnInWindow { dim.orderFront(nil) }
        // Arc's Peek of an easel (Library ▸ Easels, 8 Nov 2026): no toolbar, the canvas on #0B0B0B,
        // and only ✕ and ⤢ beside it.
        let easel = browser as? EaselBrowser
        easel?.usePeekLook()
        // The card's page under its own bar, or under one that floats (#493), or under none with the
        // address in the sidebar (#648).
        syncPeekBar()
        syncFloatingBar()
        var buttons: [PeekControlsPanel.Button] = [
            .init(control: .close, symbol: "xmark", help: L10n.tr("Close (⌘W)")) { [weak self] in self?.attemptPeekClose(.closeButton) },
            .init(control: .expand, symbol: "arrow.up.left.and.arrow.down.right", help: L10n.tr("Expand (⌘O)")) { [weak self] in
                self?.expandPeek(commandClick: NSApp.currentEvent?.modifierFlags.contains(.command) == true)
            },
        ]
        if easel == nil, !fromLibrary {
            buttons.append(.init(control: .addToSplit, symbol: "square.split.2x1", help: L10n.tr("Add To Split")) { [weak self] in self?.promoteToSplit() })
        }
        let controls = PeekControlsPanel(buttons: buttons)
        self.controls = controls
        hostPeekPanel(controls, in: pw)
        controls.place(parent.peekButtonFrames(), theme: parent.focusedSpace.theme)
        controls.alphaValue = 0
        window.alphaValue = 0
        window.setFrame(parent.peekFrame(), display: false)
        shell.layoutSubtreeIfNeeded()
        attachPeekPanel(window, to: pw)
        attachPeekPanel(controls, to: pw)
        parent.peekWindowsAttached()
        pw.makeMain()
        if !drawnInWindow { controls.orderFront(nil) }
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        openingPeek = true
        // The sidebar's address field takes the Peek's page (#648).
        parent.syncPeekAddress()
        // Hidden, not transparent: Chromium sets its page window's alpha back to 1 as it shows it.
        for w in pageWindows { w.contentView?.isHidden = true }
        if hasPage || isPopupHost { focusPage() } else { openCommandBar() }
        ready = true
        if let known { startPeek(from: known) }
    }

    /// The card's own motion out of `source`, in the browser window's coordinates (everything, for one that doesn't open). None
    /// where the card can't move itself, as with DevTools docked in it on stock CEF: the page is in a window of its own then.
    func cardMotion(from source: NSRect = .zero) -> PeekCardMotion? {
        guard let card = (window as? LittleWindow)?.host,
              PeekCardPose.movesCard(drawnInWindow: card.superview != nil, pageInCard: pageWindows.isEmpty) else { return nil }
        return PeekCardMotion(card: card, buttons: controls?.inWindowHost, shadow: dim?.cardShadow, source: source)
    }

    private func startPeek(from source: PeekSource?) {
        guard let parent = peekParent, let pw = parent.window, let window, let controls, openingPeek, !isParked, !closingPeek else { return }
        peekSource = source
        // A page Chromium made itself (target=_blank, window.open) has its view a moment after its window, and it came into the
        // card only once the page committed, later than this: the card had nothing to move with, and pictures of it moved instead.
        if let host = browser?.hostWindow, !EmbeddedPages.isHost(host) { layoutPageWindows() }
        if let card = cardMotion(from: source?.rect ?? pw.convertFromScreen(parent.peekArea())) {
            transition = card
            landPeek(card)
            if let browser, browser.hasCommittedDocument, !browser.showsPageLoading { card.pageShows() }
            return
        }
        let t = PeekTransition(over: pw, inWindow: drawnInWindow, card: pw.convertFromScreen(window.frame), cardImage: PeekTransition.picture(of: shell),
                               column: pw.convertFromScreen(controls.frame), columnImage: controls.content.flatMap { PeekTransition.picture(of: $0) },
                               source: source?.rect ?? pw.convertFromScreen(parent.peekArea()))
        transition = t
        if let browser, browser.hasCommittedDocument, !browser.showsPageLoading { refreshOpeningPeek() }
        landPeek(t)
    }

    /// Where the page's picture goes in the card's: over the page area, or the room docked DevTools leave the page's own window.
    var pagePictureRect: NSRect {
        guard let window, let w = browser?.hostWindow, pageWindows.contains(w) else { return shell.page.frame }
        return shell.convert(window.convertFromScreen(w.frame), from: nil)
    }

    /// The card's shadow where the card is while it shows, none while it doesn't (#2005): PeekCardMotion takes it along, and
    /// pictures of the card carry their own, while the card itself waits unseen.
    func syncPeekShadow() {
        guard let window, let dim else { return }
        dim.castShadow(of: window.alphaValue > 0 ? window.frame : nil)
    }

    /// For cra://debug?peekShadow: the shadow and the card as they are drawn now, on its way too.
    var shadowReadout: String {
        let moving = (transition as? PeekCardMotion)?.drawnFrame
        return dim?.shadowReadout(of: moving.flatMap { peekParent?.window?.convertToScreen($0) }) ?? "none"
    }

    /// The page has loaded while the Peek opens: it is in the moving card already, or its picture goes into the card's.
    func refreshOpeningPeek() {
        guard let browser, let transition, !closingPeek else { return }
        if let card = transition as? PeekCardMotion { card.pageShows(); return }
        guard let pictures = transition as? PeekTransition else { return }
        browser.captureScreenshot(params: PeekLayout.screenshotParams) { [weak self, weak pictures] result, _ in
            guard let page = PeekSource.image(fromScreenshot: result) else { return }
            DispatchQueue.main.async {
                guard let self, let pictures, self.transition === pictures, self.openingPeek, !self.isParked, !self.closingPeek,
                      let image = PeekTransition.picture(of: self.shell, page: page, pageRect: self.pagePictureRect) else { return }
                pictures.updateOpeningCard(image)
            }
        }
    }

    func landPeek(_ t: any PeekMotion) {
        // Shown from the first frame on, which the motion has out of sight in the link.
        if t is PeekCardMotion { showRealCard(true) }
        t.open { [weak self, weak t] in
            guard let self, let t, self.transition === t, !self.isParked, !self.closingPeek else { return }
            CraLog.note("peek lands")
            self.openingPeek = false
            for w in self.pageWindows { w.contentView?.isHidden = false }
            self.showRealCard(true)
            self.motionEnds(t)
        }
    }

    /// The real card is in its place. A picture goes a moment after, once the card is on screen; a card that moved itself has
    /// nothing in front of it.
    private func motionEnds(_ t: any PeekMotion) {
        guard t is PeekTransition else {
            t.remove()
            transition = nil
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            t.remove()
            if self.transition === t { self.transition = nil }
        }
    }

    /// Another tab came on screen in the window (#242): Arc keeps a Peek per tab
    /// (`modalByWindowContent`), so it waits out of sight, its page as it was, until its tab is
    /// back (PeekPresence). The page behind comes back at once, as the tab switch is.
    func parkPeek() {
        guard isPeek, !isParked, !closingPeek, let window, let parent = peekParent else { return }
        isParked = true
        browser?.endCaptureFreeze()
        closeCapture()
        openingPeek = false
        transition?.remove()
        transition = nil
        endSwipe()
        tooltipTimer?.invalidate(); hideTooltip()
        closePopup()
        closeExtensions()
        commandBar.close()
        finder.close()
        // The card goes see-through, and the preview's panel with it would not.
        madeLinkPreview?.show("")
        for w in [dim, controls].compactMap({ $0 }) {
            detachPeekPanel(w)
            if !drawnInWindow { w.orderOut(nil) }
        }
        parent.takeKeysBack(from: (window as? LittleWindow)?.host)
        // The card and its page window stay ordered in, invisible and letting clicks through to the
        // tab under them: ordered out and back, Chromium scrolled the page to the top, and the
        // reporter comes back for the next link where they left it. The page hidden, not
        // transparent: Chromium sets its window's alpha back.
        window.alphaValue = 0
        window.ignoresMouseEvents = true
        (window as? LittleWindow)?.isParked = true
        for w in pageWindows {
            w.contentView?.isHidden = true
            w.ignoresMouseEvents = true
        }
        // In the card it would go on drawing, and playing, in the see-through card. Arc's waiting page is hidden too (#242).
        parkedPage = pageWindows.isEmpty ? browser?.pageInputView : nil
        parkedPage?.isHidden = true
        parent.parkPeekVeil(for: peekID)
        // The keyboard goes back to the window (also in the background, where actions follow the key window).
        if let pw = parent.window { if NSApp.isActive { pw.makeKeyAndOrderFront(nil) } else { pw.makeKey() } }
        parent.currentBrowser?.setFocused(true)
    }

    /// Its tab is on screen again: the Peek is back where it was, over the page faded behind it.
    func unparkPeek() {
        guard isParked, let window, let parent = peekParent, let pw = parent.window else { return }
        isParked = false
        parkedPage?.isHidden = false
        parkedPage = nil
        // Parked while it was still opening: it lands now, without the motion.
        window.alphaValue = 1
        window.ignoresMouseEvents = false
        (window as? LittleWindow)?.isParked = false
        for w in pageWindows {
            w.contentView?.isHidden = false
            w.alphaValue = 1
            w.ignoresMouseEvents = false
        }
        controls?.alphaValue = 1
        // The click catcher under the card, the buttons over it, all above the window's other children.
        if !drawnInWindow { window.parent?.removeChildWindow(window) }
        for w in [dim, window, controls].compactMap({ $0 }) {
            attachPeekPanel(w, to: pw)
            if !drawnInWindow { w.orderFront(nil) }
        }
        parent.peekWindowsAttached()
        repositionPeek()
        rejoinPage()
        if NSApp.isActive { window.makeKeyAndOrderFront(nil) }
        if hasPage || isPopupHost { focusPage() }
        parent.showPeekVeil(for: peekID, animated: false)
        parent.syncPeekAddress()
    }

    /// The tab the Peek waits on is gone (#242): the Peek goes with it, unseen and not offered
    /// back by ⇧⌘T, which reopens the tab.
    func dropPeek() {
        guard isPeek, let window, !closingPeek else { return }
        closingPeek = true
        closeCapture()
        transition?.remove()
        transition = nil
        guard windowShouldClose(window) else { return }
        window.close()
    }

    func repositionPeek() {
        guard let window, let parent = peekParent, let pw = parent.window, !closingPeek else { return }
        dim?.reposition(covering: parent.peekDismissArea(), of: pw)
        window.setFrame(parent.peekFrame(), display: true)
        controls?.place(parent.peekButtonFrames(), theme: parent.focusedSpace.theme)
        (transition as? PeekCardMotion)?.placeMoved()
    }

    /// Arc closes a Peek the way it opened, backwards: into the link it came from, where the page
    /// has it now (out to the whole area, fading, without one), as the page behind comes back. The
    /// card itself goes, at once (closeCard), or a picture of it with its page (Chromium's own
    /// screenshot, waited for at most 80 ms) takes over from the real one. Expand and Add To Split
    /// don't animate.
    func closePeekAnimated(then finish: @escaping () -> Void) {
        guard let window, let parent = peekParent, let pw = parent.window else { finish(); return }
        let neverShown = openingPeek && transition == nil
        closingPeek = true
        // The card's picture takes over and fades, and the preview's panel above it would stay, as would the address bar.
        madeLinkPreview?.show("")
        commandBarGoesWithWindow()
        closeCapture()
        let swipeAnswer = swipeCloseAnswer
        // The card goes from where it is, also halfway open or under two fingers.
        if !neverShown, let card = transition as? PeekCardMotion ?? cardMotion(), pageWindows.isEmpty {
            // Opening with pictures, its page in the card since: they go, or they would lie over the tab's page for good.
            if let opening = transition, opening !== card {
                opening.remove()
                showRealCard(true)
            }
            transition = card
            endSwipe()
            parent.hidePeekVeil(for: peekID)
            closeCard(card, swipeAnswer: swipeAnswer, then: finish)
            return
        }
        let swiped: PeekTransition?
        if case .following(let t) = swipeLook, let picture = t as? PeekTransition {
            swiped = picture
        } else {
            swiped = nil
            transition?.remove()
        }
        endSwipe()
        transition = swiped
        // Closed while it was still finding its link: it goes without having been seen.
        parent.hidePeekVeil(for: peekID)
        if neverShown { finish(); return }
        var started = false
        var shot: CGImage??
        // A tracked swipe has already started looking up its link. The stored position is the
        // fallback if that lookup is still pending when the fingers lift.
        var linkNow: PeekLayout.SourceAnswer? = peekSource.map { $0.fromLink ? swipeAnswer : .found($0.rect) } ?? .gone
        let start: (CGImage?) -> Void = { [weak self] page in
            guard let self, !started else { return }
            started = true
            self.closingPicture = swiped?.pagePicture ?? page
            let card = pw.convertFromScreen(window.frame)
            let pageRect = self.pagePictureRect
            // Into the link where the page has it now; where it was when Chromium is late or its
            // script fails; out to the whole area, fading, only when it's gone (#682).
            let area = pw.convertFromScreen(parent.peekArea())
            let back = PeekLayout.closeTarget(linkNow ?? .noAnswer, stored: self.peekSource?.rect ?? area, area: area)
            let t = swiped ?? PeekTransition(over: pw, inWindow: self.drawnInWindow, card: card,
                                            cardImage: PeekTransition.picture(of: self.shell, page: page, pageRect: pageRect),
                                            column: self.controls.map { pw.convertFromScreen($0.frame) } ?? .zero,
                                            columnImage: self.controls?.content.flatMap { PeekTransition.picture(of: $0) },
                                            source: card)
            self.transition = t
            let runs = t.close(to: back) {
                finish()
                t.remove()
            }
            self.noteClose(linkNow ?? .noAnswer, swiped: swiped != nil, runs: runs)
            if swiped == nil {
                DispatchQueue.main.async { self.showRealCard(false) }
            }
        }
        let ready: (Bool) -> Void = { timedOut in
            guard !started, timedOut || (shot != nil && linkNow != nil) else { return }
            start(shot ?? nil)
        }
        if swiped != nil { start(nil); return }
        if let source = peekSource, source.fromLink {
            parent.peekSourceAgain(source) { answer in
                if linkNow == nil { linkNow = answer }
                ready(false)
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { ready(true) }
        guard let b = browser, hasPage,
              PageCaptureReadiness.explicitProblem(isCreated: b.isCreated, isClosed: b.isClosed,
                                                   hasCommittedLoad: b.hasCommittedLoad,
                                                   hasCommittedDocument: b.hasCommittedDocument) == nil else {
            shot = .some(nil); ready(false); return
        }
        b.captureScreenshot(params: PeekLayout.screenshotParams) { result, _ in
            let image = PeekSource.image(fromScreenshot: result)
            DispatchQueue.main.async {
                if shot == nil { shot = .some(image) }
                ready(false)
            }
        }
    }

    /// The card itself back into its link, off at once to where the link was. The page behind says within a few ms where it is now;
    /// a card that has to go elsewhere turns there from where it is.
    private func closeCard(_ card: PeekCardMotion, swipeAnswer: PeekLayout.SourceAnswer?, then finish: @escaping () -> Void) {
        guard let parent = peekParent, let pw = parent.window else { finish(); return }
        let area = pw.convertFromScreen(parent.peekArea()), swiped = card.swipeMoment != nil
        var target: PeekLayout.CloseTarget?, runs = 0.0
        let go: (PeekLayout.SourceAnswer) -> Void = { [weak self] answer in
            // Not once the Peek has gone some other way.
            guard let self, self.transition === card else { return }
            let to = PeekLayout.closeTarget(answer, stored: self.peekSource?.rect ?? area, area: area)
            guard to != target else { return }
            target = to
            runs = card.close(to: to) { [weak self] in
                // Out of sight for good before the layers are let go: "Leave site?" may keep the Peek (#944).
                self?.showRealCard(false)
                card.remove()
                finish()
            }
        }
        let known: PeekLayout.SourceAnswer? = peekSource.map { $0.fromLink ? swipeAnswer : .found($0.rect) } ?? .gone
        go(known ?? .noAnswer)
        if let known { noteClose(known, swiped: swiped, runs: runs); return }
        guard let source = peekSource else { return }
        var answered = false
        let take: (PeekLayout.SourceAnswer) -> Void = { [weak self] answer in
            guard !answered else { return }
            answered = true
            go(answer)
            self?.noteClose(answer, swiped: swiped, runs: runs)
        }
        parent.peekSourceAgain(source, completion: take)
        // Past this it is halfway home.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { take(.noAnswer) }
    }

    /// How a close went, and how long its motion runs: Arc's 0.16 s, or eased on from where a swipe left the card (#1757).
    private func noteClose(_ link: PeekLayout.SourceAnswer, swiped: Bool, runs: Double) {
        let how: String = switch link {
        case _ where peekSource == nil: "out to the area (it opened from there)"
        case _ where peekSource?.fromLink == false: "back into the place it grew from"
        case .found: "into the link where it is now"
        case .noAnswer: "into the link where it was (no answer)"
        case .gone: "out to the area (the link is gone)"
        }
        CraLog.note("peek closes \(how)\(swiped ? " from the swipe" : "") in \(String(format: "%.2f", runs)) s")
    }

    // MARK: Swipe to dismiss (#944)

    /// Two fingers on the page around the card (PeekDimPanel). Arc tracks the swipe as AppKit's swipe tracking
    /// does, so only with System Settings' "Swipe between pages" on two fingers, as Chromium's history swipe.
    private func peekScrolled(_ event: NSEvent) {
        guard event.hasPreciseScrollingDeltas, NSEvent.isSwipeTrackingFromScrollEventsEnabled else { return }
        peekSwipe(event.phase, dx: event.scrollingDeltaX, dy: event.scrollingDeltaY, inverted: event.isDirectionInvertedFromDevice,
                  at: debugSwipeClock ?? event.timestamp)
    }

    private func peekSwipe(_ phase: NSEvent.Phase, dx: CGFloat, dy: CGFloat, inverted: Bool, at time: TimeInterval) {
        guard isPeek, !closingPeek, !openingPeek, !isParked else { return }
        if case .settling = swipeLook { return }
        switch phase {
        case .mayBegin:
            swipe.begin()
        case .began:
            swipe.begin()
            if swipe.move(dx: dx, dy: dy, inverted: inverted, at: time) { followSwipe() }
        case .changed:
            if swipe.move(dx: dx, dy: dy, inverted: inverted, at: time) { followSwipe() }
            // Arc taps the trackpad as a swipe moving right crosses the line past which letting go closes it (#1826).
            if swipe.crossedClose {
                NSHapticFeedbackManager.defaultPerformer.perform(.generic, performanceTime: .now)
                CraLog.note("peek swipe haptic at \(String(format: "%.0f", swipe.travelX)) pt")
            }
        case .ended, .cancelled:
            let speed = swipe.speed(at: time), travel = swipe.travelX
            guard let outcome = swipe.end(at: time, cancelled: phase == .cancelled) else { return }
            CraLog.note("peek swipe let go at \(String(format: "%.0f", travel)) pt \(String(format: "%+.0f", speed)) pt/s tug=\(String(format: "%.1f", swipe.tug)): \(outcome == .close ? "closes" : "settles back")")
            switch outcome {
            case .close:
                attemptPeekClose(.swipe)
                // A Peek on a call asks first (#425): the card goes back meanwhile.
                if !closingPeek { settleSwipe(from: swipe.tug) }
            case .settle:
                settleSwipe(from: swipe.tug)
            }
        default:
            break
        }
    }

    /// The card where the fingers have it, from the first move on. A card that can't move itself (cardMotion) needs its
    /// picture first (the page's own screenshot, as a close does, at most 80 ms), which takes over from it.
    private func followSwipe() {
        switch swipeLook {
        case .following(let t):
            t.follow(swipeMoment(swipe.tug))
        case .picturing, .settling:
            break
        case .none:
            guard let card = cardMotion() else { makeSwipePicture(); return }
            // The preview's panel would stay where the card was.
            madeLinkPreview?.show("")
            swipeCloseAnswer = nil
            transition = card
            swipeLook = .following(card)
            card.follow(swipeMoment(swipe.tug))
            syncPermissionCard()
            guard let source = peekSource, source.fromLink else { return }
            peekParent?.peekSourceAgain(source) { [weak self, weak card] answer in
                guard let self, let card, case .following(let t) = self.swipeLook, t === card else { return }
                self.swipeCloseAnswer = answer
            }
        }
    }

    /// The card and its buttons at `progress`, in the browser window's coordinates.
    private func swipeMoment(_ tug: CGFloat) -> PeekLayout.Moment {
        guard let window, let pw = peekParent?.window else { return .init(frame: .zero, sourceOpacity: 0, buttonsOpacity: 1) }
        return PeekSwipe.moment(card: pw.convertFromScreen(window.frame), column: controls.map { pw.convertFromScreen($0.frame) } ?? .zero,
                                tug: tug)
    }

    private func makeSwipePicture() {
        guard let window, let parent = peekParent, let pw = parent.window else { return }
        let request = UUID()
        swipeLook = .picturing(request)
        swipeCloseAnswer = nil
        // The card's picture follows the fingers, and the preview's panel would stay where the card was.
        madeLinkPreview?.show("")
        if let source = peekSource, source.fromLink {
            parent.peekSourceAgain(source) { [weak self] answer in
                guard let self, !self.closingPeek else { return }
                if case .picturing(let pending) = self.swipeLook, pending == request { self.swipeCloseAnswer = answer }
                if case .following(let t) = self.swipeLook, let picture = t as? PeekTransition, picture.swipeRequest == request {
                    self.swipeCloseAnswer = answer
                }
            }
        }
        var made = false
        let make: (CGImage?) -> Void = { [weak self] page in
            guard let self, !made else { return }
            made = true
            guard case .picturing(let pending) = self.swipeLook, pending == request,
                  !self.closingPeek, !self.isParked else { return }
            // Let go before the picture was ready, and not closing: nothing to show.
            guard self.swipe.state == .tracking else { self.swipeLook = .none; return }
            let card = pw.convertFromScreen(window.frame)
            let t = PeekTransition(over: pw, inWindow: self.drawnInWindow, card: card,
                                   cardImage: PeekTransition.picture(of: self.shell, page: page, pageRect: self.pagePictureRect),
                                   column: self.controls.map { pw.convertFromScreen($0.frame) } ?? .zero,
                                   columnImage: self.controls?.content.flatMap { PeekTransition.picture(of: $0) },
                                   source: card)
            t.pagePicture = page
            t.swipeRequest = request
            self.transition = t
            // Put the picture over the real card at the same coordinates before either moves.
            t.follow(self.swipeMoment(0))
            DispatchQueue.main.asyncAfter(deadline: .now() + PeekTransition.lead) { [weak self, weak t] in
                guard let self, let t, self.transition === t,
                      case .picturing(let pending) = self.swipeLook, pending == request else { return }
                self.showRealCard(false)
                self.swipeLook = .following(t)
                t.follow(self.swipeMoment(self.swipe.tug))
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { make(nil) }
        guard let b = browser, hasPage,
              PageCaptureReadiness.explicitProblem(isCreated: b.isCreated, isClosed: b.isClosed,
                                                   hasCommittedLoad: b.hasCommittedLoad,
                                                   hasCommittedDocument: b.hasCommittedDocument) == nil else {
            make(nil); return
        }
        b.captureScreenshot(params: PeekLayout.screenshotParams) { result, _ in
            let image = PeekSource.image(fromScreenshot: result)
            DispatchQueue.main.async { make(image) }
        }
    }

    /// The real card, its page and its buttons, shown or left invisible under a swipe's picture.
    private func showRealCard(_ shown: Bool) {
        let alpha: CGFloat = shown ? 1 : 0
        window?.alphaValue = alpha
        for w in pageWindows { w.alphaValue = alpha }
        controls?.alphaValue = alpha
    }

    /// Back to its place from `tug` (Arc's 0.19 s ease-out), then the real card takes over again.
    private func settleSwipe(from tug: CGFloat) {
        guard case .following(let t) = swipeLook else {
            if case .picturing = swipeLook { transition?.remove(); transition = nil }
            endSwipe()
            return
        }
        swipeLook = .settling
        t.settle(from: tug) { [weak self, weak t] in
            guard let self, let t, case .settling = self.swipeLook else { return }
            self.swipeLook = .none
            self.showRealCard(true)
            self.motionEnds(t)
        }
    }

    /// The swipe is over however it went (the Peek parked or closed under it).
    private func endSwipe() {
        swipe = PeekSwipe()
        swipeLook = .none
        swipeCloseAnswer = nil
    }

    /// `cra://debug?peekSwipe=…`: a two-finger swipe over the page around the card, `points` sideways in 10 pt
    /// steps, made of the scroll events a trackpad sends and handed to the click catcher as the window server
    /// hands them (#944). `begin`: the fingers touch first; `lift`: they let go at the end.
    /// `speed` points a second for the steps, and `rest` seconds still before the fingers lift: the events carry
    /// those times (debugSwipeClock), as a trackpad's would.
    func debugSwipe(_ label: String, fingersRight: Bool, points: CGFloat, begin: Bool, lift: Bool, speed: CGFloat = 600, rest: Double = 0) {
        guard let dim else { CraLog.note("peek swipe \(label): no Peek"); return }
        let at = NSPoint(x: dim.frame.minX + 30, y: dim.frame.midY)
        func event(_ phase: CGScrollPhase, dx: CGFloat) -> NSEvent? {
            guard let cg = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2, wheel1: 0, wheel2: Int32(dx), wheel3: 0) else { return nil }
            cg.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
            cg.setIntegerValueField(.scrollWheelEventScrollPhase, value: Int64(phase.rawValue))
            cg.setDoubleValueField(.scrollWheelEventPointDeltaAxis2, value: Double(dx))
            cg.location = CGPoint(x: at.x, y: (NSScreen.screens.first?.frame.height ?? 0) - at.y)
            return NSEvent(cgEvent: cg)
        }
        // The fingers' direction: the deltas follow the device's scroll direction setting.
        let inverted = event(.began, dx: 0)?.isDirectionInvertedFromDevice ?? true
        let step: CGFloat = 10 * (fingersRight == inverted ? 1 : -1)
        let events = (begin ? [event(.began, dx: 0)] : []) + (0..<Int(points / 10)).map { _ in event(.changed, dx: step) }
            + (lift ? [event(.ended, dx: 0)] : [])
        // Never behind an earlier command's last step; real events go back to their own times after.
        var clock = max(debugSwipeLast, ProcessInfo.processInfo.systemUptime)
        let stepTime = Double(10 / max(speed, 1))
        for e in events.compactMap({ $0 }) {
            if e.phase == .changed { clock += stepTime } else if e.phase == .ended { clock += rest }
            debugSwipeClock = clock
            dim.scroll(e)
        }
        debugSwipeClock = nil
        debugSwipeLast = clock
        CraLog.note("peek swipe \(label): \(swipeReadout()) pages=\(NSEvent.isSwipeTrackingFromScrollEventsEnabled ? 1 : 0)")
    }

    /// The swipe as it is: whether the card follows the fingers, how far, and where they have the card and its buttons (or
    /// the picture of them) against their places (scale, centre and column moves in points, y up).
    func swipeReadout() -> String {
        let look: String
        switch swipeLook {
        case .none: look = "none"
        case .picturing: look = "picturing"
        case .settling: look = "settling"
        case .following(let t):
            if let m = t.swipeMoment, let window, let pw = peekParent?.window {
                let card = pw.convertFromScreen(window.frame)
                let column = controls.map { pw.convertFromScreen($0.frame) } ?? .zero
                look = String(format: "following scale=%.3f dx=%+.1f dy=%+.1f column=%+.1f,%+.1f", m.frame.width / max(card.width, 1),
                              m.frame.midX - card.midX, m.frame.midY - card.midY,
                              (m.column ?? column).minX - column.minX, (m.column ?? column).maxY - column.maxY)
            } else {
                look = "following"
            }
        }
        return "state=\(swipe.state) travel=\(String(format: "%.0f", swipe.travelX)) tug=\(String(format: "%.1f", swipe.tug)) look=\(look) card=\(window.map { $0.alphaValue > 0 ? "shown" : "hidden" } ?? "-") open=\(closingPeek ? 0 : 1)"
    }

    /// `cra://debug?peekScroll=<label>`: two fingers down the card's middle, through the browser window as AppKit hands them on,
    /// how many events the page's view got of them, and what moves. `empty`: with that view hidden, as while Chromium has none.
    func debugScroll(empty: Bool) -> String {
        guard let card = window as? LittleWindow, let host = card.host, let root = host.window else { return "no card" }
        let moves: String = transition == nil ? "nothing" : transition is PeekCardMotion ? "card" : "pictures"
        let middle = host.convert(NSPoint(x: host.bounds.midX, y: host.bounds.midY), to: nil)
        let view = empty ? browser?.pageInputView : nil
        view?.isHidden = true
        defer { view?.isHidden = false }
        let (sent, page) = PageScrollCount.counting { SyntheticScroll.down(at: middle, in: root) }
        return "sent=\(sent) page=\(page) moves=\(moves)"
    }

    /// `cra://debug?peekNow=<label>`: what moves (the card itself, pictures of it, nothing); the card as it is drawn, its width
    /// against its own at rest, its corner and how far its shadow is off it; and where its page draws.
    func nowReadout() -> String {
        guard let card = window as? LittleWindow, let content = card.contentView?.layer else { return "no card" }
        let moves: String = transition == nil ? "nothing" : transition is PeekCardMotion ? "card" : "pictures"
        let page: String = pageWindows.isEmpty ? "in-card" : "own-window"
        let layer: CALayer? = transition?.frameLayer
        let frame: CALayer? = layer?.presentation() ?? layer
        let drawn: CGFloat = frame?.bounds.width ?? card.frame.width
        let width: CGFloat = drawn / max(1, card.frame.width)
        let corner: CGFloat = frame?.cornerRadius ?? content.cornerRadius
        var off = "-"
        if let motion = transition as? PeekCardMotion, let shadow = dim?.cardShadow, let area = dim?.inWindowHost?.frame {
            let s = (shadow.presentation() ?? shadow).frame.offsetBy(dx: area.minX, dy: area.minY), c = motion.drawnFrame
            let across: CGFloat = max(abs(s.minX - c.minX), abs(s.maxX - c.maxX)), down: CGFloat = max(abs(s.minY - c.minY), abs(s.maxY - c.maxY))
            off = String(format: "%.1f,%.1f", across, down)
        }
        return String(format: "moves=%@ width=%.2f corner=%.1f shadow=%@ page=%@", moves, width, corner, off, page)
    }

    func endPeek() {
        guard isPeek, let dim else { return }
        self.dim = nil
        finder.close()
        transition?.remove()
        transition = nil
        detachPeekPanel(dim)
        if !drawnInWindow { dim.orderOut(nil) }
        if let controls {
            detachPeekPanel(controls)
            if !drawnInWindow { controls.orderOut(nil) }
            self.controls = nil
        }
        if let window {
            if !promoted { peekParent?.takeKeysBack(from: (window as? LittleWindow)?.host) }
            detachPeekPanel(window)
        }
        peekParent?.endPeekVeil(for: peekID)
        if expandsIntoTab { peekParent?.popExpandedPage() }
        // On its way out however it goes: Expand, Add to Split, the page's window.close() end it here, in
        // windowWillClose, with its window still visible. Unmarked, it stayed the Peek in front, and the
        // sidebar's address field kept its page for every tab after (#706). The flag syncs the field.
        if closingPeek { peekParent?.syncPeekAddress() } else { closingPeek = true }
        if !promoted, let pw = peekParent?.window, NSApp.isActive { pw.makeKeyAndOrderFront(nil) }
    }

    /// The Expand button: the page becomes a new tab, or with ⌘ held and Settings ▸ Links ▸ "⌘-click
    /// Expand opens in the tab" on, loads in the tab the Peek came from (PeekExpand, GitHub #380).
    func expandPeek(commandClick: Bool) {
        expandsIntoTab = true
        let source = peekSourceTab.flatMap { store.item($0) != nil ? $0 : nil }
        switch PeekExpand.target(commandClick: commandClick, hasSourceTab: source != nil, settings: store.settings) {
        case .newTab: promote(to: nil)
        case .sourceTab: if let source { loadInSourceTab(source) }
        }
    }

    /// The tab under the Peek navigates to the peeked page and the Peek goes, without its closing
    /// motion (Expand's own way out). The tab's history stays, so Back returns to where it was.
    private func loadInSourceTab(_ tabID: UUID) {
        guard hasPage, let parent = peekParent, let window else { return }
        let url = currentURL
        promoted = true  // the page lives on in the tab: not a closed Peek to reopen
        guard windowShouldClose(window) else { return }
        window.close()
        parent.loadPeekPage(url, inTab: tabID)
    }

    /// A link ⌥- or ⌥⇧⌘-clicked in the Peek: the Peek closes, and the tab under it and the link open in Split View, the
    /// link focused, as in Arc 1.178 (WindowLinkClick, #1771). A split at its pane limit says so and opens the link in a
    /// tab behind instead (SplitPaneLimit.link), as an Option-click in it does.
    func closeIntoSplit(_ url: String) {
        guard let parent = peekParent,
              let source = peekSourceTab.flatMap({ store.item($0) != nil ? $0 : nil }) ?? parent.selectedTabID else { return }
        closeWindow()
        parent.browserManagerOpenLinkInSplit(url, fromTab: source)
    }

    /// Add To Split: the peeked page becomes a tab and joins the tab under the Peek as a split
    /// pane, live as it is (Arc's openInSplit).
    func promoteToSplit() {
        guard let b = browser, hasPage, let parent = peekParent, let source = parent.selectedTabID else { return }
        guard parent.canAddPane(to: source) else {
            parent.showToast(L10n.tr("Cannot Add New Pane"))
            return
        }
        closePopup()
        commandBar.close()
        let sid = store.spaceID(ofItem: source) ?? parent.focusedSpaceID
        // Arc leaves a pinned tab where it is: the split is a new one at the top of Today, a copy
        // of the pinned tab's page beside the peeked one.
        var partner = source
        if store.isPinned(source), store.splitContaining(source) == nil, let page = store.item(source)?.tab {
            partner = store.createTab(url: page.url, title: page.savedTitle, in: sid, select: false, window: parent.windowID,
                                      container: page.containerID).id
        }
        let tab = store.createTab(url: b.currentURL, title: b.currentTitle, in: sid, select: false, window: parent.windowID,
                                  container: state.containerID)
        if let favicon, let key = FaviconKey.key(for: b.currentURL) { app.favicons.store(favicon, forKey: key, persist: !isIncognito) }
        movePage(b, to: tab.id, in: parent)
        parent.joinSplit(tab.id, with: partner)
    }
}
