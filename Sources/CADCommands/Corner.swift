import Foundation
import CADModel
import CADSolver

/// A line that `FILLET` or `CHAMFER` works on, with the point that says which part of it is kept.
struct CornerLine {
    var id: CAD.ID
    var token: CommandToken
    var entity: CAD.Entity
    var start: CAD.ID
    var end: CAD.ID
    var startPosition: SIMD2<Double>
    var endPosition: SIMD2<Double>
    /// A point on the side of the corner that stays.
    var pick: SIMD2<Double>

    /// Reads `#12` and the point that follows it. Only a line that is not part of a polyline or slot, and not on a
    /// locked layer, is accepted.
    static func read(from cursor: inout ArgumentCursor,
                     command: String,
                     document: CAD.Document) throws -> CornerLine {
        guard let token = cursor.peek()?.token else {
            throw cursor.error("\(command) needs two lines, each followed by a point on the part to keep")
        }
        let object = try ObjectSet.read(count: 1, from: &cursor, command: command, document: document)
        guard object.paths.isEmpty, let id = object.entities.first else {
            throw cursor.error("\(command) does not work on the segments of a polyline or slot yet; "
                               + "a path is one object with its path record", at: token)
        }
        try object.rejectLocked(in: document)
        guard let entity = document.modelSpace.entities[id],
              case let .line(start, end) = entity.curve else {
            throw cursor.error("\(command) works on lines, and #\(id) is not one (arcs and circles are not covered yet)",
                               at: token)
        }
        guard let startPosition = document.position(of: start),
              let endPosition = document.position(of: end) else {
            throw cursor.error("a point of #\(id) is missing", at: token)
        }
        let pick = try cursor.point("point on the part to keep", base: nil, in: document)
        return CornerLine(id: id,
                          token: token,
                          entity: entity,
                          start: start,
                          end: end,
                          startPosition: startPosition,
                          endPosition: endPosition,
                          pick: pick.position)
    }

    /// True when the end of the line that lies in `direction` from `meet` is its end point.
    func farIsEnd(from meet: SIMD2<Double>, direction: SIMD2<Double>) -> Bool {
        (endPosition - meet).dot(direction) >= (startPosition - meet).dot(direction)
    }

    /// Throws when the part that is kept does not reach beyond `tangent`, which is where it will start.
    func requireReach(past tangent: SIMD2<Double>,
                      from meet: SIMD2<Double>,
                      direction: SIMD2<Double>,
                      tolerance: Double) throws {
        let far = farIsEnd(from: meet, direction: direction) ? endPosition : startPosition
        guard (far - tangent).dot(direction) > tolerance else {
            throw CommandError("#\(id) is too short for that size: the part to keep ends before the new corner starts",
                               range: token.range)
        }
    }
}

/// Where two lines meet, and the directions of the parts that are kept.
struct Corner {
    /// The crossing of the two lines, extended as far as needed.
    var meet: SIMD2<Double>
    /// Unit vectors from `meet` along the part of each line that is kept.
    var directionA: SIMD2<Double>
    var directionB: SIMD2<Double>
    /// The angle between the two kept parts, between 0 and a half turn.
    var angle: Double

    init(_ a: CornerLine, _ b: CornerLine, tolerances: CAD.Tolerances) throws {
        let da = a.endPosition - a.startPosition
        let db = b.endPosition - b.startPosition
        let lengthA = da.length
        let lengthB = db.length
        let denominator = da.cross(db)
        guard abs(denominator) > tolerances.angle * lengthA * lengthB else {
            throw CommandError("#\(a.id) and #\(b.id) are parallel, so they have no corner", range: b.token.range)
        }
        let t = (b.startPosition - a.startPosition).cross(db) / denominator
        let crossing = a.startPosition + da * t

        let unitA = da / lengthA
        let unitB = db / lengthB
        let sideA = (a.pick - crossing).dot(unitA)
        let sideB = (b.pick - crossing).dot(unitB)
        guard abs(sideA) > tolerances.join else {
            throw CommandError("the point given for #\(a.id) is on the corner, so it does not say which part to keep",
                               range: a.token.range)
        }
        guard abs(sideB) > tolerances.join else {
            throw CommandError("the point given for #\(b.id) is on the corner, so it does not say which part to keep",
                               range: b.token.range)
        }
        let keptA = sideA > 0 ? unitA : unitA * -1.0
        let keptB = sideB > 0 ? unitB : unitB * -1.0

        meet = crossing
        directionA = keptA
        directionB = keptB
        angle = acos(Swift.min(1, Swift.max(-1, keptA.dot(keptB))))
    }
}

extension CAD.Transaction {
    /// Gives the line `point` in place of its end that is nearest to the corner, and returns that old end.
    mutating func replaceNearEnd(of line: CornerLine,
                                 meet: SIMD2<Double>,
                                 direction: SIMD2<Double>,
                                 with point: CAD.ID) throws -> CAD.ID {
        var changed = line.entity
        let old: CAD.ID
        if line.farIsEnd(from: meet, direction: direction) {
            changed.curve = .line(start: point, end: line.end)
            old = line.start
        } else {
            changed.curve = .line(start: line.start, end: point)
            old = line.end
        }
        try apply(.setEntity(id: line.id, changed))
        return old
    }

    /// Both lines end at their crossing, which is one new point they share: a corner with no rounding. Returns
    /// the old ends, for `finishCorner`.
    mutating func makeSharpCorner(_ a: CornerLine, _ b: CornerLine, corner: Corner) throws -> [CAD.ID] {
        let join = document.header.tolerances.join
        try a.requireReach(past: corner.meet, from: corner.meet, direction: corner.directionA, tolerance: join)
        try b.requireReach(past: corner.meet, from: corner.meet, direction: corner.directionB, tolerance: join)
        let point = allocateID()
        try apply(.addPoint(id: point, CAD.Point(corner.meet)))
        let oldA = try replaceNearEnd(of: a, meet: corner.meet, direction: corner.directionA, with: point)
        let oldB = try replaceNearEnd(of: b, meet: corner.meet, direction: corner.directionB, with: point)
        return [oldA, oldB]
    }

    /// The constraint policy of FILLET and CHAMFER (step 9.6), after the lines `a` and `b` got new ends: the
    /// constraints on them that no longer hold (their lengths) are removed, the old ends go with theirs, and
    /// `adding` (tangency and the driving size) is added, leaving out what the solver refuses. Returns the
    /// note for the message about what was removed.
    mutating func finishCorner(_ a: CornerLine,
                               _ b: CornerLine,
                               oldEnds: [CAD.ID],
                               adding: [CAD.Constraint],
                               solver: any ConstraintSolver,
                               before: CAD.Document) throws -> String {
        let gone = document
        var removed = try ConstraintPolicy.removeBroken(on: [a.id, b.id], in: &self)
        removed += try removeUnusedPoints(oldEnds)
        ConstraintPolicy.addSkippingRefused(adding, solver: solver, before: before, in: &self)
        return ConstraintPolicy.removedNote(removed.sorted(), in: gone)
    }
}
