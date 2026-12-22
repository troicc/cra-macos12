import AppKit
import SwiftUI
import Perception

enum CompatScrollIndicatorVisibility {
    case automatic
    case visible
    case hidden
    case never
}

extension View {
    @ViewBuilder
    func compatScrollIndicators(_ visibility: CompatScrollIndicatorVisibility) -> some View {
        if #available(macOS 13.0, *) {
            switch visibility {
            case .automatic: self.scrollIndicators(.automatic)
            case .visible: self.scrollIndicators(.visible)
            case .hidden: self.scrollIndicators(.hidden)
            case .never: self.scrollIndicators(.never)
            }
        } else {
            self
        }
    }

    @ViewBuilder
    func compatFontWeight(_ weight: Font.Weight?) -> some View {
        if #available(macOS 13.0, *) {
            self.fontWeight(weight)
        } else {
            self
        }
    }

    @ViewBuilder
    func compatMenuButtonStyle() -> some View {
        if #available(macOS 13.0, *) {
            self.menuStyle(.button)
        } else {
            self.menuStyle(.borderlessButton)
        }
    }

    @ViewBuilder
    func compatPresentationBackgroundRegularMaterial() -> some View {
        if #available(macOS 13.3, *) {
            self.presentationBackground(.regularMaterial)
        } else {
            self.background(.regularMaterial)
        }
    }

    @ViewBuilder
    func compatOnGeometryChange<T: Equatable>(
        for type: T.Type,
        of transform: @escaping (GeometryProxy) -> T,
        action: @escaping (T) -> Void
    ) -> some View {
        if #available(macOS 13.0, *) {
            self.onGeometryChange(for: type, of: transform, action: action)
        } else {
            self.background(
                GeometryReader { proxy in WithPerceptionTracking {
                    let value = transform(proxy)
                    Color.clear
                        .onAppear { action(value) }
                        .onChange(of: value) { newValue in action(newValue) }
                } }
            )
        }
    }
}

struct CompatURLDropModifier: ViewModifier {
    let onDrop: (URL) -> Void

    func body(content: Content) -> some View { WithPerceptionTracking {
        if #available(macOS 13.0, *) {
            content.dropDestination(for: URL.self) { urls, _ in
                guard let url = urls.first else { return false }
                onDrop(url)
                return true
            }
        } else {
            content
        }
    } }
}

extension CGRect {
    /// Like `insetBy(dx:dy:)` but clamps size to >= 0 instead of returning `CGRect.null` (+inf),
    /// which triggers an `NSView setFrameOrigin:` `isfinite(newOrigin.x)` assertion on macOS 12.
    func safeInsetBy(dx: CGFloat, dy: CGFloat) -> CGRect {
        let w = width - 2 * dx
        let h = height - 2 * dy
        if w <= 0 || h <= 0 {
            return CGRect(x: origin.x + min(dx, width / 2), y: origin.y + min(dy, height / 2),
                          width: max(0, w), height: max(0, h))
        }
        return insetBy(dx: dx, dy: dy)
    }
}

extension NSView {
    /// macOS 12-compatible wrapper around macOS 14+ `NSView.clipsToBounds`.
    var compatClipsToBounds: Bool {
        get {
            if #available(macOS 14.0, *) {
                return clipsToBounds
            }
            return layer?.masksToBounds ?? false
        }
        set {
            if #available(macOS 14.0, *) {
                clipsToBounds = newValue
            } else {
                wantsLayer = true
                layer?.masksToBounds = newValue
            }
        }
    }
}

/// macOS 12-compatible SwiftUI-to-NSImage renderer (uses `ImageRenderer` on macOS 13+).
@MainActor
func compatRenderSwiftUIImage<V: View>(_ view: V, scale: CGFloat = 2) -> NSImage? {
    if #available(macOS 13.0, *) {
        let r = ImageRenderer(content: view)
        r.scale = scale
        return r.nsImage
    }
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
