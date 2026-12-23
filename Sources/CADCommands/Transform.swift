import Foundation
import CADModel

/// A change of place that the modify commands apply to objects: where each point goes, how lengths change
/// and whether arcs turn the other way round. MOVE, ROTATE, SCALE and MIRROR are each one of these.
struct PlaneTransform {
    /// Where a point at the given position goes.
    var point: (SIMD2<Double>) -> SIMD2<Double>
    /// How much lengths that are stored as numbers grow: the radius of a circle. (The radius of an arc is the
    /// distance between its points, so it follows the points.)
    var lengthFactor: Double = 1
    /// A mirror turns every arc the other way round, because the order of its start and end is kept.
    var reverses: Bool = false
    /// How a direction stored as an angle (the rotation of a text) turns, in radians.
    var turn: Double = 0

    static func translation(_ delta: SIMD2<Double>) -> PlaneTransform {
        PlaneTransform(point: { $0 + delta })
    }

    /// A turn by `degrees`, counter-clockwise, about `center`. Quarter turns are exact.
    static func rotation(about center: SIMD2<Double>, degrees: Double) -> PlaneTransform {
        let c: Double
        let s: Double
        let quarters = degrees / 90
        if quarters == quarters.rounded(), abs(quarters) < 1e9 {
            switch ((Int(quarters) % 4) + 4) % 4 {
            case 1:
                c = 0
                s = 1
            case 2:
                c = -1
                s = 0
            case 3:
                c = 0
                s = -1
            default:
                c = 1
                s = 0
            }
        } else {
            let radians = degrees * Double.pi / 180
            c = cos(radians)
            s = sin(radians)
        }
        return PlaneTransform(point: { p in
            let v = p - center
            return center + SIMD2<Double>(c * v.x - s * v.y, s * v.x + c * v.y)
        }, turn: degrees * Double.pi / 180)
    }

    /// A change of size by `factor` about `center`.
    static func scaling(about center: SIMD2<Double>, by factor: Double) -> PlaneTransform {
        PlaneTransform(point: { center + ($0 - center) * factor }, lengthFactor: factor)
    }

    /// A reflection across the line through `a` and `b`, which must be apart.
    static func reflection(across a: SIMD2<Double>, _ b: SIMD2<Double>) -> PlaneTransform {
        let axis = b - a
        let d = axis / axis.length
        return PlaneTransform(point: { p in
            let v = p - a
            let along = v.dot(d)
            return a + SIMD2<Double>(2 * along * d.x - v.x, 2 * along * d.y - v.y)
        }, reverses: true)
    }

    /// The curve after the change, on the same points.
    func curve(_ curve: CAD.Curve) -> CAD.Curve {
        switch curve {
        case let .circle(center, radius):
            return .circle(center: center, radius: radius * lengthFactor)
        case let .arc(center, start, end, ccw):
            return reverses ? .arc(center: center, start: start, end: end, ccw: !ccw) : curve
        case .text(var text):
            // Text turns with a rotation and grows with a scale. A mirror moves its insertion point only, so it
            // still reads from left to right (AutoCAD's MIRRTEXT 0).
            text.height *= lengthFactor
            text.boxWidth *= lengthFactor
            if turn != 0 {
                text.rotation = CAD.signedAngle(text.rotation + turn)
            }
            return .text(text)
        default:
            return curve
        }
    }
}

extension ObjectSet {
    /// Changes the objects where they are. Objects changed together keep their shared points. A point that an
    /// object that is not changed also uses is not dragged along: the changed objects get a copy of it, so
    /// they come away from the others instead of stretching them. Returns those copies: old point to new.
    /// Constraints are left as they are; `apply(_:keepingConstraintsWith:release:verb:in:)` is the policy.
    @discardableResult
    func apply(_ transform: PlaneTransform, in tx: inout CAD.Transaction) throws -> [CAD.ID: CAD.ID] {
        let document = tx.document
        let space = document.modelSpace

        let moved = points(in: document)
        var shared = Set<CAD.ID>()
        for (id, entity) in space.entities where !entities.contains(id) {
            for point in entity.curve.pointIDs where moved.contains(point) {
                shared.insert(point)
            }
        }
        var replacement: [CAD.ID: CAD.ID] = [:]
        for old in shared.sorted() {
            guard let position = space.points[old]?.position else {
                continue
            }
            let new = tx.allocateID()
            try tx.apply(.addPoint(id: new, CAD.Point(transform.point(position))))
            replacement[old] = new
        }
        for old in moved.sorted() where replacement[old] == nil {
            guard let position = space.points[old]?.position else {
                continue
            }
            try tx.apply(.movePoint(id: old, to: transform.point(position)))
        }
        for id in entities.sorted() {
            guard let entity = space.entities[id] else {
                continue
            }
            var changed = entity
            changed.curve = transform.curve(entity.curve.replacingPoints { replacement[$0] ?? $0 })
            if changed != entity {
                try tx.apply(.setEntity(id: id, changed))
            }
        }
        return replacement
    }

    /// Adds a changed copy of the objects, with points of its own (the copies of objects that are copied together
    /// share theirs), the same layer, color, linetype and lineweight, and a path record for each path. Returns the
    /// IDs of the new entities and paths. Points first, then entities, then paths, then the copies of the internal
    /// constraints (step 9.6), so IDs come out in a fixed order.
    ///
    /// A constraint is copied when everything it refers to is copied and the copy holds where it lands, read
    /// the other way round if needed (`ConstraintPolicy.carried`): a turn by a quarter makes a horizontal copy
    /// vertical; a turn by another angle drops it. FIXED is not copied, so the copies can be placed.
    func copied(_ transform: PlaneTransform, in tx: inout CAD.Transaction) throws -> [CAD.ID] {
        try copying(transform, constraints: true, in: &tx).created
    }

    /// What `copying` made: the new entities and paths, and which new point and entity copies which old one.
    struct Copies {
        var created: [CAD.ID] = []
        var points: [CAD.ID: CAD.ID] = [:]
        var entities: [CAD.ID: CAD.ID] = [:]
    }

    /// `copied`, with the maps from old to new, and the internal constraints copied only when `constraints`.
    func copying(_ transform: PlaneTransform,
                 constraints: Bool,
                 in tx: inout CAD.Transaction) throws -> Copies {
        let before = tx.document
        let space = before.modelSpace
        var created: [CAD.ID] = []

        var pointMap: [CAD.ID: CAD.ID] = [:]
        for old in points(in: tx.document).sorted() {
            guard let position = space.points[old]?.position else {
                continue
            }
            let new = tx.allocateID()
            try tx.apply(.addPoint(id: new, CAD.Point(transform.point(position))))
            pointMap[old] = new
        }
        var entityMap: [CAD.ID: CAD.ID] = [:]
        for old in entities.sorted() {
            guard let entity = space.entities[old] else {
                continue
            }
            var copy = entity
            copy.curve = transform.curve(entity.curve.replacingPoints { pointMap[$0] ?? $0 })
            let new = tx.allocateID()
            try tx.apply(.addEntity(id: new, copy))
            entityMap[old] = new
            created.append(new)
        }
        var pathMap: [CAD.ID: CAD.ID] = [:]
        for old in paths.sorted() {
            guard let path = space.paths[old] else {
                continue
            }
            let copy = CAD.Path(segments: path.segments.compactMap { entityMap[$0] }, isClosed: path.isClosed)
            let new = tx.allocateID()
            try tx.apply(.addPath(id: new, copy))
            pathMap[old] = new
            created.append(new)
        }
        let copies = Copies(created: created, points: pointMap, entities: entityMap)
        guard constraints else {
            return copies
        }
        let members = entities.union(paths).union(points(in: before))
        for old in ConstraintPolicy.internalConstraints(members, in: before) {
            var c = space.constraints[old]!
            guard c.kind != .fixed else {
                continue
            }
            c.refs = c.refs.map { pointMap[$0] ?? entityMap[$0] ?? pathMap[$0] ?? $0 }
            guard let kept = ConstraintPolicy.carried(c, in: tx.document) else {
                continue
            }
            try tx.apply(.addConstraint(id: tx.allocateID(), kept))
        }
        return copies
    }
}
