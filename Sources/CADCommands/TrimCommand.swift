import Foundation
import CADModel
import CADSolver

/// `TRIM` (`TR`): cuts away the part of an object that lies between boundary edges, on the side of a point.
///
/// ```text
/// TRIM #4 #6 #9 30,5            edges #4 and #6, object #9: the part of #9 around 30,5 goes
/// TR #9 30,5                    no edges named: every other drawn object is an edge
/// TRIM #4 #9 30,5 #10 5,5       two objects, each with its own point
/// ```
///
/// The leading references are the boundary edges, except for the last, which is the object to trim. Each
/// object is followed by a point (coordinates or `#12.end`): the part of the object nearest to it is the part
/// that goes. The part is bounded by the nearest crossings with the edges on each side, or by the end of the
/// object where there is no crossing on that side. Where the object touches an edge only at its end, that
/// is not a crossing.
///
/// What is trimmed: a line, an arc, and a circle. A line or arc loses its end part (it gets a new end point
/// on the edge), or, when the part is between two crossings, it is split in two: the first piece keeps the
/// object and the second is a new object with the same layer, color, linetype and lineweight. A circle needs
/// two crossings and becomes the arc that is left, running counter-clockwise from the second crossing round
/// to the first. An object that does not cross an edge is refused, and so are points, splines (their
/// crossings are not covered yet) and the segments of a polyline or slot (a path is one object, and trimming
/// part of it would break its path record). Locked layers cannot be trimmed.
///
/// The new end points are new points; an old end point that nothing else uses goes, one that another object
/// shares (the corner of a rectangle) stays with that object. IDs come out in a fixed order: the new points
/// in the order along the object, then the new piece of a split. `createdIDs` lists the new piece. One
/// `TRIM` is one undo step.
///
/// Constraints (step 9.6): each new end is held on its edge with COINCIDENT, and the two pieces of a split
/// line stay COLLINEAR (the pieces of an arc share its center), and the second piece gets copies of the
/// constraints of the original that hold on it, except FIXED. Constraints on what is left that still hold
/// stay; those that no longer hold (a length that was cut) are removed, which the message says. Those the
/// solver refuses (already implied) are left out.
struct TrimCommand: CADCommand {
    var spec: CommandSpec {
        CommandSpec(
            name: "TRIM", aliases: ["TR"], summary: "Trim objects at boundary edges",
            arguments: [
                .init(name: "edge",
                      prompt: "Select cutting edges:",
                      kind: .reference,
                      isRequired: false,
                      repeats: true),
                .init(name: "object",
                      prompt: "Select object to trim:",
                      kind: .reference),
                .init(name: "pick point",
                      prompt: "Specify point on the part to trim:",
                      kind: .point)
            ])
    }

    func run(_ invocation: Invocation, in tx: inout CAD.Transaction) throws -> CommandOutput {
        let input = try BoundaryInput.read(invocation,
                                           command: "TRIM",
                                           example: "TRIM #4 #6 10,5",
                                           document: tx.document)
        let before = tx.document
        var messages: [String] = []
        var created: [CAD.ID] = []
        for target in input.targets {
            let result = try trim(target, edges: input.edges, solver: invocation.solver, before: before, in: &tx)
            messages.append(result.message)
            created.append(contentsOf: result.created)
        }
        return CommandOutput(messages: messages, createdIDs: created)
    }

    // MARK: one object

    private func trim(_ target: BoundaryInput.Target,
                      edges: BoundaryEdges,
                      solver: any ConstraintSolver,
                      before: CAD.Document,
                      in tx: inout CAD.Transaction) throws -> (message: String, created: [CAD.ID]) {
        let document = tx.document
        let space = document.modelSpace
        let tolerances = document.header.tolerances
        let id = target.entity
        let range = target.token.range

        guard let entity = space.entities[id] else {
            throw CommandError("there is no object #\(id)", range: range)
        }
        switch entity.curve {
        case .line, .arc, .circle:
            break
        case .point:
            throw CommandError("#\(id) is a point, which has nothing to trim", range: range)
        case .spline:
            throw CommandError("TRIM does not trim splines yet: crossings with a spline are not covered", range: range)
        case .text:
            throw CommandError("#\(id) is text, which has nothing to trim", range: range)
        case .raw:
            throw CommandError("#\(id) is a record the library does not understand, so TRIM cannot use it",
                               range: range)
        }
        guard let shape = entity.curve.primitive(position: { document.position(of: $0) }) else {
            throw CommandError("a point of #\(id) is missing", range: range)
        }

        let list = edges.edges(excluding: id, in: document)
        guard !list.isEmpty else {
            throw CommandError("there is no boundary edge to trim #\(id) at", range: range)
        }
        // Each crossing with the edge that makes it, for the constraint that keeps the new end there.
        var cuts: [(parameter: Double, edge: CAD.ID)] = []
        for edge in list {
            guard let found = shape.intersections(with: edge.shape, tolerances: tolerances) else {
                continue
            }
            for hit in found.points {
                cuts.append((hit.parameterA, edge.id))
            }
            for overlap in found.overlaps {
                cuts.append((overlap.startParameterA, edge.id))
                cuts.append((overlap.endParameterA, edge.id))
            }
        }
        cuts.sort { $0.parameter < $1.parameter || ($0.parameter == $1.parameter && $0.edge < $1.edge) }
        let pickParameter = shape.nearest(to: target.pick).parameter
        let slack = tolerances.join / shape.length

        // The new ends, each with the edge it lies on.
        var ends: [(point: CAD.ID, edge: CAD.ID)] = []
        func addPoint(at cut: (parameter: Double, edge: CAD.ID), in tx: inout CAD.Transaction) throws -> CAD.ID {
            let new = tx.allocateID()
            try tx.apply(.addPoint(id: new, CAD.Point(shape.point(at: cut.parameter))))
            ends.append((new, cut.edge))
            return new
        }
        func keepConstraints(extra: [CAD.Constraint], unused: [CAD.ID], in tx: inout CAD.Transaction) throws -> String {
            let gone = tx.document
            var removed = try ConstraintPolicy.removeBroken(on: [id], in: &tx)
            removed += try tx.removeUnusedPoints(unused)
            let wanted = ends.map { CAD.Constraint(.coincident, refs: [$0.point, $0.edge]) } + extra
            ConstraintPolicy.addSkippingRefused(wanted, solver: solver, before: before, in: &tx)
            return ConstraintPolicy.removedNote(removed.sorted(), in: gone)
        }

        if case let .circle(center, _) = entity.curve {
            // The crossings, once each, as parameters in [0, 1).
            var around: [(parameter: Double, edge: CAD.ID)] = []
            for cut in cuts.map({ ($0.parameter - $0.parameter.rounded(.down), $0.edge) })
                .sorted(by: { $0.0 < $1.0 }) {
                if let last = around.last, cut.0 - last.parameter <= slack {
                    continue
                }
                around.append(cut)
            }
            if around.count >= 2, let first = around.first, let last = around.last,
               first.parameter + 1 - last.parameter <= slack {
                around.removeLast()
            }
            guard around.count >= 2 else {
                throw CommandError("a circle needs two crossings with boundary edges to be trimmed, "
                                   + "#\(id) has \(around.count)", range: range)
            }
            // The part that goes runs counter-clockwise from the last crossing before the pick to the next.
            var beforePick = around.count - 1
            for (index, cut) in around.enumerated() where cut.parameter <= pickParameter {
                beforePick = index
            }
            let after = (beforePick + 1) % around.count
            let start = try addPoint(at: around[after], in: &tx)
            let end = try addPoint(at: around[beforePick], in: &tx)
            var changed = entity
            changed.curve = .arc(center: center, start: start, end: end, ccw: true)
            try tx.apply(.setEntity(id: id, changed))
            let note = try keepConstraints(extra: [], unused: [], in: &tx)
            return ("Trimmed the circle #\(id) into an arc" + note, [])
        }

        // A line or arc: the crossings strictly inside it, once each.
        var inner: [(parameter: Double, edge: CAD.ID)] = []
        for cut in cuts where cut.parameter > slack && cut.parameter < 1 - slack {
            if let last = inner.last, cut.parameter - last.parameter <= slack {
                continue
            }
            inner.append(cut)
        }
        guard !inner.isEmpty else {
            throw CommandError("#\(id) does not cross any boundary edge, so there is nothing to trim it at",
                               range: range)
        }
        let old: (start: CAD.ID, end: CAD.ID)
        switch entity.curve {
        case let .line(s, e):
            old = (s, e)
        case let .arc(_, s, e, _):
            old = (s, e)
        default:
            throw CommandError("#\(id) cannot be trimmed", range: range)
        }
        func piece(_ start: CAD.ID, _ end: CAD.ID) -> CAD.Curve {
            if case let .arc(center, _, _, ccw) = entity.curve {
                return .arc(center: center, start: start, end: end, ccw: ccw)
            }
            return .line(start: start, end: end)
        }

        // The part that goes lies between two neighbouring bounds of 0, the crossings and 1.
        let index = inner.filter { $0.parameter < pickParameter }.count

        var changed = entity
        var created: [CAD.ID] = []
        var unused: [CAD.ID] = []
        let message: String
        var extra: [CAD.Constraint] = []
        if index == 0 {
            let new = try addPoint(at: inner[index], in: &tx)
            changed.curve = piece(new, old.end)
            try tx.apply(.setEntity(id: id, changed))
            unused.append(old.start)
            message = "Trimmed #\(id) at its start"
        } else if index == inner.count {
            let new = try addPoint(at: inner[index - 1], in: &tx)
            changed.curve = piece(old.start, new)
            try tx.apply(.setEntity(id: id, changed))
            unused.append(old.end)
            message = "Trimmed #\(id) at its end"
        } else {
            let first = try addPoint(at: inner[index - 1], in: &tx)
            let second = try addPoint(at: inner[index], in: &tx)
            changed.curve = piece(old.start, first)
            try tx.apply(.setEntity(id: id, changed))
            var rest = entity
            rest.curve = piece(second, old.end)
            let restID = tx.allocateID()
            try tx.apply(.addEntity(id: restID, rest))
            created.append(restID)
            message = "Trimmed #\(id) in the middle: it is split into #\(id) and #\(restID)"
            var isLine = false
            if case .line = changed.curve {
                isLine = true
            }
            extra = Self.splitConstraints(of: id, into: restID, line: isLine, in: tx.document)
        }
        let note = try keepConstraints(extra: extra, unused: unused, in: &tx)
        return (message + note, created)
    }

    /// For a line or arc split in two: the second piece lies on the line of the first (arcs share their
    /// center already) and gets a copy of each constraint of the original that holds on it, except FIXED
    /// (step 9.6: constraints stay on the surviving parts). Those the solver refuses are left out later.
    private static func splitConstraints(of id: CAD.ID,
                                         into rest: CAD.ID,
                                         line: Bool,
                                         in document: CAD.Document) -> [CAD.Constraint] {
        var out: [CAD.Constraint] = []
        if line {
            out.append(CAD.Constraint(.collinear, refs: [id, rest]))
        }
        for cid in ConstraintPolicy.constraints(touching: [id], in: document) {
            var c = document.modelSpace.constraints[cid]!
            guard c.kind != .fixed else {
                continue
            }
            c.refs = c.refs.map { $0 == id ? rest : $0 }
            if CAD.ConstraintCheck.holds(c, in: document, tolerance: ConstraintPolicy.tolerance) {
                out.append(c)
            }
        }
        return out
    }
}
