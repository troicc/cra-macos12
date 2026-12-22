import AppKit

// The traffic lights moved into a taller title row are whole: drawn, pressed and hovered (TitleBarRoom), and the row's own
// buttons keep their presses under it (CraMonterey). Off screen; no events, no activation. WITHOUT_FIX=1 and
// WITHOUT_MONTEREY=1 leave one out, to see it fail on macOS 12 or 13. From macOS 14 on both do nothing, and AppKit's own is checked.
@main
struct TitleBarRoomTests {
    @MainActor static var failures = 0
    @MainActor static func expect(_ ok: Bool, _ what: String) {
        if !ok { failures += 1 }
        print(ok ? "ok   \(what)" : "FAIL \(what)")
    }

    /// The window's title row, placed as CraWindow.positionTrafficLights does.
    @MainActor final class RowWindow: NSWindow {
        var centre: CGFloat = 24, leading: CGFloat = 13
        static let withoutTheFix = ProcessInfo.processInfo.environment["WITHOUT_FIX"] != nil
        override func constrainFrameRect(_ r: NSRect, to screen: NSScreen?) -> NSRect { r }
        override var canBecomeKey: Bool { false }
        override var canBecomeMain: Bool { false }
        var lights: [NSButton] { [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton].compactMap { standardWindowButton($0) } }
        override func layoutIfNeeded() {
            super.layoutIfNeeded()
            place()
        }
        func place() {
            if !Self.withoutTheFix, !TitleBarRoom.make(44, in: self) { return }
            let first = lights.first?.frame.minX ?? 0
            var moved = false
            defer { if moved, !Self.withoutTheFix { TitleBarRoom.refitHoverOnceStill(in: self) } }
            for b in lights {
                guard let bar = b.superview else { continue }
                let target = NSPoint(x: leading + b.frame.minX - first, y: bar.bounds.height - centre - b.frame.height / 2)
                if abs(b.frame.minX - target.x) > 0.5 || abs(b.frame.minY - target.y) > 0.5 { b.setFrameOrigin(target); moved = true }
            }
        }
        /// Every area that brings the group's glyphs out holds all three lights.
        var hoverOnThem: Bool {
            guard let frame = contentView?.superview, let bar = lights.first?.superview else { return false }
            let row = lights.map { $0.convert($0.bounds, to: nil) }.reduce(NSRect.null) { $0.union($1) }
            let areas = [frame, bar].flatMap { v in
                v.trackingAreas.filter { ($0.owner as AnyObject?) === v && $0.rect.height == row.height && $0.rect.width > row.height * 2 }.map { v.convert($0.rect, to: nil) }
            }
            return !areas.isEmpty && areas.allSatisfy { $0.insetBy(dx: -0.5, dy: -0.5).contains(row) }
        }
        /// The part of the three discs whose press reaches the button, in percent.
        var pressed: Int {
            guard let frame = contentView?.superview else { return 0 }
            var all = 0, hit = 0
            for b in lights {
                let f = b.convert(b.bounds, to: nil)
                for dy in stride(from: -5.75, through: 5.75, by: 0.5) { for dx in stride(from: -5.75, through: 5.75, by: 0.5) where dx * dx + dy * dy <= 36 {
                    all += 1
                    if frame.hitTest(NSPoint(x: f.midX + dx, y: f.midY + dy)) === b { hit += 1 }
                } }
            }
            return 100 * hit / all
        }
    }

    /// Whether a press at `p` moves the window: AppKit's band less the views it leaves out, as it tells the window server.
    @MainActor static func dragsWindow(_ p: NSPoint, _ w: NSWindow) -> Bool {
        let band = NSSelectorFromString("_draggableFrame"), region = NSSelectorFromString("_regionForOpaqueViewsBlockingDraggableFrame:")
        guard w.responds(to: band), w.responds(to: region), let inRegion = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGSPointInRegion") else { return false }
        typealias Band = @convention(c) (AnyObject, Selector) -> NSRect
        typealias Region = @convention(c) (AnyObject, Selector, NSRect) -> UnsafeRawPointer?
        typealias InRegion = @convention(c) (UnsafeRawPointer?, UnsafePointer<CGPoint>) -> Bool
        let r = unsafeBitCast(w.method(for: band), to: Band.self)(w, band)
        var point = p
        return r.contains(p) && !unsafeBitCast(inRegion, to: InRegion.self)(unsafeBitCast(w.method(for: region), to: Region.self)(w, region, r), &point)
    }

    /// A button of the title row, as Cra's are: it takes its presses and never the keyboard.
    final class RowButton: NSView {
        override var mouseDownCanMoveWindow: Bool { false }
        override func mouseDown(with event: NSEvent) {}
    }

    @MainActor static func turn(_ s: TimeInterval = 0.1) { RunLoop.main.run(until: Date(timeIntervalSinceNow: s)) }

    @MainActor static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        if ProcessInfo.processInfo.environment["WITHOUT_MONTEREY"] == nil { CraMonterey.install() }
        let w = RowWindow(contentRect: NSRect(x: 9000, y: 5000, width: 500, height: 240),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        w.isReleasedWhenClosed = false
        w.collectionBehavior = [.transient, .ignoresCycle]
        w.titlebarAppearsTransparent = true
        w.titleVisibility = .hidden
        w.isMovableByWindowBackground = true
        let content = NSView(frame: NSRect(x: 0, y: 0, width: 500, height: 240))
        content.wantsLayer = true
        w.contentView = content
        let rowButtons = [NSRect(x: 77, y: 7, width: 32, height: 32), NSRect(x: 120, y: 30, width: 32, height: 20)].map { r -> RowButton in
            let b = RowButton(frame: NSRect(x: r.minX, y: 240 - r.maxY, width: r.width, height: r.height))
            b.autoresizingMask = [.minYMargin]
            content.addSubview(b)
            return b
        }
        let ownLayout = w.frame.height - w.contentLayoutRect.maxY
        w.place()
        w.orderBack(nil)
        turn()
        func whole(_ when: String) {
            turn(0.15)
            let line = w.lights.map { w.frame.height - $0.convert($0.bounds, to: nil).midY }
            expect(line == [w.centre, w.centre, w.centre], "\(when): the lights stand on the row's line, \(w.centre) pt down (\(line))")
            expect(TitleBarRoom.shown(w) == 100, "\(when): the whole discs show (\(TitleBarRoom.shown(w)) %)")
            // From macOS 14 the part under AppKit's own bar shows but belongs to the view below it.
            if TitleBarRoom.isNeeded { expect(w.pressed == 100, "\(when): the whole discs take a press (\(w.pressed) %)") }
            expect(w.hoverOnThem, "\(when): the pointer anywhere on them brings the glyphs out")
            for b in rowButtons {
                let r = b.convert(b.bounds, to: nil)
                let kept = stride(from: r.minY + 1, to: r.maxY, by: 2).allSatisfy { !dragsWindow(NSPoint(x: r.midX, y: $0), w) }
                expect(kept && w.contentView!.superview!.hitTest(NSPoint(x: r.midX, y: r.maxY - 1)) === b,
                       "\(when): the row's button \(Int(w.frame.height - r.maxY))…\(Int(w.frame.height - r.minY)) pt down keeps its presses")
            }
            expect(w.lights.allSatisfy { l in let f = l.convert(l.bounds, to: nil); return stride(from: f.midY - 5.5, through: f.midY + 5.5, by: 1).allSatisfy { !dragsWindow(NSPoint(x: f.midX, y: $0), w) } },
                   "\(when): a press on a light never moves the window")
            expect(w.frame.height - w.contentLayoutRect.maxY == ownLayout, "\(when): the content's layout is AppKit's own")
        }
        whole("docked")
        w.centre = 28; w.leading = 16; w.place(); turn(); whole("in the Library")
        w.centre = 29; w.leading = 18; w.place(); turn(); whole("in the floating sidebar")
        w.centre = 24; w.leading = 213; w.place(); turn(); whole("on the right")
        w.leading = 13; w.place(); turn()
        w.setFrame(NSRect(x: 9000, y: 5000, width: 620, height: 300), display: true); turn(); whole("resized")
        w.title = "a page"; turn(); whole("with a new title")
        w.appearance = NSAppearance(named: .darkAqua); turn(); whole("in dark")
        w.isDocumentEdited = true; turn(); whole("edited")
        for b in w.lights { b.isHidden = true }
        w.leading = 13 - 1000; w.place(); turn()
        let frame = w.contentView!.superview!
        expect(!stride(from: 1.0, to: 500, by: 3).contains { x in stride(from: 1.0, to: 60, by: 3).contains { y in
            w.lights.contains { $0 === frame.hitTest(NSPoint(x: x, y: w.frame.height - y)) } } }, "parked, they take no press in the window")
        // Where the bar isn't the window's (full screen), it is left alone.
        if TitleBarRoom.isNeeded, let container = w.lights.first?.superview?.superview {
            let elsewhere = NSView(frame: container.frame); container.removeFromSuperview(); elsewhere.addSubview(container)
            let was = container.frame
            expect(!TitleBarRoom.make(60, in: w) && container.frame == was, "a bar that is in another window is AppKit's")
        }
        w.orderOut(nil)
        print(failures == 0 ? "all title bar room checks pass" : "\(failures) failed")
        exit(failures == 0 ? 0 : 1)
    }
}
