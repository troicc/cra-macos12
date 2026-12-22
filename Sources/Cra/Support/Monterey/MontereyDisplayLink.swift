import AppKit
import CoreVideo

/// macOS 14's `NSView.displayLink(target:selector:)`, on macOS 12: a CVDisplayLink that follows the view's screen, so
/// Cra's frame-by-frame motion runs at the screen's own rate (144 Hz on a gaming display, 60 on the built-in one)
/// and in step with it. The first port had a 60 Hz timer here, which stuttered on any screen.
///
/// CoreVideo calls on its own thread; each frame goes to the main queue once. A main thread that is late gets the newest
/// frame, never a queue of old ones. As with CADisplayLink, a running link lives until `invalidate()`; the target is
/// held weakly, and a link whose target is gone ends itself.
final class MontereyDisplayLink: NSObject {
    /// The last frame's time, and when the one being drawn now will show, on CACurrentMediaTime's clock.
    private(set) var timestamp: CFTimeInterval = CACurrentMediaTime()
    private(set) var targetTimestamp: CFTimeInterval = CACurrentMediaTime()
    /// The screen's time between frames.
    private(set) var duration: CFTimeInterval = 1.0 / 60
    /// A lower rate than the screen's, as CADisplayLink's; 0 is the screen's own.
    var preferredFrameRateRange = CAFrameRateRange.default
    var isPaused = false {
        didSet { if isPaused != oldValue, started { isPaused ? stopLink() : startLink() } }
    }

    private weak var view: NSView?
    private weak var window: NSWindow?
    private weak var target: AnyObject?
    private let selector: Selector
    private var link: CVDisplayLink?
    private var display: CGDirectDisplayID = 0
    private var frames: DispatchSourceUserDataAdd?
    private let latest = Latest()
    private var started = false
    private var lastDrawn: CFTimeInterval = 0
    /// Set while running: the link holds itself, as the run loop holds a CADisplayLink.
    private var alive: MontereyDisplayLink?

    /// The newest frame CoreVideo told of, written on its thread and read on the main one.
    private final class Latest: @unchecked Sendable {
        private let lock = NSLock()
        private var now: CFTimeInterval = 0
        private var shows: CFTimeInterval = 0
        private var period: CFTimeInterval = 0

        func set(now: CFTimeInterval, shows: CFTimeInterval, period: CFTimeInterval) {
            lock.lock(); defer { lock.unlock() }
            (self.now, self.shows, self.period) = (now, shows, period)
        }

        func read() -> (now: CFTimeInterval, shows: CFTimeInterval, period: CFTimeInterval) {
            lock.lock(); defer { lock.unlock() }
            return (now, shows, period)
        }
    }

    init(view: NSView? = nil, window: NSWindow? = nil, target: AnyObject, selector: Selector) {
        self.view = view
        self.window = window
        self.target = target
        self.selector = selector
        super.init()
    }

    /// The run loop and mode are CADisplayLink's arguments: frames come through the main queue, which every mode Cra
    /// draws in serves (tracking and modal loops are common modes).
    func add(to runloop: RunLoop, forMode mode: RunLoop.Mode) {
        guard !started else { return }
        started = true
        alive = self
        let source = DispatchSource.makeUserDataAddSource(queue: .main)
        source.setEventHandler { [weak self] in self?.frame() }
        source.resume()
        frames = source
        if !isPaused { startLink() }
    }

    func invalidate() {
        stopLink()
        link = nil
        frames?.cancel()
        frames = nil
        target = nil
        started = false
        alive = nil
    }

    private func screenDisplay() -> CGDirectDisplayID {
        let screen = (view?.window ?? window)?.screen ?? NSScreen.main
        return (screen?.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? CGMainDisplayID()
    }

    private func startLink() {
        let wanted = screenDisplay()
        if link == nil || display != wanted {
            if let link { CVDisplayLinkStop(link) }
            var made: CVDisplayLink?
            guard CVDisplayLinkCreateWithCGDisplay(wanted, &made) == kCVReturnSuccess, let made, let frames else { return }
            display = wanted
            link = made
            let latest = latest
            CVDisplayLinkSetOutputHandler(made) { _, now, output, _, _ in
                let clock = CVGetHostClockFrequency()
                let period = output.pointee.videoTimeScale > 0
                    ? Double(output.pointee.videoRefreshPeriod) / Double(output.pointee.videoTimeScale) : 0
                latest.set(now: Double(now.pointee.hostTime) / clock, shows: Double(output.pointee.hostTime) / clock, period: period)
                frames.add(data: 1)
                return kCVReturnSuccess
            }
        }
        if let link, !CVDisplayLinkIsRunning(link) { CVDisplayLinkStart(link) }
    }

    private func stopLink() {
        if let link, CVDisplayLinkIsRunning(link) { CVDisplayLinkStop(link) }
    }

    private func frame() {
        guard started, !isPaused else { return }
        guard let target else { return invalidate() }
        // The window went to the other screen: that screen's frames from here on.
        if screenDisplay() != display { startLink() }
        let f = latest.read()
        if f.period > 0 { duration = f.period }
        let wanted = preferredFrameRateRange.preferred ?? preferredFrameRateRange.maximum
        if wanted > 0, f.now - lastDrawn < 1 / Double(wanted) - duration / 2 { return }
        lastDrawn = f.now
        timestamp = f.now
        // Never in the past: a late main thread draws for the frame after the one it missed.
        targetTimestamp = max(f.shows, CACurrentMediaTime())
        _ = target.perform(selector, with: self)
    }
}

extension NSView {
    func displayLink(target: AnyObject, selector: Selector) -> MontereyDisplayLink {
        MontereyDisplayLink(view: self, target: target, selector: selector)
    }
}

extension NSWindow {
    func displayLink(target: AnyObject, selector: Selector) -> MontereyDisplayLink {
        MontereyDisplayLink(window: self, target: target, selector: selector)
    }
}

/// QuartzCore's own came to the Mac with macOS 14.
typealias CADisplayLink = MontereyDisplayLink
