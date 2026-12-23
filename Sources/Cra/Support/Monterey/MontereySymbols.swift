import AppKit
import ObjectiveC

/// The symbols Cra names that came after macOS 12's SF Symbols 3 drew nothing there: a blank Easels page in the
/// Library, blank space icons, a "New Space" row with no picture. Space icons take Arc's own glyph, from the Ionicons
/// font Cra carries (IoniconSpaceGlyph); everywhere else the nearest symbol Monterey has.
enum MontereySymbols {
    /// Ionicons' glyph for a space icon whose symbol this macOS lacks. Arc draws its Icon tab from the same font.
    static let ionicons: [String: String] = [
        "apple.terminal.fill": "\u{f565}", "basket.fill": "\u{f166}", "dumbbell.fill": "\u{f15d}", "baseball.fill": "\u{f163}",
        "medal.fill": "\u{f3f4}", "trophy.fill": "\u{f59b}", "flask.fill": "\u{f2e9}", "figure.run": "\u{f5b6}",
        "cat.fill": "\u{f448}", "dog.fill": "\u{f448}", "birthday.cake": "\u{f46f}",
    ]

    static let nearest: [String: String] = [
        "pencil.and.scribble": "scribble.variable",
        "box.truck": "car", "radicand.squareroot": "x.squareroot",
        "rectangle.portrait.on.rectangle.portrait.angled": "rectangle.portrait.on.rectangle.portrait",
        "photo.badge.plus": "photo.on.rectangle.angled",
        "chart.line.downtrend.xyaxis": "chart.line.uptrend.xyaxis",
        "birthday.cake": "gift", "birthday.cake.fill": "gift.fill",
        "apple.terminal.fill": "terminal.fill", "basket.fill": "bag.fill", "baseball.fill": "sportscourt.fill",
        "dumbbell.fill": "sportscourt.fill", "figure.run": "figure.walk", "medal.fill": "rosette", "trophy.fill": "crown.fill",
        "flask.fill": "testtube.2", "pill.fill": "pills.fill", "cat.fill": "pawprint.fill", "dog.fill": "pawprint.fill",
        "bird.fill": "hare.fill", "fish.fill": "drop.fill", "tree.fill": "leaf.fill", "mountain.2.fill": "triangle.fill",
        "tent.fill": "house.fill",
    ]

    /// Whether macOS itself draws `name`: the icon picker offers only those and the Ionicons ones.
    static func isDrawn(_ name: String) -> Bool {
        if #available(macOS 13.0, *) { return true }
        return systemHas(name) || ionicons[name] != nil
    }

    /// The same without the Ionicons ones, for a picture that is always an SF Symbol: a folder's.
    static func isSystems(_ name: String) -> Bool {
        if #available(macOS 13.0, *) { return true }
        return systemHas(name)
    }

    /// `name`, or the nearest symbol this macOS has, for SwiftUI's `Image(systemName:)`.
    static func name(_ name: String) -> String {
        if #available(macOS 13.0, *) { return name }
        return systemHas(name) ? name : nearest[name] ?? name
    }

    nonisolated(unsafe) private static var known: [String: Bool] = [:]
    private static let lock = NSLock()

    private static func systemHas(_ name: String) -> Bool {
        lock.lock(); defer { lock.unlock() }
        if let k = known[name] { return k }
        let has = original?(NSImage.self, selector, name as NSString, nil) != nil
        known[name] = has
        return has
    }

    private typealias Make = @convention(c) (AnyObject, Selector, NSString, NSString?) -> NSImage?
    private static let selector = NSSelectorFromString("imageWithSystemSymbolName:accessibilityDescription:")
    nonisolated(unsafe) private static var original: Make?

    /// AppKit asks NSImage by name in a hundred places: the class answers with the nearest symbol where it had none.
    static func install() {
        if #available(macOS 13.0, *) { return }
        guard original == nil, let method = class_getClassMethod(NSImage.self, selector) else { return }
        let make = unsafeBitCast(method_getImplementation(method), to: Make.self)
        original = make
        let block: @convention(block) (AnyObject, NSString, NSString?) -> NSImage? = { cls, name, description in
            if let image = make(cls, selector, name, description) { return image }
            guard let stand = nearest[name as String] else { return nil }
            return make(cls, selector, stand as NSString, description)
        }
        method_setImplementation(method, imp_implementationWithBlock(block))
    }
}
