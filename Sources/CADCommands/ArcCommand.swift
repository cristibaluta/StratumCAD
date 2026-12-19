import Foundation
import CADModel

/// `ARC` (`A`): a circular arc, drawn in any of the usual ways.
///
/// ```text
/// A -40,0 0,40 40,0             three points: start, a point on the arc, end
/// ARC 40,0 C 0,0 0,40           start, center, end
/// ARC 40,0 C 0,0 A 90           start, center, included angle
/// ARC C 0,0 40,0 0,40           center, start, end
/// ARC C 0,0 40,0 A 90           center, start, included angle
/// ARC C 0,0 40 30 120           center, radius, start angle, end angle
/// ARC C 0,0 40 30 A 90          center, radius, start angle, included angle
/// ARC -40,0 E 40,0 A 90         start, end, included angle
/// ARC -40,0 E 40,0 R 50         start, end, radius
/// ARC #4.start 0,30 #4.end      start and end on existing points: the arc shares them
/// ```
///
/// An arc keeps its center, start and end as points of the document, and its radius is the distance
/// from the center to the start (see `CAD.Curve.arc`). The second point of the three-point form is
/// only used to place the arc and is not stored.
///
/// Direction. The three-point form goes through its middle point, whichever way round that is. The
/// forms with an end point (start, center, end and center, start, end) run counter-clockwise, and the
/// end point only gives the direction: the arc ends where the line from the center to it meets the
/// circle. When that end is a reference to an existing point, the point must already be on the circle,
/// because it cannot be moved. Angles are in degrees, counter-clockwise from the +X direction; an
/// included angle is positive counter-clockwise and negative clockwise, and must be less than a full
/// turn. With start, end and radius the arc is counter-clockwise: a positive radius gives the arc of
/// less than half a circle, a negative radius the longer one.
///
/// In `spec(for:)` the options `C` (center) and `E` (end) change which arguments follow.
struct ArcCommand: CADCommand {
    var spec: CommandSpec {
        CommandSpec(
            name: "ARC", aliases: ["A"], summary: "Draw a circular arc",
            arguments: [
                .init(name: "start",
                      prompt: "Specify start point of arc or [Center]:",
                      kind: .point,
                      options: [.init(keyword: "C", label: "Center first")]),
                .init(name: "second",
                      prompt: "Specify second point of arc or [Center/End]:",
                      kind: .point,
                      options: [.init(keyword: "C", label: "Center"),
                                .init(keyword: "E", label: "End")]),
                .init(name: "end",
                      prompt: "Specify end point of arc or [Angle]:",
                      kind: .point,
                      options: [.init(keyword: "A", label: "Included angle"),
                                .init(keyword: "R", label: "Radius")])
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

        // Center first: ARC C center ...
        if cursor.takeWord(["C", "Center"]) != nil {
            return try centerFirst(&cursor, document: document)
        }

        let start = try cursor.point("start point", base: nil, in: document)

        if cursor.takeWord(["C", "Center"]) != nil {
            let centerToken = cursor.peek()?.token
            let center = try cursor.point("center point", base: start.position, in: document)
            return try startAndCenter(start: start, center: center, centerToken: centerToken,
                                      cursor: &cursor, document: document)
        }

        if cursor.takeWord(["E", "End"]) != nil {
            return try startAndEnd(start: start, cursor: &cursor, document: document)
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

    /// `ARC C center start end`, `ARC C center start A angle` or `ARC C center radius angle angle`.
    private func centerFirst(_ cursor: inout ArgumentCursor, document: CAD.Document) throws -> Input {
        let centerToken = cursor.peek()?.token
        let center = try cursor.point("center point", base: nil, in: document)

        // A number after the center is a radius; anything else is the start point.
        if let next = cursor.peek(), case .number = next.value {
            return try centerRadiusAngles(center: center, cursor: &cursor, document: document)
        }
        let start = try cursor.point("start point", base: center.position, in: document)
        return try startAndCenter(start: start, center: center, centerToken: centerToken,
                                  cursor: &cursor, document: document)
    }

    /// `ARC C center radius startAngle endAngle` or `ARC C center radius startAngle A includedAngle`.
    private func centerRadiusAngles(center: ResolvedPoint,
                                    cursor: inout ArgumentCursor,
                                    document: CAD.Document) throws -> Input {
        let tolerances = document.header.tolerances
        let radiusToken = cursor.peek()?.token
        let radius = try cursor.length("radius")
        guard radius > tolerances.join else {
            throw cursor.error("the radius must be greater than zero", at: radiusToken)
        }
        let startDegrees = try cursor.angleDegrees("start angle")

        let sweepDegrees: Double
        let sweepToken: CommandToken?
        if cursor.takeWord(["A", "Angle"]) != nil {
            sweepToken = cursor.peek()?.token
            sweepDegrees = try cursor.angleDegrees("included angle")
        } else {
            sweepToken = cursor.peek()?.token
            let endDegrees = try cursor.angleDegrees("end angle")
            var turn = (endDegrees - startDegrees).truncatingRemainder(dividingBy: 360)
            if turn < 0 {
                turn += 360
            }
            sweepDegrees = turn
        }
        try cursor.expectEnd()
        try checkSweep(sweepDegrees, tolerances: tolerances, cursor: cursor, at: sweepToken)
        return Self.input(center: center.position,
                          radius: radius,
                          startDegrees: startDegrees,
                          sweepDegrees: sweepDegrees)
    }

    /// The start and the center are known. What follows is an end point or `A angle`.
    private func startAndCenter(start: ResolvedPoint,
                                center: ResolvedPoint,
                                centerToken: CommandToken?,
                                cursor: inout ArgumentCursor,
                                document: CAD.Document) throws -> Input {
        let tolerances = document.header.tolerances
        let radius = center.position.distance(to: start.position)
        guard radius > tolerances.join else {
            throw cursor.error("the center is on the start point, so the arc would have no radius",
                               at: centerToken)
        }
        let startAngle = (start.position - center.position).angle

        if cursor.takeWord(["A", "Angle"]) != nil {
            let angleToken = cursor.peek()?.token
            let degrees = try cursor.angleDegrees("included angle")
            try cursor.expectEnd()
            try checkSweep(degrees, tolerances: tolerances, cursor: cursor, at: angleToken)
            var input = Self.input(center: center.position,
                                   radius: radius,
                                   startDegrees: startAngle * 180 / Double.pi,
                                   sweepDegrees: degrees)
            input.start = start
            input.center = center
            return input
        }

        let endToken = cursor.peek()?.token
        let end = try cursor.point("end point", base: center.position, in: document)
        try cursor.expectEnd()

        let toEnd = end.position - center.position
        let endDistance = toEnd.length
        guard endDistance > tolerances.join else {
            throw cursor.error("the end point is on the center, so it gives no direction", at: endToken)
        }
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

    /// `ARC start E end A angle` or `ARC start E end R radius`.
    private func startAndEnd(start: ResolvedPoint,
                             cursor: inout ArgumentCursor,
                             document: CAD.Document) throws -> Input {
        let tolerances = document.header.tolerances
        let endToken = cursor.peek()?.token
        let end = try cursor.point("end point", base: start.position, in: document)

        let chord = end.position - start.position
        let length = chord.length
        guard length > tolerances.join else {
            throw cursor.error("the end point is the same as the start point, so no arc can be made",
                               at: endToken)
        }
        // The center is on the perpendicular bisector of the chord. `side` is +1 for the left of the
        // direction start to end.
        let middle = (start.position + end.position) * 0.5
        let leftUnit = SIMD2<Double>(-chord.y / length, chord.x / length)

        let center: SIMD2<Double>
        let isCounterClockwise: Bool
        if cursor.takeWord(["A", "Angle"]) != nil {
            let angleToken = cursor.peek()?.token
            let degrees = try cursor.angleDegrees("included angle")
            try cursor.expectEnd()
            try checkSweep(degrees, tolerances: tolerances, cursor: cursor, at: angleToken)
            let half = abs(degrees) * Double.pi / 360
            let radius = length / (2 * sin(half))
            let side: Double = degrees > 0 ? 1 : -1
            center = middle + leftUnit * (side * radius * cos(half))
            isCounterClockwise = degrees > 0
        } else if cursor.takeWord(["R", "Radius"]) != nil {
            let radiusToken = cursor.peek()?.token
            let signed = try cursor.length("radius")
            try cursor.expectEnd()
            let radius = abs(signed)
            guard radius > tolerances.join else {
                throw cursor.error("the radius must not be zero", at: radiusToken)
            }
            guard radius >= length / 2 - tolerances.join else {
                throw cursor.error("the radius is too small: it must be at least half the distance between "
                                   + "the points (\(NumberText.format(length / 2)))",
                                   at: radiusToken)
            }
            let h = Swift.max(0, radius * radius - length * length / 4).squareRoot()
            let side: Double = signed > 0 ? 1 : -1
            center = middle + leftUnit * (side * h)
            isCounterClockwise = true
        } else {
            throw cursor.error("after the end point, give A and an included angle, or R and a radius",
                               at: cursor.peek()?.token)
        }
        return Input(start: start,
                     center: ResolvedPoint(position: center),
                     end: end,
                     isCounterClockwise: isCounterClockwise)
    }

    /// An included angle must be a real arc: not zero, and less than a full turn.
    private func checkSweep(_ degrees: Double,
                            tolerances: CAD.Tolerances,
                            cursor: ArgumentCursor,
                            at token: CommandToken?) throws {
        let radians = abs(degrees) * Double.pi / 180
        guard radians > tolerances.angle else {
            throw cursor.error("the angle must not be zero", at: token)
        }
        guard radians < 2 * Double.pi - tolerances.angle else {
            throw cursor.error("an angle of a full turn or more is a circle; use CIRCLE", at: token)
        }
    }

    /// An arc from its center, radius, start angle and signed included angle, all angles in degrees.
    /// Start and end are new points.
    private static func input(center: SIMD2<Double>,
                              radius: Double,
                              startDegrees: Double,
                              sweepDegrees: Double) -> Input {
        let start = center + PointInput.polarVector(distance: radius, degrees: startDegrees)
        let end = center + PointInput.polarVector(distance: radius, degrees: startDegrees + sweepDegrees)
        return Input(start: ResolvedPoint(position: start),
                     center: ResolvedPoint(position: center),
                     end: ResolvedPoint(position: end),
                     isCounterClockwise: sweepDegrees > 0)
    }
}
