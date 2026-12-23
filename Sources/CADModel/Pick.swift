//
//  Pick.swift
//  StratumCAD
//
//  Picking (step 6.2): the nearest object to a point, within a distance the app gives in screen pixels.
//

import CADGeometry

extension CAD {
    /// One object found by a pick query.
    public struct PickHit: Sendable, Equatable {
        public var entity: ID
        /// The point of the object that is nearest to the picked point.
        public var point: SIMD2<Double>
        /// Distance from the picked point to `point`, in model units.
        public var distance: Double
        /// Parameter of `point` on the object (see `CAD.Primitive.point(at:)`).
        public var parameter: Double

        /// The object as it is written in command text: `#12`.
        public var reference: String {
            "#\(entity)"
        }
    }

    /// The default pick distance, in screen pixels.
    public static let defaultPickAperture = 6.0
}

extension CAD.Document {
    /// Every object of the model space that has a part within `aperture` model units of `point`,
    /// nearest first.
    ///
    /// - A circle or arc is picked on its curve, not on its inside. A point object is picked at its position.
    /// - Hidden objects, and objects on a hidden or frozen layer, are not picked, because they are not drawn.
    ///   Objects on a locked layer are picked: locking only stops edits.
    /// - Construction geometry is picked.
    /// - Objects the library cannot draw (raw records, a curve with a missing point) are not picked.
    /// - Objects that are equally near, within the join tolerance (two lines that meet at a corner, say),
    ///   are ordered with the highest ID first: the one made last is the one drawn on top.
    public func pickCandidates(at point: SIMD2<Double>, aperture: Double) -> [CAD.PickHit] {
        guard aperture >= 0, aperture.isFinite, point.x.isFinite, point.y.isFinite else {
            return []
        }

        var hits: [CAD.PickHit] = []
        for (id, entity) in modelSpace.entities {
            guard entity.isVisible,
                  let layer = tables.layers[entity.layer],
                  !layer.isHidden,
                  !layer.isFrozen else {
                continue
            }
            if case .text(let text) = entity.curve {
                // Text is picked anywhere on the box around its lines.
                guard let layout = textLayout(text) else {
                    continue
                }
                let near = layout.distance(to: point)
                if near.distance <= aperture {
                    hits.append(CAD.PickHit(entity: id, point: near.point, distance: near.distance, parameter: 0))
                }
                continue
            }
            guard let shape = entity.curve.primitive(position: { self.position(of: $0) }) else {
                continue
            }
            // Most objects are far away: the bounding box rules them out without a nearest point query.
            guard shape.bounds.contains(point, tolerance: aperture) else {
                continue
            }
            let nearest = shape.nearest(to: point)
            guard nearest.distance <= aperture else {
                continue
            }
            hits.append(CAD.PickHit(entity: id,
                                    point: nearest.point,
                                    distance: nearest.distance,
                                    parameter: nearest.parameter))
        }

        hits.sort { first, second in
            if first.distance != second.distance {
                return first.distance < second.distance
            }
            return first.entity > second.entity
        }

        // Within the join tolerance the distances are the same: the highest ID goes first.
        if let nearest = hits.first {
            let limit = nearest.distance + header.tolerances.join
            var top = 0
            for index in hits.indices {
                guard hits[index].distance <= limit else {
                    break
                }
                if hits[index].entity > hits[top].entity {
                    top = index
                }
            }
            if top != 0 {
                let best = hits.remove(at: top)
                hits.insert(best, at: 0)
            }
        }
        return hits
    }

    /// The object nearest to `point` within `aperture` model units, or nil when there is none.
    public func pick(at point: SIMD2<Double>, aperture: Double) -> CAD.PickHit? {
        pickCandidates(at: point, aperture: aperture).first
    }
}

extension CAD.Snapshot {
    /// The object nearest to `point` within `aperture` screen pixels. `pixelSize` is the model units per
    /// pixel of the app's view, so the same pixel distance reaches further when the drawing is zoomed out.
    /// Nil when nothing is that close, or when `pixelSize` or `aperture` is not a usable number.
    public func pick(at point: SIMD2<Double>,
                     aperture: Double = CAD.defaultPickAperture,
                     pixelSize: Double = 1) -> CAD.PickHit? {
        pickCandidates(at: point, aperture: aperture, pixelSize: pixelSize).first
    }

    /// All objects within `aperture` screen pixels of `point`, nearest first. The app can step through
    /// them when the user clicks again on the same spot (selection cycling).
    public func pickCandidates(at point: SIMD2<Double>,
                               aperture: Double = CAD.defaultPickAperture,
                               pixelSize: Double = 1) -> [CAD.PickHit] {
        guard pixelSize > 0, pixelSize.isFinite, aperture >= 0, aperture.isFinite else {
            return []
        }
        return document.pickCandidates(at: point, aperture: aperture * pixelSize)
    }
}
