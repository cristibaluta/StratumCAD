import Foundation
import CADModel

/// The objects that `TRIM` cuts at and `EXTEND` runs up to.
///
/// They are the leading `#12` references of the command, or none at all: with none, every line, circle and arc
/// that is drawn (not hidden, and not on a hidden or frozen layer) is a boundary edge. Edges named in the
/// command are used even when they are hidden. Locked layers are fine, since an edge is not changed. A path
/// (`PLINE`, `SLOT`) named by one of its segments gives all of its segments. Points, splines and raw records
/// are refused when they are named, and left out when every object is an edge.
struct BoundaryEdges {
    /// One edge: the object and its shape.
    struct Edge {
        var id: CAD.ID
        var shape: CAD.Primitive
    }

    /// The objects named in the command, or nil when every drawn line, circle and arc is an edge.
    private var named: Set<CAD.ID>?

    private init(named: Set<CAD.ID>?) {
        self.named = named
    }

    /// Reads `count` edges from the cursor. A count of zero makes every drawn object an edge.
    static func read(count: Int,
                     from cursor: inout ArgumentCursor,
                     command: String,
                     document: CAD.Document) throws -> BoundaryEdges {
        guard count > 0 else {
            return BoundaryEdges(named: nil)
        }
        let space = document.modelSpace
        let set = try ObjectSet.read(count: count, from: &cursor, command: command, document: document)
        for id in set.entities.sorted() {
            guard let entity = space.entities[id] else {
                continue
            }
            let range = set.tokenOf[id]?.range
            switch entity.curve {
            case .line, .circle, .arc:
                break
            case .point:
                throw CommandError("#\(id) is a point, which cannot be a boundary edge", range: range)
            case .spline:
                throw CommandError("\(command) cannot use the spline #\(id) as a boundary edge: "
                                   + "intersections with a spline are not covered yet", range: range)
            case .text:
                throw CommandError("#\(id) is text, which cannot be a boundary edge", range: range)
            case .raw:
                throw CommandError("#\(id) is a record the library does not understand, so \(command) cannot use it",
                                   range: range)
            }
        }
        return BoundaryEdges(named: set.entities)
    }

    /// The edges as shapes, in ascending ID order. The object being changed is never an edge for itself.
    func edges(excluding target: CAD.ID, in document: CAD.Document) -> [Edge] {
        let space = document.modelSpace
        var out: [Edge] = []
        for id in space.entities.keys.sorted() where id != target {
            guard let entity = space.entities[id] else {
                continue
            }
            if let named {
                guard named.contains(id) else {
                    continue
                }
            } else {
                guard entity.isVisible,
                      let layer = document.tables.layers[entity.layer],
                      !layer.isHidden,
                      !layer.isFrozen else {
                    continue
                }
            }
            switch entity.curve {
            case .line, .circle, .arc:
                if let shape = entity.curve.primitive(position: { document.position(of: $0) }) {
                    out.append(Edge(id: id, shape: shape))
                }
            default:
                continue
            }
        }
        return out
    }
}

/// What `TRIM` and `EXTEND` read from their text, which has the same shape:
///
/// ```text
/// TRIM #4 #6 #9 30,5            edges #4 and #6, object #9, the point 30,5 says which part
/// TRIM #9 30,5                  no edges named: every other drawn object is an edge
/// EXTEND #4 #6 #9 30,5 #10 5,5  two objects, each with its own point
/// ```
///
/// The leading references are the edges, except for the last one, which is the first object. Each object is
/// followed by its point, so one command can work on several objects. The point is a position, written as
/// coordinates or as `#12.end`; a bare `#12` after an object would be read as one more object.
struct BoundaryInput {
    struct Target {
        var entity: CAD.ID
        var token: CommandToken
        /// The point that picks the part to trim, or the end to extend.
        var pick: SIMD2<Double>
    }

    var edges: BoundaryEdges
    var targets: [Target]

    static func read(_ invocation: Invocation,
                     command: String,
                     example: String,
                     document: CAD.Document) throws -> BoundaryInput {
        var cursor = invocation.cursor()
        let leading = ObjectSet.leadingCount(in: cursor, reserving: 1)
        guard leading > 0 else {
            throw cursor.error("\(command) needs boundary edges (or none), an object and a point, such as \(example)")
        }
        let edges = try BoundaryEdges.read(count: leading - 1, from: &cursor, command: command, document: document)

        var targets: [Target] = []
        while let next = cursor.peek() {
            let token = next.token
            let object = try ObjectSet.read(count: 1, from: &cursor, command: command, document: document)
            guard object.paths.isEmpty, object.entities.count == 1, let id = object.entities.first else {
                throw cursor.error("\(command) does not work on the segments of a polyline or slot yet; "
                                   + "a path is one object with its path record", at: token)
            }
            try object.rejectLocked(in: document)
            try object.rejectRaw(command: command, in: document)
            let pick = try cursor.point("pick point", base: nil, in: document)
            targets.append(Target(entity: id, token: token, pick: pick.position))
        }
        return BoundaryInput(edges: edges, targets: targets)
    }
}

extension CAD.Transaction {
    /// Removes the points among `candidates` that no object uses any more, with the constraints that refer to
    /// them (step 9.6: the end that was cut off takes its constraints with it). A point that an object still
    /// uses stays. Returns the IDs of the constraints removed.
    @discardableResult
    mutating func removeUnusedPoints(_ candidates: [CAD.ID]) throws -> [CAD.ID] {
        let space = document.modelSpace
        var used = Set<CAD.ID>()
        for entity in space.entities.values {
            used.formUnion(entity.curve.pointIDs)
        }
        let gone = Set(candidates.filter { !used.contains($0) && space.points[$0] != nil })
        let dropped = ConstraintPolicy.constraints(touching: gone, in: document)
        for id in dropped {
            try apply(.removeConstraint(id: id))
        }
        for id in gone.sorted() {
            try apply(.removePoint(id: id))
        }
        return dropped
    }
}
