import CoreGraphics
import Foundation

// macOS 13's path arithmetic (CGPath.union, subtracting, intersection), for the macOS 12 build: Cra's icons cut one shape
// out of another with it. The app has the same file (Support/Monterey/MontereyPaths.swift is a link to this one).
//
// Both paths become polygons, close enough to their curves (0.003 pt) that no screen shows the difference. Every edge is
// split where it meets another, and stays only if the answer differs between its two sides, turned so that the inside is
// on its left. The edges left over join up into the outline. Made for icons: a few hundred edges, drawn once.

extension CGPath {
    func union(_ other: CGPath, using rule: CGPathFillRule = .winding) -> CGPath {
        PathArithmetic.combine(self, other, rule) { $0 || $1 }
    }

    func subtracting(_ other: CGPath, using rule: CGPathFillRule = .winding) -> CGPath {
        PathArithmetic.combine(self, other, rule) { $0 && !$1 }
    }

    func intersection(_ other: CGPath, using rule: CGPathFillRule = .winding) -> CGPath {
        PathArithmetic.combine(self, other, rule) { $0 && $1 }
    }
}

enum PathArithmetic {
    /// How far a polygon may stray from the curve it stands for.
    private static let tolerance: CGFloat = 0.003
    /// Every point sits on this grid, so points that meet are the same point.
    private static let grid: CGFloat = 4096
    /// How far beside an edge its two sides are looked at: past what the grid moves it, short of any detail.
    private static let beside: CGFloat = 0.0015

    private struct Edge {
        var a: CGPoint
        var b: CGPoint
        var left: CGFloat { min(a.x, b.x) }
        var right: CGFloat { max(a.x, b.x) }
        var bottom: CGFloat { min(a.y, b.y) }
        var top: CGFloat { max(a.y, b.y) }
    }

    private struct Key: Hashable {
        let x: Int
        let y: Int
        init(_ p: CGPoint) { x = Int((p.x * grid).rounded()); y = Int((p.y * grid).rounded()) }
    }

    private struct EdgeKey: Hashable {
        let a: Key
        let b: Key
    }

    private static func snap(_ p: CGPoint) -> CGPoint { CGPoint(x: (p.x * grid).rounded() / grid, y: (p.y * grid).rounded() / grid) }

    static func combine(_ first: CGPath, _ second: CGPath, _ rule: CGPathFillRule, keep: (Bool, Bool) -> Bool) -> CGPath {
        let a = edges(of: first), b = edges(of: second)
        let pieces = split(a + b)
        var kept: [Edge] = []
        var seen = Set<EdgeKey>()
        for e in pieces {
            let dx = e.b.x - e.a.x, dy = e.b.y - e.a.y
            let length = (dx * dx + dy * dy).squareRoot()
            guard length > 0 else { continue }
            let mid = CGPoint(x: (e.a.x + e.b.x) / 2, y: (e.a.y + e.b.y) / 2)
            let nx = -dy / length * beside, ny = dx / length * beside
            func answer(_ p: CGPoint) -> Bool { keep(contains(a, p, rule), contains(b, p, rule)) }
            let onLeft = answer(CGPoint(x: mid.x + nx, y: mid.y + ny))
            let onRight = answer(CGPoint(x: mid.x - nx, y: mid.y - ny))
            guard onLeft != onRight else { continue }
            let turned = onLeft ? e : Edge(a: e.b, b: e.a)
            if seen.insert(EdgeKey(a: Key(turned.a), b: Key(turned.b))).inserted { kept.append(turned) }
        }
        return outline(kept)
    }

    // MARK: Curves to edges

    private static func edges(of path: CGPath) -> [Edge] {
        var out: [Edge] = []
        var start = CGPoint.zero, at = CGPoint.zero
        func line(to p: CGPoint) {
            let e = Edge(a: snap(at), b: snap(p))
            if e.a != e.b { out.append(e) }
            at = p
        }
        func steps(_ bend: CGFloat) -> Int { max(1, min(256, Int((bend / (8 * tolerance)).squareRoot().rounded(.up)))) }
        path.applyWithBlock { element in
            let p = element.pointee.points
            switch element.pointee.type {
            case .moveToPoint:
                if at != start { line(to: start) }
                start = p[0]
                at = p[0]
            case .addLineToPoint:
                line(to: p[0])
            case .addQuadCurveToPoint:
                let (p0, p1, p2) = (at, p[0], p[1])
                let n = steps(2 * hypot(p0.x - 2 * p1.x + p2.x, p0.y - 2 * p1.y + p2.y))
                for i in 1...n {
                    let t = CGFloat(i) / CGFloat(n), u = 1 - t
                    line(to: CGPoint(x: u * u * p0.x + 2 * u * t * p1.x + t * t * p2.x, y: u * u * p0.y + 2 * u * t * p1.y + t * t * p2.y))
                }
            case .addCurveToPoint:
                let (p0, p1, p2, p3) = (at, p[0], p[1], p[2])
                let bend = max(hypot(p0.x - 2 * p1.x + p2.x, p0.y - 2 * p1.y + p2.y), hypot(p1.x - 2 * p2.x + p3.x, p1.y - 2 * p2.y + p3.y))
                let n = steps(6 * bend)
                for i in 1...n {
                    let t = CGFloat(i) / CGFloat(n), u = 1 - t
                    let (c0, c1, c2, c3) = (u * u * u, 3 * u * u * t, 3 * u * t * t, t * t * t)
                    line(to: CGPoint(x: c0 * p0.x + c1 * p1.x + c2 * p2.x + c3 * p3.x, y: c0 * p0.y + c1 * p1.y + c2 * p2.y + c3 * p3.y))
                }
            case .closeSubpath:
                if at != start { line(to: start) }
                at = start
            @unknown default: break
            }
        }
        if at != start { line(to: start) }
        return out
    }

    // MARK: Splitting where edges meet

    private static func split(_ edges: [Edge]) -> [Edge] {
        let order = edges.indices.sorted { edges[$0].left < edges[$1].left }
        var cuts = [[(t: CGFloat, p: CGPoint)]](repeating: [], count: edges.count)
        /// Where along `e` the point is, if it is on it.
        func place(_ p: CGPoint, on e: Edge) -> CGFloat? {
            let dx = e.b.x - e.a.x, dy = e.b.y - e.a.y, l2 = dx * dx + dy * dy
            let t = ((p.x - e.a.x) * dx + (p.y - e.a.y) * dy) / l2
            guard t > 0, t < 1 else { return nil }
            let off = hypot(e.a.x + t * dx - p.x, e.a.y + t * dy - p.y)
            return off <= 1.5 / grid ? t : nil
        }
        for (i, m) in order.enumerated() {
            let e = edges[m]
            for n in order[(i + 1)...] {
                let f = edges[n]
                if f.left > e.right { break }
                if f.bottom > e.top || f.top < e.bottom { continue }
                // Ends that touch the other edge, parallel ones that overlap included.
                for p in [f.a, f.b] { if let t = place(p, on: e) { cuts[m].append((t, p)) } }
                for p in [e.a, e.b] { if let t = place(p, on: f) { cuts[n].append((t, p)) } }
                let r = CGPoint(x: e.b.x - e.a.x, y: e.b.y - e.a.y), s = CGPoint(x: f.b.x - f.a.x, y: f.b.y - f.a.y)
                let cross = r.x * s.y - r.y * s.x
                guard abs(cross) > 1e-12 else { continue }
                let q = CGPoint(x: f.a.x - e.a.x, y: f.a.y - e.a.y)
                let t = (q.x * s.y - q.y * s.x) / cross, u = (q.x * r.y - q.y * r.x) / cross
                guard t > 0, t < 1, u > 0, u < 1 else { continue }
                let p = snap(CGPoint(x: e.a.x + t * r.x, y: e.a.y + t * r.y))
                cuts[m].append((t, p))
                cuts[n].append((u, p))
            }
        }
        var out: [Edge] = []
        out.reserveCapacity(edges.count * 2)
        for (i, e) in edges.enumerated() {
            var from = e.a
            for c in cuts[i].sorted(by: { $0.t < $1.t }) where c.p != from {
                out.append(Edge(a: from, b: c.p))
                from = c.p
            }
            if from != e.b { out.append(Edge(a: from, b: e.b)) }
        }
        return out
    }

    // MARK: Inside or out

    private static func contains(_ edges: [Edge], _ p: CGPoint, _ rule: CGPathFillRule) -> Bool {
        var winding = 0
        for e in edges where (e.a.y <= p.y) != (e.b.y <= p.y) {
            let x = e.a.x + (p.y - e.a.y) / (e.b.y - e.a.y) * (e.b.x - e.a.x)
            if x > p.x { winding += e.b.y > e.a.y ? 1 : -1 }
        }
        return rule == .evenOdd ? winding & 1 != 0 : winding != 0
    }

    // MARK: Edges back to an outline

    private static func outline(_ edges: [Edge]) -> CGPath {
        var from: [Key: [Int]] = [:]
        for (i, e) in edges.enumerated() { from[Key(e.a), default: []].append(i) }
        var used = [Bool](repeating: false, count: edges.count)
        let out = CGMutablePath()
        for first in edges.indices where !used[first] {
            var loop = [edges[first].a]
            var i = first
            while true {
                used[i] = true
                let e = edges[i]
                if Key(e.b) == Key(edges[first].a) { break }
                loop.append(e.b)
                // Where outlines touch at a point, the sharpest left turn keeps each one simple.
                let next = (from[Key(e.b)] ?? []).filter { !used[$0] }.max { turn(e, edges[$0]) < turn(e, edges[$1]) }
                guard let next = next ?? nearest(to: e.b, edges, used) else { break }
                i = next
            }
            guard loop.count > 2 else { continue }
            out.addLines(between: loop)
            out.closeSubpath()
        }
        return out
    }

    private static func turn(_ e: Edge, _ f: Edge) -> CGFloat {
        let r = CGPoint(x: e.b.x - e.a.x, y: e.b.y - e.a.y), s = CGPoint(x: f.b.x - f.a.x, y: f.b.y - f.a.y)
        return atan2(r.x * s.y - r.y * s.x, r.x * s.x + r.y * s.y)
    }

    /// An edge too short to tell its sides apart can go missing: its neighbour starts a hair away.
    private static func nearest(to p: CGPoint, _ edges: [Edge], _ used: [Bool]) -> Int? {
        var best: (index: Int, distance: CGFloat)?
        for (i, e) in edges.enumerated() where !used[i] {
            let d = hypot(e.a.x - p.x, e.a.y - p.y)
            if d < 0.01, d < best?.distance ?? .infinity { best = (i, d) }
        }
        return best?.index
    }
}
