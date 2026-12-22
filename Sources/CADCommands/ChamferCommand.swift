import Foundation
import CADModel

/// `CHAMFER` (`CHA`): cuts the corner of two lines with a straight line.
///
/// ```text
/// CHAMFER 8 #4 20,0 #6 60,30        8 from the corner along each line
/// CHA 12 6 #4 20,0 #6 60,30         12 along the first line, 6 along the second
/// CHAMFER 0 #4 20,0 #6 60,30        distance 0: the two lines are cut or extended to meet in a sharp corner
/// ```
///
/// One distance is used for both lines, two distances are the first for the first line and the second for
/// the second line. A distance is measured from the corner, which is where the two lines cross when they are
/// taken as infinite, so the lines may cross, meet, or fall short of each other. Each line is followed by a
/// point (coordinates or `#12.end`) on the part of it that stays. Each line is cut back or extended to its
/// distance, and the chamfer is a new line with the layer, color, linetype and lineweight of the first line;
/// `createdIDs` lists it.
///
/// Distances are 0 or more; two distances of 0 make no chamfer and are a sharp corner, as FILLET with
/// radius 0 is. A distance of 0 for one line only starts the chamfer at the corner on that line. A line that is
/// too short for its distance, a chamfer shorter than the join tolerance, parallel lines, a point on the
/// corner, the same line twice, locked layers, arcs, circles, splines and the segments of a polyline or slot
/// are refused (arcs and paths are not covered yet).
///
/// The ends that change are new points, with the same rules for the old ends as FILLET. IDs come out in a fixed
/// order: the new end of the first line, the new end of the second, then the chamfer. One `CHAMFER` is one undo
/// step.
///
/// Constraints (step 9.6): the chamfer shares its end points with the lines, so it stays joined to them, and
/// it gets a driving ALIGNED distance that holds its length. Constraints on the lines that no longer hold
/// (their lengths) are removed, which the message says; a size the solver refuses (already implied) is left
/// out.
struct ChamferCommand: CADCommand {
    var spec: CommandSpec {
        CommandSpec(
            name: "CHAMFER", aliases: ["CHA"], summary: "Cut the corner of two lines",
            arguments: [
                .init(name: "distance",
                      prompt: "Specify chamfer distance:",
                      kind: .length),
                .init(name: "second distance",
                      prompt: "Specify second chamfer distance:",
                      kind: .length,
                      isRequired: false),
                .init(name: "first object",
                      prompt: "Select first line:",
                      kind: .reference),
                .init(name: "first point",
                      prompt: "Specify point on the part to keep:",
                      kind: .point),
                .init(name: "second object",
                      prompt: "Select second line:",
                      kind: .reference),
                .init(name: "second point",
                      prompt: "Specify point on the part to keep:",
                      kind: .point)
            ])
    }

    func run(_ invocation: Invocation, in tx: inout CAD.Transaction) throws -> CommandOutput {
        let document = tx.document
        let tolerances = document.header.tolerances

        var cursor = invocation.cursor()
        let firstToken = cursor.peek()?.token
        let first = try cursor.length("distance")
        var second = first
        var secondToken = firstToken
        if let next = cursor.peek(), cursor.nextIsNumeric {
            secondToken = next.token
            second = try cursor.length("second distance")
        }
        guard first.isFinite, first >= 0 else {
            throw cursor.error("a distance must be 0 or more, got \(NumberText.format(first))", at: firstToken)
        }
        guard second.isFinite, second >= 0 else {
            throw cursor.error("a distance must be 0 or more, got \(NumberText.format(second))", at: secondToken)
        }
        let a = try CornerLine.read(from: &cursor, command: "CHAMFER", document: document)
        let b = try CornerLine.read(from: &cursor, command: "CHAMFER", document: document)
        try cursor.expectEnd()
        guard a.id != b.id else {
            throw CommandError("CHAMFER needs two different lines, but #\(a.id) is named twice", range: b.token.range)
        }
        let corner = try Corner(a, b, tolerances: tolerances)

        if first == 0 && second == 0 {
            let old = try tx.makeSharpCorner(a, b, corner: corner)
            let note = try tx.finishCorner(a, b, oldEnds: old, adding: [], solver: invocation.solver, before: document)
            return CommandOutput(messages: ["Joined #\(a.id) and #\(b.id) in a sharp corner" + note])
        }

        let endA = corner.meet + corner.directionA * first
        let endB = corner.meet + corner.directionB * second
        guard endA.distance(to: endB) > tolerances.join else {
            throw CommandError("the chamfer would be shorter than the join tolerance", range: b.token.range)
        }
        try a.requireReach(past: endA, from: corner.meet, direction: corner.directionA, tolerance: tolerances.join)
        try b.requireReach(past: endB, from: corner.meet, direction: corner.directionB, tolerance: tolerances.join)

        let pointA = tx.allocateID()
        try tx.apply(.addPoint(id: pointA, CAD.Point(endA)))
        let pointB = tx.allocateID()
        try tx.apply(.addPoint(id: pointB, CAD.Point(endB)))
        let oldA = try tx.replaceNearEnd(of: a, meet: corner.meet, direction: corner.directionA, with: pointA)
        let oldB = try tx.replaceNearEnd(of: b, meet: corner.meet, direction: corner.directionB, with: pointB)

        var line = a.entity
        line.curve = .line(start: pointA, end: pointB)
        let lineID = tx.allocateID()
        try tx.apply(.addEntity(id: lineID, line))
        let size = CAD.Constraint.Dimension(value: endA.distance(to: endB), labelPosition: (endA + endB) / 2)
        let note = try tx.finishCorner(a, b,
                                       oldEnds: [oldA, oldB],
                                       adding: [CAD.Constraint(.distance, refs: [lineID], dimension: size)],
                                       solver: invocation.solver,
                                       before: document)

        let sizes = first == second
            ? NumberText.format(first)
            : "\(NumberText.format(first)) and \(NumberText.format(second))"
        return CommandOutput(messages: ["Cut the corner of #\(a.id) and #\(b.id) by \(sizes), made #\(lineID)" + note],
                             createdIDs: [lineID])
    }
}
