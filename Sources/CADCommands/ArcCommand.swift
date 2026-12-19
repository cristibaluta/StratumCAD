import Foundation
import CADModel

/// `ARC` (`A`): a circular arc from three points, or from its start, center and end.
///
/// ```text
/// A -40,0 0,40 40,0         three points: start, a point on the arc, end
/// ARC 40,0 C 0,0 0,40       start, center, end: counter-clockwise from the start to the end
/// ARC #4.start 0,30 #4.end  the arc starts and ends on existing points: it shares them
/// ```
///
/// The arc keeps its center, start and end as points of the document; its radius is the distance
/// from the center to the start (see `CAD.Curve.arc`). The second point of the three-point form only
/// places the arc and is not stored.
///
/// In the three-point form the arc goes from the first to the last point through the middle one,
/// whichever way round that is. In the start-center-end form it always runs counter-clockwise, and the
/// end point only gives the direction: the arc ends where the line from the center to it meets the
/// circle. When the end is a reference to an existing point, that point must already be on the circle,
/// because it cannot be moved. In `spec(for:)` the `C` option replaces the middle and end arguments.
struct ArcCommand: CADCommand {
    var spec: CommandSpec {
        CommandSpec(
            name: "ARC", aliases: ["A"], summary: "Draw a circular arc",
            arguments: [
                .init(name: "start", prompt: "Specify start point of arc:", kind: .point),
                .init(name: "second",
                      prompt: "Specify second point of arc or [Center]:",
                      kind: .point,
                      options: [.init(keyword: "C", label: "Center")]),
                .init(name: "end", prompt: "Specify end point of arc:", kind: .point)
            ])
    }

    func run(_ invocation: Invocation, in tx: inout CAD.Transaction) throws -> CommandOutput {
        let input = try read(invocation, document: tx.document)

        // Start, center and end, in this order, so IDs come out in a fixed order.
        var pointIDs: [CAD.ID] = []
        for p in [input.start, input.center, input.end] {
            if let existing = p.pointID {
                pointIDs.append(existing)
            } else {
                let id = tx.allocateID()
                try tx.apply(.addPoint(id: id, CAD.Point(p.position)))
                pointIDs.append(id)
            }
        }

        let layer = tx.document.tables.layerZeroID
        let id = tx.allocateID()
        let curve = CAD.Curve.arc(center: pointIDs[1],
                                  start: pointIDs[0],
                                  end: pointIDs[2],
                                  ccw: input.isCounterClockwise)
        try tx.apply(.addEntity(id: id, CAD.Entity(curve: curve, layer: layer)))

        let radius = input.center.position.distance(to: input.start.position)
        let message = "Arc #\(id): center \(NumberText.format(input.center.position.x)),"
            + "\(NumberText.format(input.center.position.y)), radius \(NumberText.format(radius))"
        return CommandOutput(messages: [message], createdIDs: [id])
    }

    // MARK: reading the command text

    private struct Input {
        var start: ResolvedPoint
        var center: ResolvedPoint
        var end: ResolvedPoint
        var isCounterClockwise: Bool
    }

    private func read(_ invocation: Invocation, document: CAD.Document) throws -> Input {
        var cursor = invocation.cursor()
        let tolerances = document.header.tolerances

        let start = try cursor.point("start point", base: nil, in: document)

        if cursor.takeWord(["C", "Center"]) != nil {
            return try startCenterEnd(start: start, cursor: &cursor, document: document)
        }

        // Three points.
        let secondToken = cursor.peek()?.token
        let second = try cursor.point("second point", base: start.position, in: document)
        let endToken = cursor.peek()?.token
        let end = try cursor.point("end point", base: second.position, in: document)
        try cursor.expectEnd()

        if tolerances.coincide(start.position, second.position) {
            throw cursor.error("the second point is the same as the start point, so no arc can be made",
                               at: secondToken)
        }
        if tolerances.coincide(second.position, end.position) || tolerances.coincide(start.position, end.position) {
            throw cursor.error("the end point is the same as an earlier point, so no arc can be made",
                               at: endToken)
        }

        // Circle through the three points, worked out relative to the start so large coordinates
        // do not lose accuracy.
        let ab = second.position - start.position
        let ac = end.position - start.position
        let cross = ab.cross(ac)
        guard abs(cross) > tolerances.angle * ab.length * ac.length else {
            throw cursor.error("the three points are on one straight line, so no arc passes through them",
                               at: endToken)
        }
        let d = 2 * cross
        let abSquared = ab.lengthSquared
        let acSquared = ac.lengthSquared
        let offset = SIMD2<Double>((ac.y * abSquared - ab.y * acSquared) / d,
                                   (ab.x * acSquared - ac.x * abSquared) / d)
        guard offset.length.isFinite else {
            throw cursor.error("the arc through these points is too large", at: endToken)
        }

        // Start to end through the second point is counter-clockwise when the three points turn left.
        return Input(start: start,
                     center: ResolvedPoint(position: start.position + offset),
                     end: end,
                     isCounterClockwise: cross > 0)
    }

    private func startCenterEnd(start: ResolvedPoint,
                                cursor: inout ArgumentCursor,
                                document: CAD.Document) throws -> Input {
        let tolerances = document.header.tolerances
        let centerToken = cursor.peek()?.token
        let center = try cursor.point("center point", base: start.position, in: document)
        let endToken = cursor.peek()?.token
        let end = try cursor.point("end point", base: center.position, in: document)
        try cursor.expectEnd()

        let radius = center.position.distance(to: start.position)
        guard radius > tolerances.join else {
            throw cursor.error("the center is on the start point, so the arc would have no radius",
                               at: centerToken)
        }
        let toEnd = end.position - center.position
        let endDistance = toEnd.length
        guard endDistance > tolerances.join else {
            throw cursor.error("the end point is on the center, so it gives no direction", at: endToken)
        }
        let startAngle = (start.position - center.position).angle
        guard !tolerances.equalAngles(startAngle, toEnd.angle) else {
            throw cursor.error("the end is in the same direction as the start, so this is a full circle; use CIRCLE",
                               at: endToken)
        }

        // The end point only gives the direction. A new point is put on the circle; an existing point
        // cannot be moved, so it has to be on the circle already.
        let resolvedEnd: ResolvedPoint
        if end.pointID != nil {
            guard abs(endDistance - radius) <= tolerances.join else {
                throw cursor.error("this point is not on the circle: it is \(NumberText.format(endDistance)) from the "
                                   + "center and the radius is \(NumberText.format(radius))",
                                   at: endToken)
            }
            resolvedEnd = end
        } else {
            resolvedEnd = ResolvedPoint(position: center.position + toEnd * (radius / endDistance))
        }
        return Input(start: start, center: center, end: resolvedEnd, isCounterClockwise: true)
    }
}
