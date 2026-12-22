import Foundation
import CADModel

/// `FILLET` (`F`): rounds the corner of two lines with an arc of a given radius.
///
/// ```text
/// FILLET 10 #4 20,0 #6 60,30    radius 10 between lines #4 and #6, keeping the parts on the side of the points
/// F 0 #4 20,0 #6 60,30          radius 0: the two lines are cut or extended to meet in a sharp corner
/// ```
///
/// Each line is followed by a point (coordinates or `#12.end`) on the part of it that stays. The two lines are
/// taken as infinite to find their corner, so the lines may cross, meet, or fall short of each other. Each line
/// is then cut back or extended to the point where the arc touches it, and the arc is a new object with the
/// layer, color, linetype and lineweight of the first line; `createdIDs` lists it. The arc is the short one,
/// tangent to both lines, with its center inside the angle between the kept parts.
///
/// The radius is 0 or more. A radius of 0 makes no arc: both lines end at their crossing, in one new point
/// that they share. A line that is too short for the radius (its kept part ends before the arc would start) is
/// refused. Parallel lines, a point on the corner itself, the same line twice, locked layers, arcs, circles,
/// splines and the segments of a polyline or slot are refused (arcs and paths are not covered yet).
///
/// The ends that change are new points: an old end that no object and no constraint uses any more is removed,
/// and one that another object shares stays with it (the corner of a rectangle that is rounded goes, since both
/// of its lines moved off it). IDs come out in a fixed order: the two points where the arc touches the lines, the
/// center, then the arc. One `FILLET` is one undo step.
///
/// Constraints (step 9.6): the arc shares its end points with the lines and gets TANGENT to each line and a
/// driving RADIUS, so editing the radius moves the ends along the lines. Constraints on the lines that no
/// longer hold (their lengths) are removed, which the message says. Those the solver refuses are left out:
/// when both lines are fixed the first tangency already decides the arc.
struct FilletCommand: CADCommand {
    var spec: CommandSpec {
        CommandSpec(
            name: "FILLET", aliases: ["F"], summary: "Round the corner of two lines",
            arguments: [
                .init(name: "radius",
                      prompt: "Specify fillet radius:",
                      kind: .length),
                .init(name: "first object",
                      prompt: "Select first object:",
                      kind: .reference),
                .init(name: "first point",
                      prompt: "Specify point on the part to keep:",
                      kind: .point),
                .init(name: "second object",
                      prompt: "Select second object:",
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
        let radiusToken = cursor.peek()?.token
        let radius = try cursor.length("radius")
        guard radius.isFinite, radius >= 0 else {
            throw cursor.error("the radius must be 0 or more, got \(NumberText.format(radius))", at: radiusToken)
        }
        guard radius == 0 || radius > tolerances.join else {
            throw cursor.error("a radius of \(NumberText.format(radius)) is smaller than the join tolerance; "
                               + "use 0 for a sharp corner", at: radiusToken)
        }
        let a = try CornerLine.read(from: &cursor, command: "FILLET", document: document)
        let b = try CornerLine.read(from: &cursor, command: "FILLET", document: document)
        try cursor.expectEnd()
        guard a.id != b.id else {
            throw CommandError("FILLET needs two different lines, but #\(a.id) is named twice", range: b.token.range)
        }
        let corner = try Corner(a, b, tolerances: tolerances)

        if radius == 0 {
            let old = try tx.makeSharpCorner(a, b, corner: corner)
            let note = try tx.finishCorner(a, b, oldEnds: old, adding: [], solver: invocation.solver, before: document)
            return CommandOutput(messages: ["Joined #\(a.id) and #\(b.id) in a sharp corner" + note])
        }

        let half = corner.angle / 2
        let reach = radius / tan(half)
        let tangentA = corner.meet + corner.directionA * reach
        let tangentB = corner.meet + corner.directionB * reach
        guard tangentA.distance(to: tangentB) > tolerances.join,
              let inward = (corner.directionA + corner.directionB).normalized else {
            throw CommandError("the lines are too close to a straight line for a radius of "
                               + NumberText.format(radius) + ": the arc would be shorter than the join tolerance",
                               range: b.token.range)
        }
        try a.requireReach(past: tangentA, from: corner.meet, direction: corner.directionA, tolerance: tolerances.join)
        try b.requireReach(past: tangentB, from: corner.meet, direction: corner.directionB, tolerance: tolerances.join)
        let center = corner.meet + inward * (radius / sin(half))
        let isCounterClockwise = (tangentA - center).cross(tangentB - center) > 0

        let pointA = tx.allocateID()
        try tx.apply(.addPoint(id: pointA, CAD.Point(tangentA)))
        let pointB = tx.allocateID()
        try tx.apply(.addPoint(id: pointB, CAD.Point(tangentB)))
        let centerID = tx.allocateID()
        try tx.apply(.addPoint(id: centerID, CAD.Point(center)))
        let oldA = try tx.replaceNearEnd(of: a, meet: corner.meet, direction: corner.directionA, with: pointA)
        let oldB = try tx.replaceNearEnd(of: b, meet: corner.meet, direction: corner.directionB, with: pointB)

        var arc = a.entity
        arc.curve = .arc(center: centerID, start: pointA, end: pointB, ccw: isCounterClockwise)
        let arcID = tx.allocateID()
        try tx.apply(.addEntity(id: arcID, arc))
        let size = CAD.Constraint.Dimension(value: radius, labelPosition: center - inward * radius)
        let note = try tx.finishCorner(a, b,
                                       oldEnds: [oldA, oldB],
                                       adding: [CAD.Constraint(.tangent, refs: [a.id, arcID]),
                                                CAD.Constraint(.tangent, refs: [b.id, arcID]),
                                                CAD.Constraint(.radius, refs: [arcID], dimension: size)],
                                       solver: invocation.solver,
                                       before: document)

        return CommandOutput(messages: ["Rounded the corner of #\(a.id) and #\(b.id) with radius "
                                        + "\(NumberText.format(radius)), made #\(arcID)" + note],
                             createdIDs: [arcID])
    }
}
