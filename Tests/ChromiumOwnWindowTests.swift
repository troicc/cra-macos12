import AppKit

/// The view Chromium draws a page in, by the name it has there.
@objc(ViewsCompositorSuperview) final class Picture: NSView {}
/// The page's input view beside it.
@objc(WebContentsViewCocoa) final class Input: NSView {}

/// Chromium's own windows draw where their clicks land (ChromiumOwnWindow). Real windows, never on screen; no Chromium.
@main
enum ChromiumOwnWindowTests {
    private static var checks = 0

    @MainActor
    static func main() {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        thePictureFillsTheWindow()
        aWindowMadeSmallerThanItsTitleBar()
        undockedDevToolsKeepTheirTitleBar()
        print("Chromium's own windows: \(checks) checks passed")
    }

    /// 18 pt too tall, as macOS 12 left it: the picture fits, and what isn't the picture keeps its place.
    @MainActor
    private static func thePictureFillsTheWindow() {
        let w = window(NSRect(x: -9000, y: -9000, width: 400, height: 300), titled: false)
        let (picture, input) = fill(w)
        picture.frame.size.height += 18
        // Chromium's room for a bar over the page (#241).
        input.frame = NSRect(x: 0, y: 0, width: 400, height: 260)
        expect(ChromiumOwnWindow.offset(of: w) == 18, "off by 18 pt before: \(ChromiumOwnWindow.offset(of: w).map { "\($0)" } ?? "none")")
        ChromiumOwnWindow.fit(w)
        expect(ChromiumOwnWindow.offset(of: w) == 0, "the picture fills the window")
        expect(picture.frame == NSRect(x: 0, y: 0, width: 400, height: 300), "from its corner: \(picture.frame)")
        expect(input.frame == NSRect(x: 0, y: 0, width: 400, height: 260), "the input view stays where Chromium put it")
        expect(ChromiumOwnWindow.offset(of: window(.zero, titled: false)) == nil, "a window that draws no page has no offset")
    }

    /// As Chromium makes one: 10 pt high while it still has a title bar, which its window class takes off the content view, 28 pt
    /// on macOS 12. A view that follows the content view stops at no height, and is 18 pt taller than the window from then on.
    @MainActor
    private static func aWindowMadeSmallerThanItsTitleBar() {
        let w = window(NSRect(x: -9000, y: -9000, width: 10, height: 10), titled: false)
        _ = fill(w)
        w.contentView?.setFrameSize(NSSize(width: 10, height: -18))
        w.contentView?.setFrameSize(NSSize(width: 10, height: 10))
        w.setFrame(NSRect(x: -9000, y: -9000, width: 1062, height: 800), display: false)
        // Seen on macOS 12.6; a newer AppKit may lay it out otherwise, and the fit has to hold there too.
        if ProcessInfo.processInfo.operatingSystemVersion.majorVersion == 12 {
            expect(ChromiumOwnWindow.offset(of: w) == 18, "18 pt off as it was made: \(ChromiumOwnWindow.offset(of: w).map { "\($0)" } ?? "none")")
        }
        ChromiumOwnWindow.fit(w)
        expect(ChromiumOwnWindow.offset(of: w) == 0, "and fits")
        w.setFrame(NSRect(x: -9000, y: -9000, width: 700, height: 500), display: false)
        expect(ChromiumOwnWindow.offset(of: w) == 0, "and follows the window's size from then on")
    }

    /// Undocked DevTools have a title bar of their own: their content view is AppKit's to place, under it.
    @MainActor
    private static func undockedDevToolsKeepTheirTitleBar() {
        let w = window(NSRect(x: -9000, y: -9000, width: 400, height: 300), titled: true)
        let (picture, _) = fill(w)
        let content = w.contentView?.frame ?? .zero
        picture.frame.size.height += 18
        ChromiumOwnWindow.fit(w)
        expect(w.contentView?.frame == content && content.height < 300, "a titled window's content stays under its title bar: \(content)")
        expect(picture.frame.size == content.size, "and the picture fills that")
    }

    @MainActor
    private static func window(_ frame: NSRect, titled: Bool) -> NSWindow {
        let w = NSWindow(contentRect: frame, styleMask: titled ? [.titled] : [.borderless], backing: .buffered, defer: true)
        w.isReleasedWhenClosed = false
        w.setFrame(frame, display: false)
        return w
    }

    /// Chromium's two views over all of `w`, following its size.
    @MainActor
    private static func fill(_ w: NSWindow) -> (Picture, Input) {
        let bounds = w.contentView?.bounds ?? .zero
        let picture = Picture(frame: bounds), input = Input(frame: bounds)
        for v in [picture, input] as [NSView] {
            v.autoresizingMask = [.width, .height]
            w.contentView?.addSubview(v)
        }
        return (picture, input)
    }

    private static func expect(_ ok: Bool, _ what: String) {
        checks += 1
        guard !ok else { return }
        FileHandle.standardError.write(Data("FAIL \(what)\n".utf8))
        exit(1)
    }
}
