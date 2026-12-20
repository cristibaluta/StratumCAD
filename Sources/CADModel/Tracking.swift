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
        /// The object the alignment line crosses at `point`, for a snap found by `Document.trackingSnap`.
        /// Nil for an alignment in the open and for the crossing of two alignment lines.
        public var entity: CAD.ID?

        public init(point: SIMD2<Double>, lines: [TrackingLine], distance: Double, entity: CAD.ID? = nil) {
            self.point = point
            self.lines = lines
            self.distance = distance
            self.entity = entity
        }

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

extension CAD.Document {
    /// The alignment snap nearest to `point`, with the objects of the drawing taken into account: an
    /// alignment line that crosses an object near the cursor snaps to the crossing, so the cursor keeps
    /// snapping to the alignment while it is over a shape.
    ///
    /// In order of preference: the crossing of two alignment lines (`CAD.tracking`), then the crossing of
    /// one alignment line with an object (the nearest one to the cursor), then the alignment in the open.
    /// The same objects are left out as in snapping: hidden ones, ones on a hidden or frozen layer, ones
    /// with no shape, and POINT objects.
    ///
    /// - Parameters:
    ///   - aperture: the snap distance, in model units.
    ///   - origins: the tracked points.
    public func trackingSnap(at point: SIMD2<Double>,
                             aperture: Double,
                             origins: [SIMD2<Double>]) -> CAD.TrackingResult? {
        guard let alignment = CAD.tracking(at: point, aperture: aperture, origins: origins) else {
            return nil
        }
        if alignment.isIntersection {
            return alignment
        }

        // The alignment lines the cursor is on, as segments that reach past the aperture on both sides
        let reach = aperture * 2
        var lines: [(line: CAD.TrackingLine, segment: CAD.Primitive)] = []
        for origin in origins where origin.x.isFinite && origin.y.isFinite {
            if abs(point.x - origin.x) <= aperture {
                lines.append((CAD.TrackingLine(origin: origin, axis: .vertical),
                              .line(start: SIMD2(origin.x, point.y - reach), end: SIMD2(origin.x, point.y + reach))))
            }
            if abs(point.y - origin.y) <= aperture {
                lines.append((CAD.TrackingLine(origin: origin, axis: .horizontal),
                              .line(start: SIMD2(point.x - reach, origin.y), end: SIMD2(point.x + reach, origin.y))))
            }
        }

        let tolerances = header.tolerances
        var best: CAD.TrackingResult?
        for (id, entity) in modelSpace.entities {
            guard entity.isVisible,
                  let layer = tables.layers[entity.layer],
                  !layer.isHidden,
                  !layer.isFrozen,
                  let shape = entity.curve.primitive(position: { self.position(of: $0) }) else {
                continue
            }
            if case .point = shape {
                continue
            }
            guard shape.bounds.contains(point, tolerance: aperture) else {
                continue
            }
            for item in lines {
                guard let set = item.segment.intersections(with: shape, tolerances: tolerances) else {
                    continue
                }
                for hit in set.points {
                    let distance = hit.point.distance(to: point)
                    guard distance <= aperture, distance < (best?.distance ?? .infinity) else {
                        continue
                    }
                    best = CAD.TrackingResult(point: hit.point, lines: [item.line], distance: distance, entity: id)
                }
            }
        }
        return best ?? alignment
    }
}

extension CAD.Snapshot {
    /// The alignment snap nearest to `point` within `aperture` screen pixels, or nil. `pixelSize` is the
    /// model units per pixel of the app's view. See `CAD.Document.trackingSnap(at:aperture:origins:)`.
    public func trackingSnap(at point: SIMD2<Double>,
                             aperture: Double = CAD.defaultSnapAperture,
                             pixelSize: Double = 1,
                             origins: [SIMD2<Double>]) -> CAD.TrackingResult? {
        guard pixelSize > 0, pixelSize.isFinite, aperture >= 0, aperture.isFinite else {
            return nil
        }
        return document.trackingSnap(at: point, aperture: aperture * pixelSize, origins: origins)
    }
}
