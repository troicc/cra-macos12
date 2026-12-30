import AppKit
import CraEngine

/// The macOS 12 build's readouts of what only it can get wrong (docs/macos12.md): Chromium's windows that draw a page
/// themselves (ChromiumOwnWindow), a page in the card of a Little Window or a Peek (EmbeddedPages), presses in the title
/// bar's band (CraMonterey), the developer bar in a narrow card, the floating sidebar's shadow on the page, and DevTools
/// docked the way stock CEF docks them (HungDevTools).
extension AppDelegate {
    func debugURLMonterey(_ dict: [String: String]) -> Bool {
        // chromiumFits=<label>: "chromium fits <label>: windows=2 off=0", the visible windows Chromium draws a page or DevTools
        // in, and how many draw it somewhere else than where its clicks land, with the points each one is off.
        if let label = dict["chromiumFits"] {
            CraLog.note("chromium fits \(label): \(chromiumFitsReadout())")
            return true
        }
        // pressArea=<label>: "press area <label>: pill=whole open=whole back=- strip=moves", whether macOS moves the newest
        // Little Window for a press on its address, on "Open in" or on Back ("whole": from no point of it, else the share of it
        // that does; "-" while it doesn't show), and whether the bare strip over the address still moves it.
        if let label = dict["pressArea"] {
            let strip = littleWindows.last(where: { !$0.isPeek })?.shell.toolbarHost as? LittleToolbarView
            CraLog.note("press area \(label): \(strip.map { pressAreaReadout($0) } ?? "no Little Window")")
            return true
        }
        // developerBarFits=<label>: "developer bar fits <label>: shown=copy,console clipped=0 address=157", the focused
        // pane's developer bar: its buttons that show, how many lie past its edges or over one another, the address's width.
        if let label = dict["developerBarFits"] {
            let bar = main.shell.focusedCard?.toolbarHost as? PaneToolbarView
            CraLog.note("developer bar fits \(label): \(bar?.debugDeveloperBarFits() ?? "no bar")")
            return true
        }
        // floatingSidebarEdge=<label>: "floating sidebar edge <label>: beside=EFEFEF page=FFFFFF", the colours on screen 1 pt
        // past the edge of the sidebar that is out, where its shadow falls, and 30 pt past it.
        if let label = dict["floatingSidebarEdge"] {
            CraLog.note("floating sidebar edge \(label): \(main.floatingSidebar?.edgeColours ?? "-")")
            return true
        }
        // The docked DevTools' commands, for DevTools in a window hung on the browser window. Without one they go on to the
        // engine's (AppDelegate+DebugURL3), whose DevTools are in the card.
        if let hung = HungDevTools(main.currentBrowser, in: main.window) {
            if dict["devtoolsClick"] != nil { hung.click(); return true }
            if let label = dict["devToolsHandle"] {
                CraLog.note("devtools handle \(label): \(hung.handleReadout)")
                return true
            }
            if let by = dict["devToolsHandleDrag"].flatMap(Double.init) { hung.dragHandle(by: CGFloat(by)); return true }
            // Its own line, before devToolsShown='s: "devtools window <label>: top=0 inside=1".
            if let label = dict["devToolsShown"] { CraLog.note("devtools window \(label): \(hung.placeReadout)") }
        }
        // peekPictures=<label>: "peek pictures <label>: 0", how many pictures of a Peek's card lie over the browser window:
        // one while a Peek that moves by pictures opens or closes, never one that stays.
        if let label = dict["peekPictures"] {
            let left = (main.window?.contentView?.subviews ?? []).compactMap { $0 as? PeekInWindowHost }.filter { $0.level == .transition }
            CraLog.note("peek pictures \(label): \(left.count)")
            return true
        }
        // downloadLeftovers=<label>: "download leftovers <label>: 1", the hidden files in the download folder: Chromium keeps a
        // download in one until it has its place, and until a cancelled one is ended.
        if let label = dict["downloadLeftovers"] {
            let names = (try? FileManager.default.contentsOfDirectory(atPath: DownloadDestinations.downloadsFolder.path)) ?? []
            CraLog.note("download leftovers \(label): \(names.filter { $0.hasPrefix(".") && ![".DS_Store", ".localized"].contains($0) }.count)")
            return true
        }
        // littlePage=<label>: "little page <label>: embedded=1 off=0 page=1180x720" for the newest Little Window or Peek: whether
        // its page is in its card, and how far the picture is from the view that takes the clicks. What Cra's own look at the
        // page finds (#848) is said after it, by the same command.
        if let label = dict["littlePage"], let little = littleWindows.last {
            CraLog.note("little page \(label): \(littlePageReadout(little))")
        }
        return false
    }

    private func chromiumFitsReadout() -> String {
        var drawing = 0
        var off: [String] = []
        for window in NSApp.windows where window.isVisible {
            guard let points = ChromiumOwnWindow.offset(of: window) else { continue }
            drawing += 1
            if points > 0.5 { off.append("\(NSStringFromClass(type(of: window))) \(Int(points.rounded())) pt") }
        }
        return "windows=\(drawing) off=\(off.count)" + (off.isEmpty ? "" : " (\(off.joined(separator: ", ")))")
    }

    private func littlePageReadout(_ little: LittleWindowController) -> String {
        guard let browser = little.browser else { return "no page" }
        let area: NSView = little.shell.page
        func size(_ rect: NSRect) -> String { "page=\(Int(rect.width))x\(Int(rect.height))" }
        // The engine's page is a view of its own, wherever it is.
        guard let host = browser.hostWindow else {
            return "embedded=\(browser.containerView.isDescendant(of: area) ? 1 : 0) off=0 \(size(browser.containerView.frame))"
        }
        // Still in its own Chrome window, as it is with DevTools docked.
        guard EmbeddedPages.isHost(host), let views = EmbeddedPages.pageViews(of: host), let picture = views.first, let input = views.last else {
            return "embedded=0 off=\(Int((ChromiumOwnWindow.offset(of: host) ?? 0).rounded())) \(size(host.frame))"
        }
        func apart(_ a: NSRect, _ b: NSRect) -> CGFloat {
            let origin: CGFloat = max(abs(a.minX - b.minX), abs(a.minY - b.minY))
            let extent: CGFloat = max(abs(a.width - b.width), abs(a.height - b.height))
            return max(origin, extent)
        }
        // The input view keeps the room Chromium gives a bar over the page (#241), so it is compared with its place, not the card.
        let place = EmbeddedPages.chromiumInsets(of: input)?.frame(in: area.bounds, flipped: area.isFlipped) ?? area.bounds
        let off: CGFloat = max(apart(picture.frame, area.bounds), apart(input.frame, place))
        let embedded = views.allSatisfy { $0.superview === area }
        return "embedded=\(embedded ? 1 : 0) off=\(Int(off.rounded())) \(size(input.frame))"
    }

    private func pressAreaReadout(_ strip: LittleToolbarView) -> String {
        guard let window = strip.window else { return "no window" }
        func moves(_ x: CGFloat, _ y: CGFloat) -> Bool { CraMonterey.dragsWindow(window, at: strip.convert(NSPoint(x: x, y: y), to: nil)) }
        let areas = strip.debugPressAreas
        var words: [String] = []
        for area in areas {
            guard let frame = area.frame?.insetBy(dx: 1, dy: 1), !frame.isEmpty else { words.append("\(area.name)=-"); continue }
            var points = 0, moving = 0
            for x in stride(from: frame.minX, through: frame.maxX, by: 4) {
                for y in stride(from: frame.minY, through: frame.maxY, by: 2) {
                    points += 1
                    if moves(x, y) { moving += 1 }
                }
            }
            words.append("\(area.name)=\(moving == 0 ? "whole" : "\(max(1, 100 * moving / points))%")")
        }
        if let pill = areas.first(where: { $0.name == "pill" })?.frame {
            let bare = [CGFloat(0.25), 0.5, 0.75].allSatisfy { moves(pill.minX + pill.width * $0, pill.minY / 2) }
            words.append("strip=\(bare ? "moves" : "stays")")
        }
        return words.joined(separator: " ")
    }
}

/// DevTools docked on stock CEF: a window of Chrome's hung on the browser window and as large as the card, with the page's own
/// window over the room the frontend leaves it. The engine's are views in the card (EmbeddedDevTools), which the readouts of
/// Tests/Scenarios/devtools-*.scenario were made for; here are the same words for these.
@MainActor
struct HungDevTools {
    private let dev: NSWindow
    private let page: NSWindow
    private let window: NSWindow
    /// The page's length along the split when devToolsHandleDrag= last dragged the handle.
    private static var lengthBeforeDrag: CGFloat?

    /// Nil for the engine's DevTools, for closed ones, and for ones undocked into a window of their own.
    init?(_ browser: CraBrowser?, in window: NSWindow?) {
        guard let window, let browser, let page = browser.hostWindow, let dev = browser.devToolsWindow, dev.parent === window,
              !dev.styleMask.contains(.titled) else { return nil }
        self.dev = dev
        self.page = page
        self.window = window
    }

    /// The handle between the page and DevTools (#1762), in the DevTools window here.
    private var handle: DevToolsHandleView? { dev.contentView.flatMap { EmbeddedDevTools.handle(in: $0) } }

    /// The room the frontend left the page, the handle's strip with it, on screen.
    private var room: NSRect { handle?.split.map { window.convertToScreen($0.room) } ?? page.frame }

    private var side: DevToolsHandle.Side? {
        let d = dev.frame, p = room
        guard d.insetBy(dx: -0.5, dy: -0.5).contains(p) else { return nil }
        if p.height < d.height - 1 { return p.minY > d.minY + 0.5 ? .bottom : .top }
        if p.width < d.width - 1 { return p.minX > d.minX + 0.5 ? .left : .right }
        return nil
    }

    /// DevTools' own part of their window, beside the room.
    private var frontend: NSRect? {
        let d = dev.frame, p = room
        switch side {
        case .bottom?: return NSRect(x: d.minX, y: d.minY, width: d.width, height: p.minY - d.minY)
        case .top?: return NSRect(x: d.minX, y: p.maxY, width: d.width, height: d.maxY - p.maxY)
        case .left?: return NSRect(x: d.minX, y: d.minY, width: p.minX - d.minX, height: d.height)
        case .right?: return NSRect(x: p.maxX, y: d.minY, width: d.maxX - p.maxX, height: d.height)
        case nil: return nil
        }
    }

    /// devToolsShown='s "docked=1 side=right hits=1,1,1 focus=… key=…".
    var readout: String {
        let key = NSApp.keyWindow
        let focus = key === dev ? "devtools" : key === page ? "page" : "other"
        let holder = key == nil ? "none" : key === window || key === dev || key === page ? "main" : "other"
        return " docked=\(side != nil && dev.isVisible ? 1 : 0)" + (side.map { " side=\($0.rawValue)" } ?? "")
            + (hits.map { " hits=\($0)" } ?? "") + " focus=\(focus) key=\(holder)"
    }

    /// How far the page's top is from the card's (undocked and docked again, it stayed a title bar lower), and whether the
    /// DevTools window is inside the browser window, which doesn't cut it off.
    var placeReadout: String {
        let top = side == .top ? 0 : Int((dev.frame.maxY - page.frame.maxY).rounded())
        return "top=\(top) inside=\(window.frame.insetBy(dx: -0.5, dy: -0.5).contains(dev.frame) ? 1 : 0)"
    }

    /// What takes a click at the frontend's toolbar, in its middle and 2 pt from the page's room: "1" for the frontend's own
    /// view, else the class in the way (EmbeddedDevTools.debugHits).
    private var hits: String? {
        guard let side, let part = frontend else { return nil }
        let edge: NSPoint
        switch side {
        case .bottom: edge = NSPoint(x: part.midX, y: part.maxY - 2)
        case .top: edge = NSPoint(x: part.midX, y: part.minY + 2)
        case .left: edge = NSPoint(x: part.maxX - 2, y: part.midY)
        case .right: edge = NSPoint(x: part.minX + 2, y: part.midY)
        }
        // Front to back. A window that has no view at a point lets the click through, as one that ignores the pointer does.
        let listed = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
        let windows: [NSWindow] = listed.compactMap { info in
            guard let number = info[kCGWindowNumber as String] as? Int else { return nil }
            return NSApp.window(withWindowNumber: number)
        }.filter { !$0.ignoresMouseEvents && $0.alphaValue > 0 }
        let points = [NSPoint(x: part.midX, y: part.maxY - 12), NSPoint(x: part.midX, y: part.midY), edge]
        return points.map { point -> String in
            for w in windows where w.frame.contains(point) {
                guard let content = w.contentView,
                      let view = (content.superview ?? content).hitTest(w.convertPoint(fromScreen: point)) else { continue }
                let name = NSStringFromClass(type(of: view))
                return w === dev ? (name == "RenderWidgetHostViewCocoa" ? "1" : name) : "\(NSStringFromClass(type(of: w)))/\(name)"
            }
            return "none"
        }.joined(separator: ",")
    }

    /// devtoolsClick=1: a click in the middle of the frontend, through the app's event queue.
    func click() {
        guard let part = frontend else { return }
        TestGesture.click(at: dev.convertPoint(fromScreen: NSPoint(x: part.midX, y: part.midY)), in: dev)
    }

    /// devToolsHandle='s "side=right size=10x640 dot=6 look=dark gap=0 moved=none" (EmbeddedDevTools.debugHandle).
    var handleReadout: String {
        guard let handle, let split = handle.split else { return "none" }
        let p = page.frame, strip = dev.convertToScreen(handle.convert(handle.bounds, to: nil))
        let gap: CGFloat
        switch split.side {
        case .right: gap = strip.minX - p.maxX
        case .left: gap = p.minX - strip.maxX
        case .bottom: gap = p.minY - strip.maxY
        case .top: gap = strip.minY - p.maxY
        }
        let along: CGFloat = split.side == .right || split.side == .left ? p.width : p.height
        let moved = Self.lengthBeforeDrag.map { "\(Int((along - $0).rounded()))" } ?? "none"
        let dot: CGFloat = handle.layer?.sublayers?.last?.frame.width ?? 0
        return "side=\(split.side.rawValue) size=\(Int(strip.width.rounded()))x\(Int(strip.height.rounded())) dot=\(Int(dot.rounded()))"
            + " look=\(handle.isDark ? "dark" : "light") gap=\(Int(gap.rounded())) moved=\(moved)"
    }

    /// devToolsHandleDrag=<points>: the handle dragged that far, towards DevTools when positive, from beside its dot.
    func dragHandle(by distance: CGFloat) {
        guard let handle, let split = handle.split else { return }
        let across = split.side == .right || split.side == .left
        Self.lengthBeforeDrag = across ? page.frame.width : page.frame.height
        let way: CGFloat = split.side == .right || split.side == .top ? distance : -distance
        let box = handle.bounds
        let from = across ? NSPoint(x: box.midX, y: box.midY + 37) : NSPoint(x: box.midX + 37, y: box.midY)
        TestGesture.drag(from: handle.convert(from, to: nil), by: across ? NSPoint(x: way, y: 0) : NSPoint(x: 0, y: way), in: dev)
    }
}
