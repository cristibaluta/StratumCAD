import Foundation

extension CAD {
    /// A curve approximated by straight segments.
    public struct Polyline: Sendable, Equatable {
        public var points: [SIMD2<Double>]
        /// True when the last point joins back to the first. The first point is then not repeated at the end.
        public var isClosed: Bool

        public init(points: [SIMD2<Double>], isClosed: Bool) {
            self.points = points
            self.isClosed = isClosed
        }
    }
}

extension CAD.Primitive {
    /// The most segments a full circle is split into, however small `maxError` is.
    static let maxSegmentsPerCircle = 4096

    /// Circles and arcs as short segments whose chords stay within `maxError` of the curve.
    /// A circle comes back closed with a segment count that is a multiple of four, so the points at
    /// 0, 90, 180 and 270 degrees are vertices. Lines and points come back as they are.
    ///
    /// The render batch calls this with a quarter of a pixel (in model units) as `maxError`.
    public func flattened(maxError: Double) -> CAD.Polyline {
        switch self {
        case let .point(p):
            return CAD.Polyline(points: [p], isClosed: false)
        case let .line(s, e):
            return CAD.Polyline(points: [s, e], isClosed: false)
        case let .circle(_, r):
            let n = Self.segmentCount(radius: r, span: 2 * Double.pi, maxError: maxError, multipleOfFour: true)
            var points: [SIMD2<Double>] = []
            points.reserveCapacity(n)
            for i in 0..<n {
                points.append(point(at: Double(i) / Double(n)))
            }
            return CAD.Polyline(points: points, isClosed: true)
        case let .arc(_, r, _, sweep):
            let n = Self.segmentCount(radius: r, span: abs(sweep), maxError: maxError, multipleOfFour: false)
            var points: [SIMD2<Double>] = []
            points.reserveCapacity(n + 1)
            for i in 0...n {
                points.append(point(at: Double(i) / Double(n)))
            }
            return CAD.Polyline(points: points, isClosed: false)
        case let .spline(s):
            return s.flattened(maxError: maxError)
        }
    }

    /// A chord that covers the angle `a` is off the curve by at most `r * (1 - cos(a / 2))`.
    /// Solving that for `a` gives the widest segment allowed; at least one segment per 45 degrees
    /// keeps tiny circles round.
    static func segmentCount(radius: Double, span: Double, maxError: Double, multipleOfFour: Bool) -> Int {
        let cap = Swift.max(1, Int((Double(maxSegmentsPerCircle) * span / (2 * Double.pi)).rounded(.up)))
        var n = Int((span / (Double.pi / 4)).rounded(.up))
        if maxError > 0, maxError.isFinite, radius > maxError {
            let widest = 2 * acos(1 - maxError / radius)
            if widest > 0 {
                n = Swift.max(n, Int((span / widest).rounded(.up)))
            } else {
                n = cap
            }
        } else if !(maxError > 0) || !maxError.isFinite {
            n = cap
        }
        n = Swift.min(Swift.max(n, 1), cap)
        if multipleOfFour {
            n = (n + 3) / 4 * 4
        }
        return n
    }
}
