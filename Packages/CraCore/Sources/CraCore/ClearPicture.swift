import CoreGraphics

/// A page's picture on stock CEF (docs/macos12.md), which leaves a tab's first page clear where the page paints no background
/// of its own (chromiumembedded/cef#3891). On screen the colour under the page shows through; a screenshot had nothing there,
/// and came out black once its alpha was dropped: a white page got a black toolbar, and a black card in ⌃Tab.
public enum ClearPicture {
    /// `image` over `hex` ("#RRGGBB"), opaque, in the colours it is in. Nil for no such colour, or an image that can't be drawn.
    public static func filled(_ image: CGImage, with hex: String) -> CGImage? {
        guard let c = HexColor.components(hex), let srgb = CGColorSpace(name: CGColorSpace.sRGB),
              let fill = CGColor(colorSpace: srgb, components: [CGFloat(c.r), CGFloat(c.g), CGFloat(c.b), 1]) else { return nil }
        let space = image.colorSpace.flatMap { $0.model == .rgb ? $0 : nil } ?? srgb
        guard let context = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        let whole = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        context.setFillColor(fill)
        context.fill(whole)
        context.draw(image, in: whole)
        return context.makeImage()
    }
}
