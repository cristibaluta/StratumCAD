//
//  Snap.swift
//  StratumCAD
//
//  Snap points of a single shape (step 6.4): ends, middle, center, and the points that depend on the
//  point the user is drawing from (perpendicular foot, tangent points).
//

import Foundation

extension CAD.Primitive {
    /// The two ends of a line, an arc or an open spline, and the position of a point. A circle and a
    /// closed spline have no ends. `isStart` tells the first end from the last.
    public var endpoints: [(point: SIMD2<Double>, isStart: Bool)] {
        switch self {
        case let .point(p):
            return [(p, true)]
        case let .line(s, e):
            return [(s, true), (e, false)]
        case .arc:
            return [(point(at: 0), true), (point(at: 1), false)]
        case let .spline(s):
            guard !s.isClosed else {
                return []
            }
            return [(point(at: 0), true), (point(at: 1), false)]
        case .circle:
            return []
        }
    }

    /// The middle of a line or arc (by length, by angle for an arc) and of a spline (halfway along its
    /// parameter, like `#n.mid`). Circles and points have none.
    public var midpoint: SIMD2<Double>? {
        switch self {
        case .line, .arc, .spline:
            return point(at: 0.5)
        case .point, .circle:
            return nil
        }
    }

    /// The center of a circle or arc.
    public var center: SIMD2<Double>? {
        switch self {
        case let .circle(c, _):
            return c
        case let .arc(c, _, _, _):
            return c
        default:
            return nil
        }
    }

    /// The points of the shape where a line from `origin` meets it at a right angle: the foot of the
    /// perpendicular on a line (only when it falls on the segment), and the points of a circle or arc on
    /// the line through its center and `origin`. Splines and points have none.
    public func perpendicularPoints(from origin: SIMD2<Double>) -> [SIMD2<Double>] {
        switch self {
        case let .line(s, e):
            let d = e - s
            let len2 = d.lengthSquared
            guard len2 > 0 else {
                return []
            }
            let t = (origin - s).dot(d) / len2
            guard t >= 0, t <= 1 else {
                return []
            }
            return [s + d * t]
        case let .circle(c, r):
            guard let n = (origin - c).normalized else {
                return []
            }
            return [c + n * r, c - n * r]
        case let .arc(c, r, _, _):
            guard let n = (origin - c).normalized else {
                return []
            }
            return [c + n * r, c - n * r].filter { containsAngle(of: $0, aroundArcCenter: c) }
        case .point, .spline:
            return []
        }
    }

    /// The points of a circle or arc where a line from `origin` touches it without crossing: none when
    /// `origin` is inside, one when it is on the curve, two otherwise. Lines, splines and points have none.
    public func tangentPoints(from origin: SIMD2<Double>) -> [SIMD2<Double>] {
        let c: SIMD2<Double>
        let r: Double
        switch self {
        case let .circle(center, radius):
            c = center
            r = radius
        case let .arc(center, radius, _, _):
            c = center
            r = radius
        default:
            return []
        }
        let d = origin.distance(to: c)
        guard d > 0, r > 0 else {
            return []
        }
        var found: [SIMD2<Double>] = []
        if abs(d - r) <= r * 1e-12 {
            found = [origin]
        } else if d > r {
            let base = (origin - c).angle
            let spread = acos(r / d)
            found = [c + SIMD2<Double>.polar(radius: r, angle: base + spread),
                     c + SIMD2<Double>.polar(radius: r, angle: base - spread)]
        }
        if case .arc = self {
            return found.filter { containsAngle(of: $0, aroundArcCenter: c) }
        }
        return found
    }

    /// Whether the direction from the center of this arc to `p` lies within the arc (a little beyond its ends is accepted).
    private func containsAngle(of p: SIMD2<Double>, aroundArcCenter c: SIMD2<Double>) -> Bool {
        guard case let .arc(_, _, startAngle, sweep) = self else {
            return true
        }
        let low = sweep >= 0 ? startAngle : startAngle + sweep
        let span = abs(sweep)
        let slack = 1e-9
        let rel = CAD.ccwSweep(from: low, to: (p - c).angle)
        return rel <= span + slack || rel >= 2 * Double.pi - slack
    }
}
