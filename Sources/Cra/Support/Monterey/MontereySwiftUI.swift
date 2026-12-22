import AppKit
import SwiftUI

// SwiftUI names from macOS 13 and 14 that upstream's code uses, for the macOS 12 build. A type or member of this module
// wins over the SDK's of the same name, so the code that calls them stays as upstream wrote it.

// MARK: - onChange with the old and the new value (macOS 14)

private struct OnChangeOfBoth<Value: Equatable>: ViewModifier {
    let value: Value
    let initial: Bool
    let action: (Value, Value) -> Void

    func body(content: Content) -> some View {
        content
            .onAppear { if initial { action(value, value) } }
            // The capture list holds the value this body was made with: the old one when the change comes.
            .onChange(of: value, perform: { [value] new in action(value, new) })
    }
}

extension View {
    func onChange<V: Equatable>(of value: V, initial: Bool = false, _ action: @escaping (_ old: V, _ new: V) -> Void) -> some View {
        modifier(OnChangeOfBoth(value: value, initial: initial, action: action))
    }

    func onChange<V: Equatable>(of value: V, initial: Bool = false, _ action: @escaping () -> Void) -> some View {
        modifier(OnChangeOfBoth(value: value, initial: initial, action: { _, _ in action() }))
    }

    /// macOS 14 flashes the scroll bars; here they are as the system draws them.
    func scrollIndicatorsFlash(onAppear: Bool) -> some View { self }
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

struct UnevenRoundedRectangle: Shape {
    var topLeadingRadius: CGFloat = 0
    var bottomLeadingRadius: CGFloat = 0
    var bottomTrailingRadius: CGFloat = 0
    var topTrailingRadius: CGFloat = 0
    var style: RoundedCornerStyle = .continuous

    func path(in r: CGRect) -> Path {
        let most = min(r.width, r.height) / 2
        let (tl, tr) = (min(topLeadingRadius, most), min(topTrailingRadius, most))
        let (bl, br) = (min(bottomLeadingRadius, most), min(bottomTrailingRadius, most))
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

/// Views left to right, onto a new line when the next doesn't fit. macOS 13's Layout does it in one pass; here each
/// view's place comes from alignment guides, which SwiftUI asks for in order.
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

        private func rows(width: CGFloat) -> some View {
            var x: CGFloat = 0
            var y: CGFloat = 0
            var line: CGFloat = 0
            let last = children.last?.id
            return ZStack(alignment: .topLeading) {
                ForEach(children) { child in
                    child
                        .alignmentGuide(.leading) { d in
                            if x > 0, x + d.width > width { x = 0; y += line + lineSpacing; line = 0 }
                            let at = x
                            line = max(line, d.height)
                            x = child.id == last ? 0 : x + d.width + spacing
                            return -at
                        }
                        .alignmentGuide(.top) { _ in
                            let at = y
                            if child.id == last { y = 0; line = 0 }
                            return -at
                        }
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

/// `.menuStyle(.button)`: with a plain button style and no indicator, the label alone opens the menu.
struct MontereyButtonMenuStyle: MenuStyle {
    func makeBody(configuration: Configuration) -> some View { Menu(configuration).menuStyle(.borderlessButton) }
}

extension MenuStyle where Self == MontereyButtonMenuStyle {
    static var button: MontereyButtonMenuStyle { MontereyButtonMenuStyle() }
}

extension View {
    /// A sheet's own background is the window's on macOS 12; the material goes over it.
    func presentationBackground<S: ShapeStyle>(_ style: S) -> some View { background(style) }
}
