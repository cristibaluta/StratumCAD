import Foundation
import CADModel
import CADSolver

/// `EXTEND` (`EX`): lengthens a line or arc at one end until it meets a boundary edge.
///
/// ```text
/// EXTEND #4 #6 #9 55,0          edges #4 and #6, object #9: the end of #9 nearest to 55,0 runs on to an edge
/// EX #9 55,0                    no edges named: every other drawn object is an edge
/// EXTEND #4 #9 55,0 #10 0,5     two objects, each with its own point
/// ```
///
/// The leading references are the boundary edges, except for the last, which is the object to extend. Each
/// object is followed by a point (coordinates or `#12.end`): the end of the object nearest to it is the end
/// that grows. A line goes on in a straight line, an arc goes on round its own circle (never past the start
/// it began from), and both stop at the first edge they meet. The edge itself is not extended: a line edge
/// must really be where the object arrives. An edge that the end already touches is passed over, so the end
/// goes on to the next one. An arc that is extended keeps its center and the direction it runs.
///
/// What is extended: a line and an arc. A circle has no ends. Points, splines (their crossings are not
/// covered yet) and the segments of a polyline or slot (a path is one object, and moving the end of one
/// segment would break its path record) are refused, and so is an object whose end has no edge in the way.
/// Locked layers cannot be extended.
///
/// The new end is a new point on the edge; the old end point goes when nothing else uses it, and stays
/// when another object shares it (the corner of a rectangle), so the others are not dragged along. The
/// object keeps its ID and nothing else is made, so `createdIDs` is empty. One `EXTEND` is one undo step.
///
/// Constraints (step 9.6): the new end is held on the edge with COINCIDENT; constraints on the old end go
/// with it, and constraints on the object that no longer hold (its length) are removed, which the message
/// says. The others stay.
struct ExtendCommand: CADCommand {
    var spec: CommandSpec {
        CommandSpec(
            name: "EXTEND", aliases: ["EX"], summary: "Extend objects to boundary edges",
            arguments: [
                .init(name: "edge",
                      prompt: "Select boundary edges:",
                      kind: .reference,
                      isRequired: false,
                      repeats: true),
                .init(name: "object",
                      prompt: "Select object to extend:",
                      kind: .reference),
                .init(name: "pick point",
                      prompt: "Specify point near the end to extend:",
                      kind: .point)
            ])
    }

    func run(_ invocation: Invocation, in tx: inout CAD.Transaction) throws -> CommandOutput {
        let input = try BoundaryInput.read(invocation,
                                           command: "EXTEND",
                                           example: "EXTEND #4 #6 55,0",
                                           document: tx.document)
        let before = tx.document
        var messages: [String] = []
        for target in input.targets {
            let message = try extend(target, edges: input.edges, solver: invocation.solver, before: before, in: &tx)
            messages.append(message)
        }
        return CommandOutput(messages: messages)
    }

    // MARK: one object

    private func extend(_ target: BoundaryInput.Target,
                        edges: BoundaryEdges,
                        solver: any ConstraintSolver,
                        before: CAD.Document,
                        in tx: inout CAD.Transaction) throws -> String {
        let document = tx.document
        let space = document.modelSpace
        let tolerances = document.header.tolerances
        let id = target.entity
        let range = target.token.range

        guard let entity = space.entities[id] else {
            throw CommandError("there is no object #\(id)", range: range)
        }
        let ends: (start: CAD.ID, end: CAD.ID)
        switch entity.curve {
        case let .line(s, e):
            ends = (s, e)
        case let .arc(_, s, e, _):
            ends = (s, e)
        case .circle:
            throw CommandError("#\(id) is a circle, which has no ends to extend", range: range)
        case .point:
            throw CommandError("#\(id) is a point, which has nothing to extend", range: range)
        case .spline:
            throw CommandError("EXTEND does not extend splines yet: crossings with a spline are not covered",
                               range: range)
        case .text:
            throw CommandError("#\(id) is text, which has nothing to extend", range: range)
        case .raw:
            throw CommandError("#\(id) is a record the library does not understand, so EXTEND cannot use it",
                               range: range)
        }
        guard let shape = entity.curve.primitive(position: { document.position(of: $0) }) else {
            throw CommandError("a point of #\(id) is missing", range: range)
        }
        let list = edges.edges(excluding: id, in: document)
        guard !list.isEmpty else {
            throw CommandError("there is no boundary edge to extend #\(id) to", range: range)
        }

        // The end nearest to the point grows.
        let fromEnd = shape.nearest(to: target.pick).parameter >= 0.5
        let endName = fromEnd ? "end" : "start"

        // The way the object would go on: a line as a long segment, an arc as the rest of its circle.
        let ray: CAD.Primitive
        switch shape {
        case let .line(start, end):
            var box = shape.bounds
            for edge in list {
                box = box.union(edge.shape.bounds)
            }
            let reach = box.size.length + 1
            let along = (end - start) / (end - start).length
            let origin = fromEnd ? end : start
            let direction = fromEnd ? along : along * -1.0
            ray = .line(start: origin, end: origin + direction * reach)
        case let .arc(center, radius, startAngle, sweep):
            let turn: Double = sweep >= 0 ? 1 : -1
            let free = 2 * Double.pi - abs(sweep)
            if fromEnd {
                ray = .arc(center: center, radius: radius, startAngle: startAngle + sweep, sweep: turn * free)
            } else {
                ray = .arc(center: center, radius: radius, startAngle: startAngle, sweep: -turn * free)
            }
        default:
            throw CommandError("#\(id) cannot be extended", range: range)
        }

        // The first edge it meets, not counting the end itself or the way back to where it began.
        let rayLength = ray.length
        var best: (parameter: Double, point: SIMD2<Double>, edge: CAD.ID)? = nil
        for edge in list {
            guard let found = ray.intersections(with: edge.shape, tolerances: tolerances) else {
                continue
            }
            for hit in found.points {
                let distance = rayLength * hit.parameterA
                guard distance > tolerances.join, rayLength - distance > tolerances.join else {
                    continue
                }
                if let current = best, current.parameter <= hit.parameterA {
                    continue
                }
                best = (hit.parameterA, hit.point, edge.id)
            }
        }
        guard let meet = best else {
            throw CommandError("no boundary edge is in the way of the \(endName) of #\(id), so it cannot be extended",
                               range: range)
        }

        // An arc's new end stays on its circle.
        var position = meet.point
        if case let .arc(center, radius, _, _) = shape, let outward = (position - center).normalized {
            position = center + outward * radius
        }
        let new = tx.allocateID()
        try tx.apply(.addPoint(id: new, CAD.Point(position)))
        var changed = entity
        switch entity.curve {
        case let .line(s, e):
            if fromEnd {
                changed.curve = .line(start: s, end: new)
            } else {
                changed.curve = .line(start: new, end: e)
            }
        case let .arc(center, s, e, ccw):
            if fromEnd {
                changed.curve = .arc(center: center, start: s, end: new, ccw: ccw)
            } else {
                changed.curve = .arc(center: center, start: new, end: e, ccw: ccw)
            }
        default:
            break
        }
        try tx.apply(.setEntity(id: id, changed))
        let gone = tx.document
        var removed = try ConstraintPolicy.removeBroken(on: [id], in: &tx)
        removed += try tx.removeUnusedPoints([fromEnd ? ends.end : ends.start])
        ConstraintPolicy.addSkippingRefused([CAD.Constraint(.coincident, refs: [new, meet.edge])],
                                            solver: solver,
                                            before: before,
                                            in: &tx)
        return "Extended the \(endName) of #\(id) to #\(meet.edge)"
            + ConstraintPolicy.removedNote(removed.sorted(), in: gone)
    }
}
