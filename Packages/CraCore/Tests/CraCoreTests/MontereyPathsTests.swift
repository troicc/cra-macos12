import CoreGraphics
import Testing
@testable import CraCore

/// The macOS 12 build's path arithmetic (Monterey/MontereyPaths.swift) fills what macOS 13's does: a point is inside the
/// answer exactly when the two shapes say so.
@Suite struct MontereyPathsTests {
    private static func box(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat = 0) -> CGPath {
        r > 0 ? CGPath(roundedRect: CGRect(x: x, y: y, width: w, height: h), cornerWidth: r, cornerHeight: r, transform: nil)
            : CGPath(rect: CGRect(x: x, y: y, width: w, height: h), transform: nil)
    }
    private static func circle(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat) -> CGPath {
        CGPath(ellipseIn: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r), transform: nil)
    }
    private static let pairs: [(String, CGPath, CGPath)] = [
        ("overlapping circles", circle(10, 10, 6), circle(15, 12, 6)),
        ("one inside the other", box(2, 2, 20, 20, 4), box(5, 5, 10, 10, 2)),
        ("apart", circle(5, 5, 3), circle(18, 18, 3)),
        ("the same shape", box(3, 3, 12, 12, 3), box(3, 3, 12, 12, 3)),
        ("a shared side", box(2, 2, 8, 8), box(10, 2, 8, 8)),
        ("a shared part of a side", box(2, 2, 8, 12), box(6, 6, 10, 8)),
        ("a corner cut off", box(4, 4, 16, 16, 4), box(0, 0, 9, 9)),
        ("a frame and a bar", box(3, 3, 18, 14, 2).copy(strokingWithWidth: 1.5, lineCap: .butt, lineJoin: .miter, miterLimit: 10), box(11, 2, 1.5, 16)),
    ]

    private static func check(_ name: String, _ got: CGPath, _ a: CGPath, _ b: CGPath, _ keep: (Bool, Bool) -> Bool) {
        var wrong = 0
        // Off the shapes' own edges, which lie on round numbers.
        for i in 0..<96 {
            for j in 0..<96 {
                let p = CGPoint(x: Double(i) * 0.2617 + 0.0131, y: Double(j) * 0.2617 + 0.0177)
                // A point on a curve's edge can fall either way within the tolerance.
                let near = [a, b].contains { shape in
                    let ring = shape.copy(strokingWithWidth: 0.02, lineCap: .round, lineJoin: .round, miterLimit: 10)
                    return ring.contains(p)
                }
                if !near, got.contains(p, using: .winding) != keep(a.contains(p, using: .winding), b.contains(p, using: .winding)) { wrong += 1 }
            }
        }
        #expect(wrong == 0, "\(name): \(wrong) points")
    }

    @Test func unions() { for (n, a, b) in Self.pairs { Self.check(n, PathArithmetic.union(a, b), a, b) { $0 || $1 } } }
    @Test func differences() { for (n, a, b) in Self.pairs { Self.check(n, PathArithmetic.difference(a, b), a, b) { $0 && !$1 } } }
    @Test func intersections() { for (n, a, b) in Self.pairs { Self.check(n, PathArithmetic.intersection(a, b), a, b) { $0 && $1 } } }

    @Test func nothingLeftIsAnEmptyPath() {
        #expect(PathArithmetic.difference(Self.box(5, 5, 4, 4), Self.box(0, 0, 20, 20)).isEmpty)
        #expect(PathArithmetic.intersection(Self.circle(5, 5, 2), Self.circle(15, 15, 2)).isEmpty)
    }

    @Test func aSelfCrossingPathCountsByItsRule() {
        let star = CGMutablePath()
        star.addLines(between: (0..<5).map { k in
            let t = Double(k * 2) * 2 * .pi / 5
            return CGPoint(x: 12 + 8 * sin(t), y: 12 + 8 * cos(t))
        })
        star.closeSubpath()
        let far = Self.box(40, 40, 1, 1)
        #expect(PathArithmetic.union(star, far).contains(CGPoint(x: 12, y: 12)))
        #expect(!PathArithmetic.union(star, far, using: .evenOdd).contains(CGPoint(x: 12, y: 12)))
    }
}
