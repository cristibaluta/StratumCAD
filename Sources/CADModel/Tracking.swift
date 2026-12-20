//
//  Tracking.swift
//  StratumCAD
//
//  Alignment tracking, the snap that goes with the object snaps: horizontal and vertical lines
//  through tracked points (the center of a circle, an endpoint, the last point drawn) and the cursor
//  snapping to them. Where the vertical line of one point crosses the horizontal line of another,
//  that crossing is a snap of its own.
//
//  The library answers the geometric question; which points are tracked, and for how long, is up to
//  the app (AutoCAD tracks the points the cursor rested on).
//

import CADGeometry

extension CAD {
    /// The two directions an alignment line can have.
    public enum TrackingAxis: Sendable {
        case horizontal
        case vertical
    }

    /// An alignment line: the axis direction through a tracked point.
    public struct TrackingLine: Sendable, Equatable {
        public var origin: SIMD2<Double>
        public var axis: TrackingAxis

        public init(origin: SIMD2<Double>, axis: TrackingAxis) {
            self.origin = origin
            self.axis = axis
        }
    }

    /// A tracking snap: where the cursor goes, and the alignment lines it is on.
    public struct TrackingResult: Sendable, Equatable {
        public var point: SIMD2<Double>
        /// One line when the point is aligned with a tracked point, two when it is the crossing of the
        /// vertical line of one tracked point and the horizontal line of another.
        public var lines: [TrackingLine]
        /// Distance from the cursor to `point`, in model units.
        public var distance: Double

        /// Whether the point is the crossing of two alignment lines.
        public var isIntersection: Bool {
            lines.count == 2
        }
    }

    /// The alignment snap nearest to `point`, or nil when none is within `aperture`.
    ///
    /// Crossings of two alignment lines come first, because they pin the point down in both
    /// coordinates; otherwise the nearest single alignment wins. Ties go to the earlier origin.
    ///
    /// - Parameters:
    ///   - aperture: the snap distance, in model units.
    ///   - origins: the tracked points, in order. Points that are not finite are skipped.
    public static func tracking(at point: SIMD2<Double>,
                                aperture: Double,
                                origins: [SIMD2<Double>]) -> TrackingResult? {
        guard aperture >= 0, aperture.isFinite, point.x.isFinite, point.y.isFinite else {
            return nil
        }
        let tracked = origins.filter { $0.x.isFinite && $0.y.isFinite }

        // The vertical line of one point crossing the horizontal line of another
        var best: TrackingResult?
        for (i, a) in tracked.enumerated() {
            for (j, b) in tracked.enumerated() where i != j {
                let crossing = SIMD2<Double>(a.x, b.y)
                let distance = crossing.distance(to: point)
                guard distance <= aperture, distance < (best?.distance ?? .infinity) else {
                    continue
                }
                best = TrackingResult(point: crossing,
                                      lines: [TrackingLine(origin: a, axis: .vertical),
                                              TrackingLine(origin: b, axis: .horizontal)],
                                      distance: distance)
            }
        }
        if let best {
            return best
        }

        // One alignment: the cursor moved onto the vertical or the horizontal line of a point
        for origin in tracked {
            let vertical = abs(point.x - origin.x)
            if vertical <= aperture, vertical < (best?.distance ?? .infinity) {
                best = TrackingResult(point: SIMD2(origin.x, point.y),
                                      lines: [TrackingLine(origin: origin, axis: .vertical)],
                                      distance: vertical)
            }
            let horizontal = abs(point.y - origin.y)
            if horizontal <= aperture, horizontal < (best?.distance ?? .infinity) {
                best = TrackingResult(point: SIMD2(point.x, origin.y),
                                      lines: [TrackingLine(origin: origin, axis: .horizontal)],
                                      distance: horizontal)
            }
        }
        return best
    }
}
