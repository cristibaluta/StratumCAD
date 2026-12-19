import Foundation

extension CAD {
    /// Axis-aligned bounding box.
    public struct Bounds: Sendable, Equatable {
        public var min: SIMD2<Double>
        public var max: SIMD2<Double>

        public init(min: SIMD2<Double>, max: SIMD2<Double>) {
            self.min = min
            self.max = max
        }

        public init(_ point: SIMD2<Double>) {
            self.min = point
            self.max = point
        }

        public mutating func include(_ p: SIMD2<Double>) {
            min = pointwiseMin(min, p)
            max = pointwiseMax(max, p)
        }

        public func union(_ other: Bounds) -> Bounds {
            Bounds(min: pointwiseMin(min, other.min), max: pointwiseMax(max, other.max))
        }

        public var size: SIMD2<Double> {
            max - min
        }

        public func contains(_ p: SIMD2<Double>, tolerance: Double = 0) -> Bool {
            p.x >= min.x - tolerance && p.x <= max.x + tolerance
                && p.y >= min.y - tolerance && p.y <= max.y + tolerance
        }
    }

    /// Result of a nearest-point query.
    public struct NearestPoint: Sendable, Equatable {
        public var point: SIMD2<Double>
        /// Parameter on the curve (see `Primitive.point(at:)`).
        public var parameter: Double
        public var distance: Double
    }

    /// A curve with its points resolved to coordinates. Pure geometry, no IDs.
    public enum Primitive: Sendable, Equatable {
        case point(SIMD2<Double>)
        case line(start: SIMD2<Double>, end: SIMD2<Double>)
        case circle(center: SIMD2<Double>, radius: Double)
        /// `sweep` is signed: positive is counter-clockwise, negative clockwise.
        case arc(center: SIMD2<Double>, radius: Double, startAngle: Double, sweep: Double)
        /// A smooth curve through its fit points (see `CAD.Spline`).
        case spline(Spline)

        public var length: Double {
            switch self {
            case .point: return 0
            case let .line(s, e): return s.distance(to: e)
            case let .circle(_, r): return 2 * Double.pi * r
            case let .arc(_, r, _, sweep): return r * abs(sweep)
            case let .spline(s): return s.length
            }
        }

        public var bounds: Bounds {
            switch self {
            case let .point(p):
                return Bounds(p)
            case let .line(s, e):
                var b = Bounds(s)
                b.include(e)
                return b
            case let .circle(c, r):
                return Bounds(min: c - SIMD2(r, r), max: c + SIMD2(r, r))
            case let .arc(c, r, startAngle, sweep):
                var b = Bounds(point(at: 0))
                b.include(point(at: 1))
                let (low, span) = Self.arcRange(startAngle: startAngle, sweep: sweep)
                for k in 0..<4 {
                    let theta = Double(k) * Double.pi / 2
                    if CAD.ccwSweep(from: low, to: theta) <= span {
                        b.include(c + SIMD2<Double>.polar(radius: r, angle: theta))
                    }
                }
                return b
            case let .spline(s):
                return s.bounds
            }
        }

        /// Point at parameter `t`. For lines and arcs, 0 is the start and 1 the end (arcs: by angle).
        /// For circles, `t` runs once around counter-clockwise from the +X direction.
        /// For splines, `t` gives every piece between two fit points the same share (see `CAD.Spline`).
        public func point(at t: Double) -> SIMD2<Double> {
            switch self {
            case let .point(p): return p
            case let .line(s, e): return s + (e - s) * t
            case let .circle(c, r): return c + SIMD2<Double>.polar(radius: r, angle: 2 * Double.pi * t)
            case let .arc(c, r, a, sweep): return c + SIMD2<Double>.polar(radius: r, angle: a + t * sweep)
            case let .spline(s): return s.point(at: t)
            }
        }

        /// Closest point on the curve to `p`.
        public func nearest(to p: SIMD2<Double>) -> NearestPoint {
            switch self {
            case let .point(q):
                return NearestPoint(point: q, parameter: 0, distance: p.distance(to: q))

            case let .line(s, e):
                let d = e - s
                let len2 = d.lengthSquared
                var t = 0.0
                if len2 > 0 {
                    t = Swift.min(Swift.max((p - s).dot(d) / len2, 0), 1)
                }
                let q = s + d * t
                return NearestPoint(point: q, parameter: t, distance: p.distance(to: q))

            case let .circle(c, r):
                let d = p - c
                guard let n = d.normalized else {
                    // Centre: every point is equally near; pick parameter 0.
                    return NearestPoint(point: c + SIMD2(r, 0), parameter: 0, distance: r)
                }
                let q = c + n * r
                return NearestPoint(point: q,
                                    parameter: CAD.normalizedAngle(d.angle) / (2 * Double.pi),
                                    distance: p.distance(to: q))

            case let .arc(c, r, a, sweep):
                let startPt = point(at: 0), endPt = point(at: 1)
                let (low, span) = Self.arcRange(startAngle: a, sweep: sweep)
                guard span > 0 else {
                    return NearestPoint(point: startPt, parameter: 0, distance: p.distance(to: startPt))
                }
                let d = p - c
                guard d.length > 0 else {
                    return NearestPoint(point: startPt, parameter: 0, distance: r)   // centre: all equally near
                }
                let theta = d.angle
                let rel = CAD.ccwSweep(from: low, to: theta)
                if rel <= span {
                    let t = sweep >= 0 ? rel / span : (span - rel) / span
                    let q = c + SIMD2<Double>.polar(radius: r, angle: theta)
                    return NearestPoint(point: q, parameter: t, distance: p.distance(to: q))
                }
                let ds = p.distance(to: startPt), de = p.distance(to: endPt)
                return ds <= de
                    ? NearestPoint(point: startPt, parameter: 0, distance: ds)
                    : NearestPoint(point: endPt, parameter: 1, distance: de)

            case let .spline(s):
                return s.nearest(to: p)
            }
        }

        /// The counter-clockwise range of an arc: its lowest angle and its span (>= 0).
        private static func arcRange(startAngle: Double, sweep: Double) -> (low: Double, span: Double) {
            sweep >= 0 ? (startAngle, sweep) : (startAngle + sweep, -sweep)
        }
    }
}
