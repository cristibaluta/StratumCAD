//
//  Snap.swift
//  StratumCAD
//
//  The snap engine (step 6.4): the snap point nearest to the cursor, with its kind (which gives the
//  marker the app draws) and, when there is one, the reference that turns the snap into a connection.
//

import CADGeometry

extension CAD {
    /// The kinds of snap, in priority order: when several are within reach, the first kind wins.
    /// The app draws a marker for the kind: a square for an endpoint, a triangle for a midpoint, a circle for a
    /// center, an X for an intersection, a circle on a line for a tangent, a right angle for a perpendicular
    /// and an hourglass for the nearest point.
    public enum SnapKind: Int, CaseIterable, Comparable, Sendable {
        case endpoint
        case midpoint
        case center
        case intersection
        case tangent
        case perpendicular
        case nearest

        public static func < (lhs: SnapKind, rhs: SnapKind) -> Bool {
            lhs.rawValue < rhs.rawValue
        }
    }

    /// One snap point found by a snap query.
    public struct SnapResult: Sendable, Equatable {
        public var kind: SnapKind
        public var point: SIMD2<Double>
        /// Distance from the cursor to `point`, in model units.
        public var distance: Double
        /// The object the snap is on. For an intersection, the one with the lower ID.
        public var entity: ID
        /// For an intersection, the other object.
        public var otherEntity: ID?
        /// The existing point of the model that the snap is on (an end or a center), if there is one.
        /// A command that is given this point shares it instead of copying it.
        public var pointID: ID?
        /// The snap as it is written in command text (`#12.end`, `#12.mid`, `#12.center`, or `#12` for a
        /// POINT object). Nil for the kinds that have no name: intersection, tangent, perpendicular, nearest.
        public var reference: String?
    }

    /// The default snap distance, in screen pixels.
    public static let defaultSnapAperture = 10.0
}

extension CAD.Document {
    /// Every snap point within `aperture` model units of `point`, best first: by kind (endpoint first),
    /// then nearest, then highest ID. The same kind at the same place is listed once.
    ///
    /// - Parameters:
    ///   - from: the point the user is drawing from, if any. Tangent and perpendicular snaps need it: they
    ///     are the points where a line from `from` touches a circle or arc, or meets a curve at a right angle.
    ///   - kinds: the kinds to look for (the running snaps the user has turned on).
    ///
    /// The same objects are left out as in picking: hidden ones, ones on a hidden or frozen layer, and ones
    /// with no shape. Intersections with a spline are not covered yet (see `intersections(between:and:)`).
    public func snapCandidates(at point: SIMD2<Double>,
                               aperture: Double,
                               from origin: SIMD2<Double>? = nil,
                               kinds: Set<CAD.SnapKind> = Set(CAD.SnapKind.allCases)) -> [CAD.SnapResult] {
        guard aperture >= 0, aperture.isFinite, point.x.isFinite, point.y.isFinite else {
            return []
        }
        let tolerances = header.tolerances

        var shapes: [(id: CAD.ID, entity: CAD.Entity, shape: CAD.Primitive)] = []
        for (id, entity) in modelSpace.entities {
            guard entity.isVisible,
                  let layer = tables.layers[entity.layer],
                  !layer.isHidden,
                  !layer.isFrozen,
                  let shape = entity.curve.primitive(position: { self.position(of: $0) }) else {
                continue
            }
            shapes.append((id: id, entity: entity, shape: shape))
        }

        var found: [CAD.SnapResult] = []

        func add(_ kind: CAD.SnapKind,
                 _ p: SIMD2<Double>,
                 _ id: CAD.ID,
                 other: CAD.ID? = nil,
                 pointID: CAD.ID? = nil,
                 reference: String? = nil) {
            let d = p.distance(to: point)
            guard d <= aperture else {
                return
            }
            found.append(CAD.SnapResult(kind: kind,
                                        point: p,
                                        distance: d,
                                        entity: id,
                                        otherEntity: other,
                                        pointID: pointID,
                                        reference: reference))
        }

        // The objects that have a part near the cursor: the only ones that can give a snap, except for centers.
        var near: [(id: CAD.ID, shape: CAD.Primitive)] = []

        for item in shapes {
            let id = item.id
            let shape = item.shape
            let curve = item.entity.curve

            if kinds.contains(.center), let c = shape.center {
                var centerID: CAD.ID?
                switch curve {
                case let .circle(cid, _): centerID = cid
                case let .arc(cid, _, _, _): centerID = cid
                default: break
                }
                add(.center, c, id, pointID: centerID, reference: "#\(id).center")
            }

            guard shape.bounds.contains(point, tolerance: aperture) else {
                continue
            }
            near.append((id: id, shape: shape))

            if kinds.contains(.endpoint) {
                switch curve {
                case let .point(pid):
                    add(.endpoint, shape.point(at: 0), id, pointID: pid, reference: "#\(id)")
                case let .line(s, e):
                    add(.endpoint, shape.point(at: 0), id, pointID: s, reference: "#\(id).start")
                    add(.endpoint, shape.point(at: 1), id, pointID: e, reference: "#\(id).end")
                case let .arc(_, s, e, _):
                    add(.endpoint, shape.point(at: 0), id, pointID: s, reference: "#\(id).start")
                    add(.endpoint, shape.point(at: 1), id, pointID: e, reference: "#\(id).end")
                case let .spline(fit, isClosed):
                    if !isClosed, let first = fit.first, let last = fit.last {
                        add(.endpoint, shape.point(at: 0), id, pointID: first, reference: "#\(id).start")
                        add(.endpoint, shape.point(at: 1), id, pointID: last, reference: "#\(id).end")
                    }
                default:
                    break
                }
            }

            if kinds.contains(.midpoint), let m = shape.midpoint {
                add(.midpoint, m, id, reference: "#\(id).mid")
            }

            if let origin {
                if kinds.contains(.perpendicular) {
                    for p in shape.perpendicularPoints(from: origin) {
                        add(.perpendicular, p, id)
                    }
                }
                if kinds.contains(.tangent) {
                    for p in shape.tangentPoints(from: origin) {
                        add(.tangent, p, id)
                    }
                }
            }

            if kinds.contains(.nearest) {
                let n = shape.nearest(to: point)
                add(.nearest, n.point, id)
            }
        }

        if kinds.contains(.intersection) {
            near.sort { $0.id < $1.id }
            for i in near.indices {
                for j in near.indices where j > i {
                    // A POINT object that lies on a curve already snaps as an endpoint.
                    if case .point = near[i].shape {
                        continue
                    }
                    if case .point = near[j].shape {
                        continue
                    }
                    guard let set = near[i].shape.intersections(with: near[j].shape, tolerances: tolerances) else {
                        continue
                    }
                    for hit in set.points {
                        add(.intersection, hit.point, near[i].id, other: near[j].id)
                    }
                }
            }
        }

        found.sort { first, second in
            if first.kind != second.kind {
                return first.kind < second.kind
            }
            if first.distance != second.distance {
                return first.distance < second.distance
            }
            return first.entity > second.entity
        }

        // The same kind at the same place (two lines that meet at a corner) is one snap.
        var unique: [CAD.SnapResult] = []
        for result in found {
            let duplicate = unique.contains { other in
                other.kind == result.kind && tolerances.coincide(other.point, result.point)
            }
            if !duplicate {
                unique.append(result)
            }
        }
        return unique
    }

    /// The best snap within `aperture` model units of `point`, or nil.
    public func snap(at point: SIMD2<Double>,
                     aperture: Double,
                     from origin: SIMD2<Double>? = nil,
                     kinds: Set<CAD.SnapKind> = Set(CAD.SnapKind.allCases)) -> CAD.SnapResult? {
        snapCandidates(at: point, aperture: aperture, from: origin, kinds: kinds).first
    }
}

extension CAD.Snapshot {
    /// The best snap within `aperture` screen pixels of `point`, or nil. `pixelSize` is the model units per
    /// pixel of the app's view. See `CAD.Document.snapCandidates(at:aperture:from:kinds:)`.
    public func snap(at point: SIMD2<Double>,
                     aperture: Double = CAD.defaultSnapAperture,
                     pixelSize: Double = 1,
                     from origin: SIMD2<Double>? = nil,
                     kinds: Set<CAD.SnapKind> = Set(CAD.SnapKind.allCases)) -> CAD.SnapResult? {
        snapCandidates(at: point, aperture: aperture, pixelSize: pixelSize, from: origin, kinds: kinds).first
    }

    /// All snaps within `aperture` screen pixels of `point`, best first.
    public func snapCandidates(at point: SIMD2<Double>,
                               aperture: Double = CAD.defaultSnapAperture,
                               pixelSize: Double = 1,
                               from origin: SIMD2<Double>? = nil,
                               kinds: Set<CAD.SnapKind> = Set(CAD.SnapKind.allCases)) -> [CAD.SnapResult] {
        guard pixelSize > 0, pixelSize.isFinite, aperture >= 0, aperture.isFinite else {
            return []
        }
        return document.snapCandidates(at: point, aperture: aperture * pixelSize, from: origin, kinds: kinds)
    }
}
