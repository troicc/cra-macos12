import AppKit
import SwiftUI
import UniformTypeIdentifiers

// SwiftUI names from macOS 13 and 14 that upstream's code uses, for the macOS 12 build. A type or member of this module
// wins over the SDK's of the same name, so the code that calls them stays as upstream wrote it.

// MARK: - onChange with the old and the new value (macOS 14)

private struct OnChangeOfBoth<Value: Equatable>: ViewModifier {
    /// The value and the action made with it. Before macOS 14 SwiftUI runs the action of the body the change ended, which sees
    /// everything else as it was then too: a new search in the icon picker scrolled to the last one's first symbol, and Settings'
    /// search went back to the row it had found as that row's light went out. The new body's action comes with the new value.
    private struct Watched: Equatable {
        let value: Value
        let action: (Value, Value) -> Void
        static func == (a: Watched, b: Watched) -> Bool { a.value == b.value }
    }

    let value: Value
    let initial: Bool
    let action: (Value, Value) -> Void

    func body(content: Content) -> some View {
        content
            .onAppear { if initial { action(value, value) } }
            // The capture list holds the value this body was made with: the old one when the change comes.
            .onChange(of: Watched(value: value, action: action), perform: { [value] new in new.action(value, new.value) })
    }
}

extension View {
    func onChange<V: Equatable>(of value: V, initial: Bool = false, _ action: @escaping (_ old: V, _ new: V) -> Void) -> some View {
        modifier(OnChangeOfBoth(value: value, initial: initial, action: action))
    }

    func onChange<V: Equatable>(of value: V, initial: Bool = false, _ action: @escaping () -> Void) -> some View {
        modifier(OnChangeOfBoth(value: value, initial: initial, action: { _, _ in action() }))
    }

}

// MARK: - A view's size as it changes (macOS 13)

extension View {
    func onGeometryChange<T: Equatable>(for type: T.Type, of transform: @escaping (GeometryProxy) -> T, action: @escaping (T) -> Void) -> some View {
        background(GeometryReader { proxy in
            let value = transform(proxy)
            Color.clear
                .onAppear { action(value) }
                .onChange(of: value, perform: action)
        })
    }
}

// MARK: - Scroll bars (macOS 13)

enum ScrollIndicatorVisibility { case automatic, visible, hidden, never }

/// Sets up the AppKit scroll view behind the SwiftUI one it is put on. Cra's scroll bars are the slim ones that show while
/// scrolling, as Arc's, also on a Mac whose setting is to show them always: those take 15 pt off a pane made to measure.
private struct ScrollerStyle: NSViewRepresentable {
    let visibility: ScrollIndicatorVisibility
    var flashes = false

    final class Finder: NSView {
        var visibility = ScrollIndicatorVisibility.automatic
        var flashes = false
        private var observer: NSObjectProtocol?

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let observer { NotificationCenter.default.removeObserver(observer) }
            observer = nil
            guard window != nil else { return }
            // AppKit puts the system's style back when the setting or the mouse changes.
            observer = NotificationCenter.default.addObserver(forName: NSScroller.preferredScrollerStyleDidChangeNotification, object: nil,
                                                              queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.style() } }
            // SwiftUI makes the scroll view beside this one in the same pass.
            DispatchQueue.main.async { [weak self] in
                self?.style()
                if self?.flashes == true { self?.scrollView?.flashScrollers() }
            }
        }

        deinit { if let observer { NotificationCenter.default.removeObserver(observer) } }

        /// The scroll view this lies behind: the nearest one in a view above that covers the same spot.
        private var scrollView: NSScrollView? {
            func first(in view: NSView) -> NSScrollView? {
                if let s = view as? NSScrollView { return s }
                for v in view.subviews { if let s = first(in: v) { return s } }
                return nil
            }
            var parent = superview
            let spot = convert(NSPoint(x: bounds.midX, y: bounds.midY), to: nil)
            while let p = parent {
                if let s = first(in: p), s.bounds.contains(s.convert(spot, from: nil)) { return s }
                parent = p.superview
            }
            return nil
        }

        func style() {
            guard let s = scrollView else { return }
            s.scrollerStyle = .overlay
            s.autohidesScrollers = true
            if visibility == .hidden || visibility == .never {
                s.hasVerticalScroller = false
                s.hasHorizontalScroller = false
            }
        }
    }

    func makeNSView(context: Context) -> Finder { Finder() }
    func updateNSView(_ view: Finder, context: Context) {
        (view.visibility, view.flashes) = (visibility, flashes)
        view.style()
    }
}

extension View {
    func scrollIndicators(_ visibility: ScrollIndicatorVisibility) -> some View { background(ScrollerStyle(visibility: visibility)) }
    func scrollIndicatorsFlash(onAppear: Bool) -> some View { background(ScrollerStyle(visibility: .automatic, flashes: onAppear)) }
}

// MARK: - Dropping an address on a view (macOS 13)

extension View {
    func dropDestination(for type: URL.Type, action: @escaping ([URL], CGPoint) -> Bool, isTargeted: ((Bool) -> Void)? = nil) -> some View {
        onDrop(of: [.fileURL, .url], isTargeted: isTargeted.map { set in Binding(get: { false }, set: set) }) { providers in
            let usable = providers.filter { $0.canLoadObject(ofClass: URL.self) }
            for provider in usable {
                _ = provider.loadObject(ofClass: URL.self) { url, _ in
                    if let url { DispatchQueue.main.async { _ = action([url], .zero) } }
                }
            }
            return !usable.isEmpty
        }
    }
}

// MARK: - Springs by duration (macOS 14)

extension Animation {
    static func smooth(duration: Double = 0.5, extraBounce: Double = 0) -> Animation {
        .spring(response: duration, dampingFraction: 1 - extraBounce, blendDuration: 0)
    }

    static func snappy(duration: Double = 0.5, extraBounce: Double = 0) -> Animation {
        .spring(response: duration, dampingFraction: 0.85 - extraBounce, blendDuration: 0)
    }

    static func bouncy(duration: Double = 0.5, extraBounce: Double = 0) -> Animation {
        .spring(response: duration, dampingFraction: 0.7 - extraBounce, blendDuration: 0)
    }

    static var smooth: Animation { smooth() }
    static var snappy: Animation { snappy() }
    static var bouncy: Animation { bouncy() }

    static func spring(duration: Double, bounce: Double = 0) -> Animation {
        .spring(response: duration, dampingFraction: bounce >= 0 ? 1 - bounce : 1 / (1 + bounce), blendDuration: 0)
    }
}

/// macOS 13.3's bounce of a scroll view that has nothing to scroll: before that it always gives a little.
enum ScrollBounce { case automatic, always, basedOnSize }

extension View {
    func scrollBounceBehavior(_ behavior: ScrollBounce) -> some View { self }
}

extension Image {
    /// macOS 13's weight of a symbol on its own: with a size where the symbol fills its frame anyway.
    func fontWeight(_ weight: Font.Weight) -> some View { font(.body.weight(weight)) }
}

/// macOS 14's Spring, as far as Cra samples one: from 0 to a target, at rest or thrown.
struct Spring: Hashable, Sendable {
    let omega: Double
    let ratio: Double

    init(response: Double, dampingRatio: Double) { (omega, ratio) = (2 * .pi / max(0.01, response), max(0.01, dampingRatio)) }
    init(duration: Double = 0.5, bounce: Double = 0) { self.init(response: duration, dampingRatio: bounce >= 0 ? 1 - bounce : 1 / (1 + bounce)) }

    func value(target: Double, initialVelocity: Double = 0, time t: Double) -> Double {
        // How far from the target, and how fast, at the start.
        let x = -target, v = initialVelocity
        if ratio < 1 {
            let damped = omega * (1 - ratio * ratio).squareRoot()
            return target + exp(-ratio * omega * t) * (x * cos(damped * t) + (v + ratio * omega * x) / damped * sin(damped * t))
        }
        if ratio == 1 { return target + (x + (v + omega * x) * t) * exp(-omega * t) }
        let s = omega * (ratio * ratio - 1).squareRoot()
        let a = -ratio * omega + s, b = -ratio * omega - s
        let c = (v - b * x) / (a - b)
        return target + c * exp(a * t) + (x - c) * exp(b * t)
    }

    /// Until it stays within a thousandth of the target.
    var settlingDuration: Double {
        let slowest = ratio <= 1 ? ratio * omega : ratio * omega - omega * (ratio * ratio - 1).squareRoot()
        // A critically damped one comes in slower than its rate alone says.
        return min(10, (abs(ratio - 1) < 0.05 ? 9.3 : 6.9) / slowest)
    }
}

// MARK: - The pointer's place over a view (macOS 13)

enum HoverPhase: Equatable {
    case active(CGPoint)
    case ended
}

private struct HoverTracker: NSViewRepresentable {
    let action: (HoverPhase) -> Void

    final class Tracker: NSView {
        var action: (HoverPhase) -> Void = { _ in }
        private var inside = false

        override var isFlipped: Bool { true }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            trackingAreas.forEach(removeTrackingArea)
            addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .mouseMoved, .activeInActiveApp, .inVisibleRect],
                                           owner: self, userInfo: nil))
        }

        private func at(_ event: NSEvent) { action(.active(convert(event.locationInWindow, from: nil))) }
        override func mouseEntered(with event: NSEvent) { inside = true; at(event) }
        override func mouseMoved(with event: NSEvent) { inside = true; at(event) }
        override func mouseExited(with event: NSEvent) { inside = false; action(.ended) }

        override func viewWillMove(toWindow window: NSWindow?) {
            super.viewWillMove(toWindow: window)
            if window == nil, inside { inside = false; action(.ended) }
        }
    }

    func makeNSView(context: Context) -> Tracker { Tracker() }
    func updateNSView(_ view: Tracker, context: Context) { view.action = action }
}

extension View {
    func onContinuousHover(coordinateSpace: CoordinateSpace = .local, perform action: @escaping (HoverPhase) -> Void) -> some View {
        background(HoverTracker(action: action))
    }
}

// MARK: - Shapes and layout (macOS 13)

struct UnevenRoundedRectangle: InsettableShape {
    var topLeadingRadius: CGFloat = 0
    var bottomLeadingRadius: CGFloat = 0
    var bottomTrailingRadius: CGFloat = 0
    var topTrailingRadius: CGFloat = 0
    var style: RoundedCornerStyle = .continuous
    private var insetAmount: CGFloat = 0

    init(topLeadingRadius: CGFloat = 0, bottomLeadingRadius: CGFloat = 0, bottomTrailingRadius: CGFloat = 0, topTrailingRadius: CGFloat = 0,
         style: RoundedCornerStyle = .continuous) {
        (self.topLeadingRadius, self.bottomLeadingRadius) = (topLeadingRadius, bottomLeadingRadius)
        (self.bottomTrailingRadius, self.topTrailingRadius) = (bottomTrailingRadius, topTrailingRadius)
        self.style = style
    }

    func inset(by amount: CGFloat) -> UnevenRoundedRectangle {
        var shape = self
        shape.insetAmount += amount
        return shape
    }

    func path(in whole: CGRect) -> Path {
        let r = whole.insetBy(dx: insetAmount, dy: insetAmount)
        guard r.width > 0, r.height > 0 else { return Path() }
        let most = min(r.width, r.height) / 2
        func corner(_ radius: CGFloat) -> CGFloat { max(0, min(radius - insetAmount, most)) }
        let (tl, tr) = (corner(topLeadingRadius), corner(topTrailingRadius))
        let (bl, br) = (corner(bottomLeadingRadius), corner(bottomTrailingRadius))
        var p = Path()
        p.move(to: CGPoint(x: r.minX + tl, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX - tr, y: r.minY))
        p.addArc(tangent1End: CGPoint(x: r.maxX, y: r.minY), tangent2End: CGPoint(x: r.maxX, y: r.minY + tr), radius: tr)
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY - br))
        p.addArc(tangent1End: CGPoint(x: r.maxX, y: r.maxY), tangent2End: CGPoint(x: r.maxX - br, y: r.maxY), radius: br)
        p.addLine(to: CGPoint(x: r.minX + bl, y: r.maxY))
        p.addArc(tangent1End: CGPoint(x: r.minX, y: r.maxY), tangent2End: CGPoint(x: r.minX, y: r.maxY - bl), radius: bl)
        p.addLine(to: CGPoint(x: r.minX, y: r.minY + tl))
        p.addArc(tangent1End: CGPoint(x: r.minX, y: r.minY), tangent2End: CGPoint(x: r.minX + tl, y: r.minY), radius: tl)
        p.closeSubpath()
        return p
    }
}

/// The first view only: the ones after it are for less room than Cra's fixed-width panes have.
struct ViewThatFits<Content: View>: View {
    private let content: Content
    init(in axes: Axis.Set = [.horizontal, .vertical], @ViewBuilder content: () -> Content) { self.content = content() }
    var body: some View { _VariadicView.Tree(FirstOnly()) { content } }

    private struct FirstOnly: _VariadicView_MultiViewRoot {
        @ViewBuilder func body(children: _VariadicView.Children) -> some View { if let first = children.first { first } }
    }
}

/// Views left to right, onto a new line when the next doesn't fit. macOS 13's Layout does it in one pass; here each view's place
/// comes from alignment guides. SwiftUI asks for those as often and in what order it likes, so each answer is worked out anew from
/// the sizes: added up from one call to the next, the Settings card of preset icons came out a row too tall.
struct WrappingRows<Content: View>: View {
    var spacing: CGFloat = 6
    var lineSpacing: CGFloat = 6
    @ViewBuilder var content: Content

    var body: some View { _VariadicView.Tree(Root(spacing: spacing, lineSpacing: lineSpacing)) { content } }

    private struct Root: _VariadicView_UnaryViewRoot {
        let spacing: CGFloat
        let lineSpacing: CGFloat
        func body(children: _VariadicView.Children) -> some View { Rows(children: children, spacing: spacing, lineSpacing: lineSpacing) }
    }

    private struct Rows: View {
        let children: _VariadicView.Children
        let spacing: CGFloat
        let lineSpacing: CGFloat
        @State private var height: CGFloat = 0

        var body: some View {
            GeometryReader { geometry in rows(width: geometry.size.width) }
                .frame(height: height)
        }

        /// The views' sizes, as their guides have told them.
        private final class Sizes {
            var known: [Int: CGSize] = [:]

            func place(of index: Int, _ size: CGSize, width: CGFloat, spacing: CGFloat, lineSpacing: CGFloat) -> CGPoint {
                known[index] = size
                var at = CGPoint.zero, line: CGFloat = 0
                for i in 0...index {
                    let one = known[i] ?? .zero
                    if at.x > 0, at.x + one.width > width { at = CGPoint(x: 0, y: at.y + line + lineSpacing); line = 0 }
                    if i == index { break }
                    line = max(line, one.height)
                    at.x += one.width + spacing
                }
                return at
            }
        }

        private func rows(width: CGFloat) -> some View {
            let sizes = Sizes()
            func place(_ index: Int, _ d: ViewDimensions) -> CGPoint {
                sizes.place(of: index, CGSize(width: d.width, height: d.height), width: width, spacing: spacing, lineSpacing: lineSpacing)
            }
            return ZStack(alignment: .topLeading) {
                ForEach(Array(children.enumerated()), id: \.element.id) { index, child in
                    child
                        .alignmentGuide(.leading) { -place(index, $0).x }
                        .alignmentGuide(.top) { -place(index, $0).y }
                }
            }
            .background(GeometryReader { g in Color.clear.preference(key: RowsHeight.self, value: g.size.height) })
            .onPreferenceChange(RowsHeight.self) { height = $0 }
        }
    }
}

/// macOS 13's Grid, for the two-column lists Cra makes with it: labels in a column of their own, trailing.
struct Grid<Content: View>: View {
    let alignment: Alignment
    let horizontalSpacing: CGFloat?
    let verticalSpacing: CGFloat?
    let content: Content

    init(alignment: Alignment = .center, horizontalSpacing: CGFloat? = nil, verticalSpacing: CGFloat? = nil, @ViewBuilder content: () -> Content) {
        (self.alignment, self.horizontalSpacing, self.verticalSpacing) = (alignment, horizontalSpacing, verticalSpacing)
        self.content = content()
    }

    var body: some View { VStack(alignment: .leading, spacing: verticalSpacing) { content } }
}

struct GridRow<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View { HStack(alignment: .firstTextBaseline, spacing: 12) { content } }
}

extension View {
    func gridColumnAlignment(_ guide: HorizontalAlignment) -> some View {
        frame(width: 150, alignment: guide == .trailing ? .trailing : guide == .leading ? .leading : .center)
    }
}

// MARK: - Keys while a field has the keyboard (macOS 14)

enum KeyPress {
    enum Result { case handled, ignored }
}

private struct KeyPressWatcher: NSViewRepresentable {
    let key: KeyEquivalent
    let action: () -> KeyPress.Result

    final class Watcher: NSView {
        var key: KeyEquivalent = .return
        var action: () -> KeyPress.Result = { .ignored }
        private var monitor: Any?

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = window == nil ? nil : NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard let self, event.window === self.window, event.charactersIgnoringModifiers == String(self.key.character),
                      event.modifierFlags.isDisjoint(with: [.command, .option, .control, .shift]) else { return event }
                return self.action() == .handled ? nil : event
            }
        }

        deinit { if let monitor { NSEvent.removeMonitor(monitor) } }
    }

    func makeNSView(context: Context) -> Watcher { Watcher() }
    func updateNSView(_ view: Watcher, context: Context) { (view.key, view.action) = (key, action) }
}

extension View {
    func onKeyPress(_ key: KeyEquivalent, action: @escaping () -> KeyPress.Result) -> some View {
        background(KeyPressWatcher(key: key, action: action))
    }
}

private struct RowsHeight: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

// MARK: - A picture of a view (macOS 13)

@MainActor
final class ImageRenderer<Content: View> {
    var content: Content
    var scale: CGFloat = 1

    init(content: Content) { self.content = content }

    var nsImage: NSImage? { compatRenderSwiftUIImage(content, scale: scale) }
    var cgImage: CGImage? { nsImage?.cgImage(forProposedRect: nil, context: nil, hints: nil) }
}

// MARK: - The share sheet from a button (macOS 13)

struct ShareLink<Label: View>: View {
    private let item: Any
    private let label: Label
    @State private var anchor = Anchor()

    private final class Anchor { weak var view: NSView? }

    private struct Holder: NSViewRepresentable {
        let anchor: Anchor
        func makeNSView(context: Context) -> NSView { let v = NSView(); anchor.view = v; return v }
        func updateNSView(_ view: NSView, context: Context) { anchor.view = view }
    }

    init(item: URL, message: Text? = nil, @ViewBuilder label: () -> Label) {
        self.item = item
        self.label = label()
    }

    init(item: NSImage, message: Text? = nil, @ViewBuilder label: () -> Label) {
        self.item = item
        self.label = label()
    }

    var body: some View {
        Button {
            guard let view = anchor.view else { return }
            NSSharingServicePicker(items: [item]).show(relativeTo: view.bounds, of: view, preferredEdge: .minY)
        } label: { label }
            .background(Holder(anchor: anchor))
    }
}

// MARK: - Menus and sheets

/// `.menuStyle(.button)`: a push button that opens the menu. For one with a plain button style, see `LabelMenu`.
struct MontereyButtonMenuStyle: MenuStyle {
    func makeBody(configuration: Configuration) -> some View { Menu(configuration).menuStyle(.borderedButton) }
}

/// A menu that is its label alone, drawn as it is written: `Menu` with `.menuStyle(.button)` and a plain button style, from macOS 13
/// on. Before, SwiftUI makes a pop-up button of the label: its picture left of its words, no shape behind it, and as wide as there is
/// room (the Boost editor's title covered the header, whose drag opened the menu). Here pop-up buttons with a clear title lie over
/// the label, as many as cover its height, since each is one line high whatever its room.
struct LabelMenu<Content: View, Label: View>: View {
    @ViewBuilder let content: () -> Content
    @ViewBuilder let label: () -> Label
    private static var line: CGFloat { 16 }

    var body: some View {
        label().overlay(GeometryReader { room in
            VStack(spacing: 0) {
                ForEach(0..<max(1, Int((room.size.height / Self.line).rounded(.up))), id: \.self) { _ in
                    // Clear by its title: SwiftUI passes no click to a view it fades out.
                    Menu(content: content) { Text(verbatim: String(repeating: " ", count: 200)).foregroundColor(.clear) }
                        .menuStyle(.borderlessButton).menuIndicator(.hidden)
                }
            }
            .frame(width: room.size.width, height: room.size.height).clipped()
        })
    }
}

extension MenuStyle where Self == MontereyButtonMenuStyle {
    static var button: MontereyButtonMenuStyle { MontereyButtonMenuStyle() }
}

extension View {
    /// A sheet's own background is the window's on macOS 12; the material goes over it.
    func presentationBackground<S: ShapeStyle>(_ style: S) -> some View { background(style) }
}

// MARK: - Drawing a view to a picture

@MainActor
func compatRenderSwiftUIImage<V: View>(_ view: V, scale: CGFloat = 2) -> NSImage? {
    let host = NSHostingView(rootView: view)
    let size = host.fittingSize
    guard size.width > 0, size.height > 0 else { return nil }
    host.frame = CGRect(origin: .zero, size: size)
    // Attach to an offscreen window so SwiftUI's displayScale and CALayer contentsScale pick up
    // the Retina backing scale instead of rasterizing SF Symbols and shapes at 1x.
    let win = NSWindow(
        contentRect: CGRect(origin: .zero, size: size),
        styleMask: .borderless,
        backing: .buffered,
        defer: false
    )
    win.isReleasedWhenClosed = false
    win.isOpaque = false
    win.backgroundColor = .clear
    win.contentView = host
    host.layoutSubtreeIfNeeded()
    let pxW = max(1, Int((size.width * scale).rounded()))
    let pxH = max(1, Int((size.height * scale).rounded()))
    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: pxW,
        pixelsHigh: pxH,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    ) else { return nil }
    rep.size = size
    host.cacheDisplay(in: host.bounds, to: rep)
    let img = NSImage(size: size)
    img.addRepresentation(rep)
    return img
}
