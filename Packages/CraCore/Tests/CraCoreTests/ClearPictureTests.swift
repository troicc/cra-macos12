import CoreGraphics
import CraCore
import Testing

/// Screenshots of a page that stock CEF leaves clear (docs/macos12.md), over the colour that shows through it on screen.
struct ClearPictureTests {
    private let srgb = CGColorSpace(name: CGColorSpace.sRGB)!

    /// A row of pixels: red, green, blue, alpha.
    private func picture(_ row: [[UInt8]]) throws -> CGImage {
        let width = row.count
        let context = try #require(CGContext(data: nil, width: width, height: 1, bitsPerComponent: 8, bytesPerRow: width * 4,
                                             space: srgb, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        let bytes = try #require(context.data).assumingMemoryBound(to: UInt8.self)
        for (i, byte) in row.flatMap({ $0 }).enumerated() { bytes[i] = byte }
        return try #require(context.makeImage())
    }

    private func pixels(_ image: CGImage) throws -> [[UInt8]] {
        let context = try #require(CGContext(data: nil, width: image.width, height: 1, bitsPerComponent: 8, bytesPerRow: image.width * 4,
                                             space: srgb, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: 1))
        let bytes = try #require(context.data).assumingMemoryBound(to: UInt8.self)
        return (0..<image.width).map { x in (0..<3).map { bytes[x * 4 + $0] } }
    }

    /// Text on a page without a background, then half-clear grey over it: the text stays, the rest takes the colour under it.
    @Test func whatIsClearTakesTheColourUnderIt() throws {
        let page = try picture([[0, 0, 0, 0], [17, 17, 17, 255], [0, 0, 0, 128]])
        let white = try #require(ClearPicture.filled(page, with: "#FFFFFF"))
        let row = try pixels(white)
        #expect(row[0] == [255, 255, 255] && row[1] == [17, 17, 17])
        #expect(row[2].allSatisfy { (126...129).contains($0) }, "half of each: \(row[2])")
        #expect(white.alphaInfo == .noneSkipLast, "a JPEG or a toolbar reading has no alpha to drop")
        let dark = try #require(ClearPicture.filled(page, with: "#0D1117"))
        #expect(try pixels(dark)[0] == [13, 17, 23])
    }

    @Test func aPageWithABackgroundStaysAsItIs() throws {
        let page = try picture([[246, 248, 250, 255], [255, 0, 0, 255]])
        let filled = try #require(ClearPicture.filled(page, with: "#000000"))
        #expect(try pixels(filled) == [[246, 248, 250], [255, 0, 0]])
        #expect(ClearPicture.filled(page, with: "") == nil)
    }
}
