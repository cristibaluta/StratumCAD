//
//  Intersection.swift
//  StratumCAD
//
//  Created by Cristian Baluta on 19.12.2026.
//

import Foundation

extension CAD {
    /// A place where two curves meet.
    public struct Intersection: Sendable, Equatable {
        public var point: SIMD2<Double>
        /// Parameter on the first curve, in the sense of `Primitive.point(at:)`.
        public var parameterA: Double
        /// Parameter on the second curve.
        public var parameterB: Double
        /// True when the curves touch without crossing (a line that just grazes a circle, two circles
        /// that touch from outside or inside). A tangent hit is a single point, never two close ones.
        public var isTangent: Bool

        public init(point: SIMD2<Double>, parameterA: Double, parameterB: Double, isTangent: Bool) {
            self.point = point
            self.parameterA = parameterA
            self.parameterB = parameterB
            self.isTangent = isTangent
        }
    }

    /// A stretch that two curves share: collinear lines that lie over each other, arcs on the same circle.
    /// `start` to `end` runs along the shared stretch (counter-clockwise on a shared circle). When the whole
    /// circle is shared, `start` and `end` are the same point and both parameter ranges run from 0 to 1.
    public struct Overlap: Sendable, Equatable {
        public var start: SIMD2<Double>
        public var end: SIMD2<Double>
        public var startParameterA: Double
        public var endParameterA: Double
        public var startParameterB: Double
        public var endParameterB: Double

        public init(start: SIMD2<Double>,
                    end: SIMD2<Double>,
                    startParameterA: Double,
                    endParameterA: Double,
                    startParameterB: Double,
                    endParameterB: Double) {
            self.start = start
            self.end = end
            self.startParameterA = startParameterA
            self.endParameterA = endParameterA
            self.startParameterB = startParameterB
            self.endParameterB = endParameterB
        }
    }

    /// Everything two curves have in common: single points, and shared stretches.
    public struct IntersectionSet: Sendable, Equatable {
        /// Sorted by `parameterA`. Points that lie inside a shared stretch are not listed again.
        public var points: [Intersection]
        public var overlaps: [Overlap]

        public init(points: [Intersection] = [], overlaps: [Overlap] = []) {
            self.points = points
            self.overlaps = overlaps
        }

        public var isEmpty: Bool {
            points.isEmpty && overlaps.isEmpty
        }

        /// The same result seen from the other curve: the roles of A and B are exchanged.
        func swapped() -> IntersectionSet {
            IntersectionSet(
                points: points.map {
                    Intersection(point: $0.point,
                                 parameterA: $0.parameterB,
                                 parameterB: $0.parameterA,
                                 isTangent: $0.isTangent)
                }.sorted { $0.parameterA < $1.parameterA },
                overlaps: overlaps.map {
                    Overlap(start: $0.start,
                            end: $0.end,
                            startParameterA: $0.startParameterB,
                            endParameterA: $0.endParameterB,
                            startParameterB: $0.startParameterA,
                            endParameterB: $0.endParameterA)
                })
        }
    }
}

extension CAD.Primitive {
    /// Where this curve meets `other`.
    ///
    /// Covers points, lines, circles and arcs in every combination. Lines and arcs are segments, so a
    /// hit must lie within them; a hit within `tolerances.join` of an end counts and is moved onto the
    /// end. Curves that touch without crossing give one tangent hit (the distance between them, or the
    /// gap between the radii, is within `tolerances.join`), and curves that run over each other give an
    /// `Overlap`. Parameters follow `point(at:)`.
    ///
    /// Returns nil when a spline is involved with anything but a point: splines are not covered yet.
    public func intersections(with other: CAD.Primitive,
                              tolerances: CAD.Tolerances = .standard) -> CAD.IntersectionSet? {
        if case let .point(p) = self {
            return CurveIntersector.point(p, on: other, tolerances)
        }
        if case let .point(p) = other {
            return CurveIntersector.point(p, on: self, tolerances).swapped()
        }
        if case .spline = self {
            return nil
        }
        if case .spline = other {
            return nil
        }

        if case let .line(s1, e1) = self {
            if case let .line(s2, e2) = other {
                return CurveIntersector.lineLine(s1, e1, s2, e2, tolerances)
            }
            if let circular = Circular(other) {
                return CurveIntersector.lineCircular(s1, e1, circular, tolerances)
            }
            return nil
        }

        if let a = Circular(self) {
            if case let .line(s, e) = other {
                return CurveIntersector.lineCircular(s, e, a, tolerances).swapped()
            }
            if let b = Circular(other) {
                return CurveIntersector.circularCircular(a, b, tolerances)
            }
        }
        return nil
    }
}

/// A circle, or an arc seen as the part of its circle that it covers.
struct Circular {
    var center: SIMD2<Double>
    var radius: Double
    /// Where the covered part starts, counter-clockwise, and how far it goes (at most a full turn).
    var low: Double
    var span: Double
    var isFull: Bool
    /// True for an arc that turns clockwise, whose parameter 0 is the end of the covered part.
    var isReversed: Bool

    init?(_ primitive: CAD.Primitive) {
        switch primitive {
        case let .circle(c, r):
            center = c
            radius = r
            low = 0
            span = 2 * Double.pi
            isFull = true
            isReversed = false
        case let .arc(c, r, startAngle, sweep):
            center = c
            radius = r
            low = sweep >= 0 ? startAngle : startAngle + sweep
            span = Swift.min(abs(sweep), 2 * Double.pi)
            isFull = false
            isReversed = sweep < 0
        default:
            return nil
        }
    }

    /// The parameter (as in `Primitive.point(at:)`) of the point of the circle in the direction of `p`,
    /// or nil when that direction is outside the covered part. An angle within `tolerance` (a length)
    /// of either end of an arc counts as that end.
    func parameter(of p: SIMD2<Double>, tolerance: Double) -> Double? {
        let theta = (p - center).angle
        if isFull {
            return CAD.normalizedAngle(theta) / (2 * Double.pi)
        }
        let slack = tolerance / radius
        var relative = CAD.ccwSweep(from: low, to: theta)
        if relative > 2 * Double.pi - slack {
            relative = 0
        }
        guard relative <= span + slack else {
            return nil
        }
        let fraction = span > 0 ? Swift.min(relative, span) / span : 0
        return isReversed ? 1 - fraction : fraction
    }
}

enum CurveIntersector {
    /// A point is on a curve when it is within the join tolerance of it. The point is curve A.
    static func point(_ p: SIMD2<Double>,
                      on curve: CAD.Primitive,
                      _ tolerances: CAD.Tolerances) -> CAD.IntersectionSet {
        let nearest = curve.nearest(to: p)
        guard nearest.distance <= tolerances.join else {
            return CAD.IntersectionSet()
        }
        let hit = CAD.Intersection(point: p, parameterA: 0, parameterB: nearest.parameter, isTangent: false)
        return CAD.IntersectionSet(points: [hit])
    }

    // MARK: Line and line

    static func lineLine(_ s1: SIMD2<Double>,
                         _ e1: SIMD2<Double>,
                         _ s2: SIMD2<Double>,
                         _ e2: SIMD2<Double>,
                         _ tolerances: CAD.Tolerances) -> CAD.IntersectionSet {
        var result = CAD.IntersectionSet()
        let d1 = e1 - s1
        let d2 = e2 - s2
        let len1 = d1.length
        let len2 = d2.length
        guard len1 > 0, len2 > 0 else {
            return result
        }
        let offset = s2 - s1
        let denominator = d1.cross(d2)

        // Parallel: no crossing, but the lines may lie over each other.
        if abs(denominator) / (len1 * len2) <= tolerances.angle {
            guard abs(offset.cross(d1)) / len1 <= tolerances.join else {
                return result
            }
            let ta = offset.dot(d1) / (len1 * len1)
            let tb = (e2 - s1).dot(d1) / (len1 * len1)
            let low = Swift.max(0, Swift.min(ta, tb))
            let high = Swift.min(1, Swift.max(ta, tb))
            let slack = tolerances.join / len1
            if high - low > slack {
                let start = s1 + d1 * low
                let end = s1 + d1 * high
                result.overlaps.append(CAD.Overlap(start: start,
                                                   end: end,
                                                   startParameterA: low,
                                                   endParameterA: high,
                                                   startParameterB: fraction(of: start, from: s2, along: d2),
                                                   endParameterB: fraction(of: end, from: s2, along: d2)))
            } else if high - low >= -slack {
                let t = Swift.min(Swift.max((low + high) / 2, 0), 1)
                let p = s1 + d1 * t
                result.points.append(CAD.Intersection(point: p,
                                                      parameterA: t,
                                                      parameterB: fraction(of: p, from: s2, along: d2),
                                                      isTangent: false))
            }
            return result
        }

        let t = offset.cross(d2) / denominator
        let u = offset.cross(d1) / denominator
        let slackT = tolerances.join / len1
        let slackU = tolerances.join / len2
        guard t >= -slackT, t <= 1 + slackT, u >= -slackU, u <= 1 + slackU else {
            return result
        }
        let tc = Swift.min(Swift.max(t, 0), 1)
        let uc = Swift.min(Swift.max(u, 0), 1)
        result.points.append(CAD.Intersection(point: s1 + d1 * tc,
                                              parameterA: tc,
                                              parameterB: uc,
                                              isTangent: false))
        return result
    }

    /// Where `p` lies along the segment that starts at `s` and goes by `d`, from 0 to 1.
    private static func fraction(of p: SIMD2<Double>, from s: SIMD2<Double>, along d: SIMD2<Double>) -> Double {
        let t = (p - s).dot(d) / d.lengthSquared
        return Swift.min(Swift.max(t, 0), 1)
    }

    // MARK: Line and circle or arc

    /// The line is curve A, the circle or arc is curve B.
    static func lineCircular(_ s: SIMD2<Double>,
                             _ e: SIMD2<Double>,
                             _ c: Circular,
                             _ tolerances: CAD.Tolerances) -> CAD.IntersectionSet {
        var result = CAD.IntersectionSet()
        let d = e - s
        let len = d.length
        guard len > 0 else {
            return result
        }
        let along = (c.center - s).dot(d) / (len * len)
        let foot = s + d * along
        let h = foot.distance(to: c.center)
        let r = c.radius
        guard h <= r + tolerances.join else {
            return result
        }

        var candidates: [(t: Double, isTangent: Bool)] = []
        if abs(h - r) <= tolerances.join {
            candidates.append((along, true))
        } else {
            let half = (r * r - h * h).squareRoot() / len
            candidates.append((along - half, false))
            candidates.append((along + half, false))
        }

        let slack = tolerances.join / len
        for candidate in candidates {
            guard candidate.t >= -slack, candidate.t <= 1 + slack else {
                continue
            }
            let t = Swift.min(Swift.max(candidate.t, 0), 1)
            let p = s + d * t
            guard let v = c.parameter(of: p, tolerance: tolerances.join) else {
                continue
            }
            result.points.append(CAD.Intersection(point: p,
                                                  parameterA: t,
                                                  parameterB: v,
                                                  isTangent: candidate.isTangent))
        }
        return result
    }

    // MARK: Circle or arc and circle or arc

    static func circularCircular(_ a: Circular,
                                 _ b: Circular,
                                 _ tolerances: CAD.Tolerances) -> CAD.IntersectionSet {
        var result = CAD.IntersectionSet()
        let delta = b.center - a.center
        let d = delta.length
        let r1 = a.radius
        let r2 = b.radius

        // The same center: either the same circle or no meeting at all.
        if d <= tolerances.join {
            guard abs(r1 - r2) <= tolerances.join else {
                return result
            }
            return sharedCircle(a, b, tolerances)
        }

        guard d <= r1 + r2 + tolerances.join, d >= abs(r1 - r2) - tolerances.join else {
            return result
        }

        let n = delta / d
        var candidates: [(point: SIMD2<Double>, isTangent: Bool)] = []
        if abs(d - (r1 + r2)) <= tolerances.join {
            // Touching from outside.
            candidates.append((a.center + n * r1, true))
        } else if abs(d - abs(r1 - r2)) <= tolerances.join {
            // Touching from inside: the touch is on the far side of the larger circle's center.
            let reach = r1 >= r2 ? r1 : -r1
            candidates.append((a.center + n * reach, true))
        } else {
            let x = (r1 * r1 - r2 * r2 + d * d) / (2 * d)
            let h = Swift.max(r1 * r1 - x * x, 0).squareRoot()
            let base = a.center + n * x
            let side = n.perpendicular * h
            candidates.append((base - side, false))
            candidates.append((base + side, false))
        }

        for candidate in candidates {
            guard let pa = a.parameter(of: candidate.point, tolerance: tolerances.join),
                  let pb = b.parameter(of: candidate.point, tolerance: tolerances.join) else {
                continue
            }
            result.points.append(CAD.Intersection(point: candidate.point,
                                                  parameterA: pa,
                                                  parameterB: pb,
                                                  isTangent: candidate.isTangent))
        }
        result.points.sort { $0.parameterA < $1.parameterA }
        return result
    }

    /// Two circles or arcs on the same circle. Their covered parts are compared as angles.
    private static func sharedCircle(_ a: Circular,
                                     _ b: Circular,
                                     _ tolerances: CAD.Tolerances) -> CAD.IntersectionSet {
        var result = CAD.IntersectionSet()
        let fullTurn = 2 * Double.pi

        if a.isFull && b.isFull {
            let p = a.center + SIMD2<Double>.polar(radius: a.radius, angle: 0)
            result.overlaps.append(CAD.Overlap(start: p,
                                               end: p,
                                               startParameterA: 0,
                                               endParameterA: 1,
                                               startParameterB: 0,
                                               endParameterB: 1))
            return result
        }

        // Measure every angle from the start of A. A full circle has no start of its own, so it takes
        // the start of the other curve, which keeps the shared part in one piece.
        let lowA = a.isFull ? b.low : a.low
        let lowB = b.isFull ? a.low : b.low
        let offset = CAD.ccwSweep(from: lowA, to: lowB)
        let slack = tolerances.join / a.radius

        var stretches: [(low: Double, high: Double)] = []
        var touches: [Double] = []
        for shift in [0.0, -fullTurn] {
            let low = Swift.max(0, offset + shift)
            let high = Swift.min(a.span, offset + shift + b.span)
            if high - low > slack {
                stretches.append((low, high))
            } else if high - low >= -slack {
                touches.append(Swift.min(Swift.max((low + high) / 2, 0), a.span))
            }
        }

        // Stretches that meet are one stretch (for example when B is a whole turn).
        stretches.sort { $0.low < $1.low }
        var merged: [(low: Double, high: Double)] = []
        for stretch in stretches {
            if let last = merged.last, stretch.low <= last.high + slack {
                merged[merged.count - 1].high = Swift.max(last.high, stretch.high)
            } else {
                merged.append(stretch)
            }
        }

        func point(at angle: Double) -> SIMD2<Double> {
            a.center + SIMD2<Double>.polar(radius: a.radius, angle: lowA + angle)
        }
        func parameters(at angle: Double) -> (a: Double, b: Double) {
            let p = point(at: angle)
            return (a.parameter(of: p, tolerance: tolerances.join) ?? 0,
                    b.parameter(of: p, tolerance: tolerances.join) ?? 0)
        }

        for stretch in merged {
            let first = parameters(at: stretch.low)
            let last = parameters(at: stretch.high)
            result.overlaps.append(CAD.Overlap(start: point(at: stretch.low),
                                               end: point(at: stretch.high),
                                               startParameterA: first.a,
                                               endParameterA: last.a,
                                               startParameterB: first.b,
                                               endParameterB: last.b))
        }

        // A touch that is an end of a shared stretch is already listed there.
        for angle in touches {
            let isInsideStretch = merged.contains { angle >= $0.low - slack && angle <= $0.high + slack }
            if isInsideStretch {
                continue
            }
            let p = parameters(at: angle)
            result.points.append(CAD.Intersection(point: point(at: angle),
                                                  parameterA: p.a,
                                                  parameterB: p.b,
                                                  isTangent: false))
        }
        result.points.sort { $0.parameterA < $1.parameterA }
        return result
    }
}
