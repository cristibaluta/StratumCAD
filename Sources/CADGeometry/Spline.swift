import Foundation

extension CAD {
    /// One cubic Bézier piece: four control points, parameter `u` from 0 to 1.
    public struct CubicBezier: Sendable, Equatable {
        public var p0: SIMD2<Double>
        public var p1: SIMD2<Double>
        public var p2: SIMD2<Double>
        public var p3: SIMD2<Double>

        public init(_ p0: SIMD2<Double>, _ p1: SIMD2<Double>, _ p2: SIMD2<Double>, _ p3: SIMD2<Double>) {
            self.p0 = p0
            self.p1 = p1
            self.p2 = p2
            self.p3 = p3
        }

        public func point(at u: Double) -> SIMD2<Double> {
            let v = 1 - u
            let w0 = v * v * v
            let w1 = 3 * v * v * u
            let w2 = 3 * v * u * u
            let w3 = u * u * u
            let a = p0 * w0 + p1 * w1
            let b = p2 * w2 + p3 * w3
            return a + b
        }

        /// Exact box: the end points plus the points where the curve turns in x or y.
        public var bounds: Bounds {
            var b = Bounds(p0)
            b.include(p3)
            for axis in 0..<2 {
                // The derivative of one coordinate, divided by 3, is qa * u^2 + qb * u + qc.
                let a = p1[axis] - p0[axis]
                let m = p2[axis] - p1[axis]
                let c = p3[axis] - p2[axis]
                let qa = a - 2 * m + c
                let qb = 2 * (m - a)
                let qc = a
                for u in Self.roots(qa, qb, qc) where u > 0 && u < 1 {
                    b.include(point(at: u))
                }
            }
            return b
        }

        /// Length of the curve, from 32 chords (the error is far below the tolerances of a drawing).
        public var length: Double {
            let n = 32
            var sum = 0.0
            var previous = p0
            for i in 1...n {
                let q = point(at: Double(i) / Double(n))
                sum += previous.distance(to: q)
                previous = q
            }
            return sum
        }

        /// Real roots of `a * u^2 + b * u + c`.
        private static func roots(_ a: Double, _ b: Double, _ c: Double) -> [Double] {
            let scale = Swift.max(abs(a), abs(b), abs(c))
            guard scale > 0 else {
                return []
            }
            if abs(a) <= 1e-12 * scale {
                guard b != 0 else {
                    return []
                }
                return [-c / b]
            }
            let discriminant = b * b - 4 * a * c
            guard discriminant >= 0 else {
                return []
            }
            let root = discriminant.squareRoot()
            return [(-b - root) / (2 * a), (-b + root) / (2 * a)]
        }
    }

    /// A fit-point spline: a smooth curve that passes through every fit point.
    ///
    /// The curve is a chain of cubic pieces, one between each two neighbouring fit points, built as a
    /// centripetal Catmull-Rom spline (knot spacing is the square root of the distance between points).
    /// It is smooth where pieces meet (the tangent direction is continuous), and unlike a uniform
    /// spline it does not loop or overshoot when the points are unevenly spaced. An open spline leaves
    /// its first and last point as if the curve went on straight. A closed spline wraps around, so its
    /// last point joins back to the first with no corner.
    ///
    /// Parameter `t` of `point(at:)` runs from 0 to 1 over the whole curve and gives every piece the same
    /// share, so `t = k / pieceCount` is exactly fit point `k`. It is not proportional to length.
    public struct Spline: Sendable, Equatable {
        public var fitPoints: [SIMD2<Double>]
        /// True when the last fit point joins back to the first. The first point is then not repeated.
        public var isClosed: Bool

        public init(fitPoints: [SIMD2<Double>], isClosed: Bool) {
            self.fitPoints = fitPoints
            self.isClosed = isClosed
        }

        /// Pieces between fit points: one fewer than the points when open, as many as the points when closed.
        /// Fewer than two points make no curve at all.
        public var pieceCount: Int {
            guard fitPoints.count >= 2 else {
                return 0
            }
            return isClosed ? fitPoints.count : fitPoints.count - 1
        }

        /// The cubic pieces, in order.
        public var pieces: [CubicBezier] {
            (0..<pieceCount).map { piece($0) }
        }

        /// The piece that runs from fit point `index` to the next one.
        public func piece(_ index: Int) -> CubicBezier {
            let p0 = fit(index - 1)
            let p1 = fit(index)
            let p2 = fit(index + 1)
            let p3 = fit(index + 2)

            let d01 = p0.distance(to: p1).squareRoot()
            let d12 = p1.distance(to: p2).squareRoot()
            let d23 = p2.distance(to: p3).squareRoot()
            guard d01 > 1e-12, d12 > 1e-12, d23 > 1e-12 else {
                // Coincident points: no tangent can be found, so the piece is a straight line.
                let third = (p2 - p1) / 3
                return CubicBezier(p1, p1 + third, p2 - third, p2)
            }

            // Tangents at the two ends of the piece for a knot spacing of d12 (the Hermite form of
            // a non-uniform Catmull-Rom curve), turned into Bézier control points.
            let a1 = (p1 - p0) / d01
            let a2 = (p2 - p0) / (d01 + d12)
            let a3 = (p2 - p1) / d12
            let m1 = (a1 - a2 + a3) * d12

            let b1 = (p2 - p1) / d12
            let b2 = (p3 - p1) / (d12 + d23)
            let b3 = (p3 - p2) / d23
            let m2 = (b1 - b2 + b3) * d12

            return CubicBezier(p1, p1 + m1 / 3, p2 - m2 / 3, p2)
        }

        public func point(at t: Double) -> SIMD2<Double> {
            let count = pieceCount
            guard count > 0 else {
                return fitPoints.first ?? .zero
            }
            let s = Swift.min(Swift.max(t, 0), 1) * Double(count)
            let index = Swift.min(Int(s.rounded(.down)), count - 1)
            return piece(index).point(at: s - Double(index))
        }

        public var length: Double {
            pieces.reduce(0) { $0 + $1.length }
        }

        public var bounds: Bounds {
            let all = pieces
            guard var b = all.first?.bounds else {
                return Bounds(fitPoints.first ?? .zero)
            }
            for p in all.dropFirst() {
                b = b.union(p.bounds)
            }
            return b
        }

        /// Closest point on the curve to `p`. The parameter is the `t` of `point(at:)`.
        public func nearest(to p: SIMD2<Double>) -> NearestPoint {
            let all = pieces
            guard !all.isEmpty else {
                let q = fitPoints.first ?? .zero
                return NearestPoint(point: q, parameter: 0, distance: p.distance(to: q))
            }

            // Coarse search on every piece, then a finer search around the best sample.
            let samples = 24
            var bestPiece = 0
            var bestU = 0.0
            var bestDistance = Double.infinity
            for (index, piece) in all.enumerated() {
                for k in 0...samples {
                    let u = Double(k) / Double(samples)
                    let d = piece.point(at: u).distance(to: p)
                    if d < bestDistance {
                        bestDistance = d
                        bestPiece = index
                        bestU = u
                    }
                }
            }

            let best = all[bestPiece]
            var low = Swift.max(bestU - 1 / Double(samples), 0)
            var high = Swift.min(bestU + 1 / Double(samples), 1)
            for _ in 0..<40 {
                let a = low + (high - low) / 3
                let b = high - (high - low) / 3
                if best.point(at: a).distance(to: p) < best.point(at: b).distance(to: p) {
                    high = b
                } else {
                    low = a
                }
            }
            let refined = (low + high) / 2
            let refinedDistance = best.point(at: refined).distance(to: p)
            if refinedDistance < bestDistance {
                bestU = refined
                bestDistance = refinedDistance
            }

            return NearestPoint(point: best.point(at: bestU),
                                parameter: (Double(bestPiece) + bestU) / Double(all.count),
                                distance: bestDistance)
        }

        /// The curve as short segments whose chords stay within `maxError` of it. Every fit point is a
        /// vertex. A closed spline comes back closed, without repeating its first point.
        public func flattened(maxError: Double) -> Polyline {
            let all = pieces
            guard let first = all.first else {
                return Polyline(points: fitPoints, isClosed: false)
            }
            var points = [first.p0]
            for piece in all {
                Self.appendFlat(piece,
                                from: 0,
                                to: 1,
                                maxError: maxError,
                                depth: 0,
                                into: &points)
            }
            if isClosed {
                points.removeLast()
            }
            return Polyline(points: points, isClosed: isClosed)
        }

        // MARK: Flattening

        /// Every piece is split at least into four, so that an S-shaped piece cannot pass the check by
        /// having its middle on the chord. No piece is split into more than 4096.
        private static let minimumDepth = 2
        private static let maximumDepth = 12

        /// Adds the points after the start of `piece` between `u0` and `u1`, ending with the one at `u1`.
        private static func appendFlat(_ piece: CubicBezier,
                                       from u0: Double,
                                       to u1: Double,
                                       maxError: Double,
                                       depth: Int,
                                       into points: inout [SIMD2<Double>]) {
            let start = piece.point(at: u0)
            let end = piece.point(at: u1)
            let isUsable = maxError > 0 && maxError.isFinite
            let limit = isUsable ? maximumDepth : minimumDepth + 2

            var mustSplit = depth < minimumDepth
            if !mustSplit && depth < limit {
                if isUsable {
                    let quarter = piece.point(at: u0 + (u1 - u0) * 0.25)
                    let middle = piece.point(at: (u0 + u1) / 2)
                    let threeQuarters = piece.point(at: u0 + (u1 - u0) * 0.75)
                    let error = Swift.max(deviation(quarter, from: start, to: end),
                                          deviation(middle, from: start, to: end),
                                          deviation(threeQuarters, from: start, to: end))
                    mustSplit = error > maxError
                } else {
                    mustSplit = true
                }
            }

            guard mustSplit else {
                points.append(end)
                return
            }
            let um = (u0 + u1) / 2
            appendFlat(piece, from: u0, to: um, maxError: maxError, depth: depth + 1, into: &points)
            appendFlat(piece, from: um, to: u1, maxError: maxError, depth: depth + 1, into: &points)
        }

        /// Distance from `p` to the segment `a` to `b`.
        private static func deviation(_ p: SIMD2<Double>, from a: SIMD2<Double>, to b: SIMD2<Double>) -> Double {
            let d = b - a
            let len2 = d.lengthSquared
            guard len2 > 0 else {
                return p.distance(to: a)
            }
            let t = Swift.min(Swift.max((p - a).dot(d) / len2, 0), 1)
            return p.distance(to: a + d * t)
        }

        // MARK: Neighbours

        /// Fit point `index`, also for indices outside the list: a closed spline wraps around, an open
        /// one continues straight (the point is mirrored through the first or last point).
        private func fit(_ index: Int) -> SIMD2<Double> {
            let n = fitPoints.count
            if isClosed {
                return fitPoints[((index % n) + n) % n]
            }
            if index < 0 {
                return fitPoints[0] * 2 - fitPoints[1]
            }
            if index >= n {
                return fitPoints[n - 1] * 2 - fitPoints[n - 2]
            }
            return fitPoints[index]
        }
    }
}
