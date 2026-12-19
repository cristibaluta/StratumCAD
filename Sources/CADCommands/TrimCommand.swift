import Foundation
import CADModel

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
/// in the order along the object, then the new piece of a split. `createdIDs` lists the new piece. The
/// constraint policy of the specification (keep the constraints on what is left, constrain the new ends to
/// the edge) arrives with phase 9. One `TRIM` is one undo step.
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
        var messages: [String] = []
        var created: [CAD.ID] = []
        for target in input.targets {
            let result = try trim(target, edges: input.edges, in: &tx)
            messages.append(result.message)
            created.append(contentsOf: result.created)
        }
        return CommandOutput(messages: messages, createdIDs: created)
    }

    // MARK: one object

    private func trim(_ target: BoundaryInput.Target,
                      edges: BoundaryEdges,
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
        var cuts: [Double] = []
        for edge in list {
            guard let found = shape.intersections(with: edge.shape, tolerances: tolerances) else {
                continue
            }
            for hit in found.points {
                cuts.append(hit.parameterA)
            }
            for overlap in found.overlaps {
                cuts.append(overlap.startParameterA)
                cuts.append(overlap.endParameterA)
            }
        }
        let pickParameter = shape.nearest(to: target.pick).parameter
        let slack = tolerances.join / shape.length

        func addPoint(at parameter: Double, in tx: inout CAD.Transaction) throws -> CAD.ID {
            let new = tx.allocateID()
            try tx.apply(.addPoint(id: new, CAD.Point(shape.point(at: parameter))))
            return new
        }

        if case let .circle(center, _) = entity.curve {
            // The crossings, once each, as parameters in [0, 1).
            var around: [Double] = []
            for cut in cuts.map({ $0 - $0.rounded(.down) }).sorted() {
                if let last = around.last, cut - last <= slack {
                    continue
                }
                around.append(cut)
            }
            if around.count >= 2, let first = around.first, let last = around.last, first + 1 - last <= slack {
                around.removeLast()
            }
            guard around.count >= 2 else {
                throw CommandError("a circle needs two crossings with boundary edges to be trimmed, "
                                   + "#\(id) has \(around.count)", range: range)
            }
            // The part that goes runs counter-clockwise from the last crossing before the pick to the next.
            var before = around.count - 1
            for (index, cut) in around.enumerated() where cut <= pickParameter {
                before = index
            }
            let after = (before + 1) % around.count
            let start = try addPoint(at: around[after], in: &tx)
            let end = try addPoint(at: around[before], in: &tx)
            var changed = entity
            changed.curve = .arc(center: center, start: start, end: end, ccw: true)
            try tx.apply(.setEntity(id: id, changed))
            return ("Trimmed the circle #\(id) into an arc", [])
        }

        // A line or arc: the crossings strictly inside it, once each.
        var inner: [Double] = []
        for cut in cuts.sorted() where cut > slack && cut < 1 - slack {
            if let last = inner.last, cut - last <= slack {
                continue
            }
            inner.append(cut)
        }
        guard !inner.isEmpty else {
            throw CommandError("#\(id) does not cross any boundary edge, so there is nothing to trim it at",
                               range: range)
        }
        let ends: (start: CAD.ID, end: CAD.ID)
        switch entity.curve {
        case let .line(s, e):
            ends = (s, e)
        case let .arc(_, s, e, _):
            ends = (s, e)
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
        let index = inner.filter { $0 < pickParameter }.count
        let low = index == 0 ? 0.0 : inner[index - 1]
        let high = index == inner.count ? 1.0 : inner[index]

        var changed = entity
        var created: [CAD.ID] = []
        var unused: [CAD.ID] = []
        let message: String
        if index == 0 {
            let new = try addPoint(at: high, in: &tx)
            changed.curve = piece(new, ends.end)
            try tx.apply(.setEntity(id: id, changed))
            unused.append(ends.start)
            message = "Trimmed #\(id) at its start"
        } else if index == inner.count {
            let new = try addPoint(at: low, in: &tx)
            changed.curve = piece(ends.start, new)
            try tx.apply(.setEntity(id: id, changed))
            unused.append(ends.end)
            message = "Trimmed #\(id) at its end"
        } else {
            let first = try addPoint(at: low, in: &tx)
            let second = try addPoint(at: high, in: &tx)
            changed.curve = piece(ends.start, first)
            try tx.apply(.setEntity(id: id, changed))
            var rest = entity
            rest.curve = piece(second, ends.end)
            let restID = tx.allocateID()
            try tx.apply(.addEntity(id: restID, rest))
            created.append(restID)
            message = "Trimmed #\(id) in the middle: it is split into #\(id) and #\(restID)"
        }
        try tx.removeUnusedPoints(unused)
        return (message, created)
    }
}
