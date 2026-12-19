import Foundation
import CADModel

/// `PLINE` (`PL`): a polyline of lines and arcs, stored as separate entities that share their end
/// points, plus one path record that keeps them together.
///
/// ```text
/// PL 0,0 @40,0 @0,30            two lines, three points, an open path
/// PL 0,0 40,0 40,30 0,30 C      four lines, closed back to the first point
/// PL 0,0 @40,0 A @30,30 L @0,30 a line, a tangent arc, then a line again
/// PL -40,0 A S 0,30 40,0        an arc through a second point
/// PL 0,0 A CE 0,20 20,20        an arc around a center, counter-clockwise
/// PL -40,0 A A 90 0,40          an arc with an included angle, then its end point
/// PL -40,0 A R 40 0,40          an arc with a radius, then its end point
/// PL 0,0 A D 90 -30,30          an arc that leaves in a given direction, then its end point
/// PL #4.end @0,30               starts on an existing point: the first segment shares it
/// ```
///
/// The command starts in line mode: every point makes a straight segment from the previous point.
/// `A` switches to arc mode and `L` back to line mode. In arc mode a plain point makes an arc that is
/// tangent to the previous segment, which is how the usual rounded corners are drawn. The other arc
/// forms are an option letter followed by its values:
///
/// | Arc form | Meaning |
/// | --- | --- |
/// | `end` | tangent to the previous segment, ending on `end` |
/// | `S second end` | through `second`, ending on `end` |
/// | `CE center end` | around `center`, counter-clockwise; `end` only gives the direction |
/// | `A angle end` | included angle in degrees, positive counter-clockwise, negative clockwise |
/// | `R radius end` | counter-clockwise; a positive radius is the arc of less than half a circle, a negative one the longer arc |
/// | `D degrees end` | leaves the previous point in the given direction (degrees from +X) |
///
/// With no previous segment there is no tangent, so a tangent arc leaves along +X (use `D` for another
/// direction). `C` closes the polyline: in line mode with a straight segment back to the first point, in
/// arc mode with an arc that is tangent to the last segment. Closing needs two segments, one of which
/// is an arc when there are only two. Relative points (`@x,y`, `@distance<angle`) are measured from the
/// previous point of the same command.
///
/// Every segment is its own line or arc entity, and neighbouring segments share their point, so each
/// one can be constrained later. The path record lists the segments in order and says whether the
/// polyline is closed (see `CAD.Path`). A point given as a reference with a point (`#12.end`) is reused
/// instead of copied. An arc keeps its center as a point of its own; a center typed as a reference is
/// shared. IDs are handed out in a fixed order: the points of the polyline, then the centers of its
/// arcs, then its segments, then the path.
struct PlineCommand: CADCommand {
    var spec: CommandSpec {
        CommandSpec(
            name: "PLINE", aliases: ["PL"], summary: "Draw a polyline of lines and arcs",
            arguments: [
                .init(name: "first", prompt: "Specify start point:", kind: .point),
                .init(name: "next",
                      prompt: "Specify next point or [Arc/Close]:",
                      kind: .point,
                      isRequired: true,
                      repeats: true,
                      options: [.init(keyword: "A", label: "Arc"),
                                .init(keyword: "C", label: "Close")]),
                .init(name: "arcNext",
                      prompt: "Specify end point of arc or [Angle/CEnter/Close/Direction/Line/Radius/Second pt]:",
                      kind: .point,
                      isRequired: false,
                      repeats: true,
                      options: [.init(keyword: "A", label: "Included angle"),
                                .init(keyword: "CE", label: "Center"),
                                .init(keyword: "C", label: "Close"),
                                .init(keyword: "D", label: "Direction"),
                                .init(keyword: "L", label: "Line"),
                                .init(keyword: "R", label: "Radius"),
                                .init(keyword: "S", label: "Second point")])
            ])
    }

    func run(_ invocation: Invocation, in tx: inout CAD.Transaction) throws -> CommandOutput {
        let input = try read(invocation, document: tx.document)

        // Points first, then the centers of the arcs, then the segments, then the path, so IDs come
        // out in a fixed order.
        var vertexIDs: [CAD.ID] = []
        for vertex in input.vertices {
            if let existing = vertex.pointID {
                vertexIDs.append(existing)
            } else {
                let id = tx.allocateID()
                try tx.apply(.addPoint(id: id, CAD.Point(vertex.position)))
                vertexIDs.append(id)
            }
        }

        var centerIDs: [CAD.ID?] = []
        for segment in input.segments {
            guard let center = segment.center else {
                centerIDs.append(nil)
                continue
            }
            if let existing = center.pointID {
                centerIDs.append(existing)
            } else {
                let id = tx.allocateID()
                try tx.apply(.addPoint(id: id, CAD.Point(center.position)))
                centerIDs.append(id)
            }
        }

        let layer = tx.document.tables.layerZeroID
        var segmentIDs: [CAD.ID] = []
        var startVertex = 0
        for (index, segment) in input.segments.enumerated() {
            let start = vertexIDs[startVertex]
            let end = vertexIDs[segment.endVertex]
            let curve: CAD.Curve
            if let centerID = centerIDs[index] {
                curve = .arc(center: centerID, start: start, end: end, ccw: segment.isCounterClockwise)
            } else {
                curve = .line(start: start, end: end)
            }
            let id = tx.allocateID()
            try tx.apply(.addEntity(id: id, CAD.Entity(curve: curve, layer: layer)))
            segmentIDs.append(id)
            startVertex = segment.endVertex
        }

        let pathID = tx.allocateID()
        try tx.apply(.addPath(id: pathID, CAD.Path(segments: segmentIDs, isClosed: input.closes)))

        let arcCount = input.segments.filter { $0.center != nil }.count
        let lineCount = input.segments.count - arcCount
        var parts: [String] = []
        if lineCount > 0 {
            parts.append(lineCount == 1 ? "1 line" : "\(lineCount) lines")
        }
        if arcCount > 0 {
            parts.append(arcCount == 1 ? "1 arc" : "\(arcCount) arcs")
        }
        let message = "Polyline #\(pathID): " + parts.joined(separator: " and ")
            + (input.closes ? ", closed" : ", open")
        return CommandOutput(messages: [message], createdIDs: segmentIDs + [pathID])
    }

    // MARK: reading the command text

    private struct Segment {
        /// Index into the vertices of the point this segment ends on.
        var endVertex: Int
        /// The center of an arc; nil for a line.
        var center: ResolvedPoint?
        var isCounterClockwise: Bool
    }

    private struct Input {
        var vertices: [ResolvedPoint]
        var segments: [Segment]
        var closes: Bool
    }

    /// A circle found from the typed values: where its center is, and which way the arc turns.
    private struct Circle {
        var center: SIMD2<Double>
        var isCounterClockwise: Bool
    }

    /// The polyline so far.
    private struct Outline {
        let tolerances: CAD.Tolerances
        var vertices: [ResolvedPoint]
        var segments: [Segment] = []
        /// The direction the polyline leaves its last point in; nil before the first segment.
        var tangent: SIMD2<Double>? = nil
        var hasArc = false

        init(first: ResolvedPoint, tolerances: CAD.Tolerances) {
            self.tolerances = tolerances
            self.vertices = [first]
        }

        var current: ResolvedPoint {
            return vertices[vertices.count - 1]
        }

        /// The next segment must not be of zero length.
        func requireNewEnd(_ end: ResolvedPoint, cursor: ArgumentCursor, at token: CommandToken?) throws {
            let sameID = end.pointID != nil && end.pointID == current.pointID
            if sameID || tolerances.coincide(current.position, end.position) {
                throw cursor.error("this point is the same as the one before it, so the segment would have zero length",
                                   at: token)
            }
        }

        mutating func addLine(to end: ResolvedPoint, cursor: ArgumentCursor, at token: CommandToken?) throws {
            try requireNewEnd(end, cursor: cursor, at: token)
            let start = current.position
            vertices.append(end)
            segments.append(Segment(endVertex: vertices.count - 1, center: nil, isCounterClockwise: true))
            tangent = (end.position - start).normalized
        }

        mutating func addArc(center: ResolvedPoint,
                             isCounterClockwise: Bool,
                             to end: ResolvedPoint,
                             cursor: ArgumentCursor,
                             at token: CommandToken?) throws {
            try requireNewEnd(end, cursor: cursor, at: token)
            guard center.position.length.isFinite else {
                throw cursor.error("the arc is too large", at: token)
            }
            guard center.position.distance(to: current.position) > tolerances.join else {
                throw cursor.error("the arc would have no radius", at: token)
            }
            vertices.append(end)
            segments.append(Segment(endVertex: vertices.count - 1,
                                    center: center,
                                    isCounterClockwise: isCounterClockwise))
            hasArc = true
            tangent = Self.direction(leavingArcAt: end.position,
                                     center: center.position,
                                     isCounterClockwise: isCounterClockwise)
        }

        /// The direction of travel at the end of an arc.
        static func direction(leavingArcAt end: SIMD2<Double>,
                              center: SIMD2<Double>,
                              isCounterClockwise: Bool) -> SIMD2<Double>? {
            let radial = end - center
            if isCounterClockwise {
                return radial.perpendicular.normalized
            }
            return SIMD2<Double>(radial.y, -radial.x).normalized
        }

        /// Adds the segment from the last point back to the first one.
        mutating func close(asArc: Bool, cursor: ArgumentCursor, at token: CommandToken?) throws {
            let first = vertices[0]
            let sameID = first.pointID != nil && first.pointID == current.pointID
            guard !sameID, !tolerances.coincide(current.position, first.position) else {
                throw cursor.error("the last point is on the first point, so closing would make a segment of zero length",
                                   at: token)
            }
            guard !segments.isEmpty else {
                throw cursor.error("Close needs at least one segment before it", at: token)
            }

            if asArc {
                let direction = tangent ?? SIMD2<Double>(1, 0)
                guard let circle = PlineCommand.tangentCircle(start: current.position,
                                                              direction: direction,
                                                              end: first.position,
                                                              angleTolerance: tolerances.angle) else {
                    throw cursor.error("the first point is in line with the last segment, so no tangent arc closes "
                                       + "the polyline; leave arc mode with L and close with a line",
                                       at: token)
                }
                segments.append(Segment(endVertex: 0,
                                        center: ResolvedPoint(position: circle.center),
                                        isCounterClockwise: circle.isCounterClockwise))
                hasArc = true
            } else {
                guard hasArc || segments.count >= 2 else {
                    throw cursor.error("Close needs at least two segments, so three points, unless one is an arc",
                                       at: token)
                }
                segments.append(Segment(endVertex: 0, center: nil, isCounterClockwise: true))
            }
        }
    }

    private func read(_ invocation: Invocation, document: CAD.Document) throws -> Input {
        var cursor = invocation.cursor()
        let first = try cursor.point("first point", base: nil, in: document)
        var outline = Outline(first: first, tolerances: document.header.tolerances)
        var isArcMode = false
        var closes = false

        while !cursor.isAtEnd {
            let token = cursor.peek()?.token
            if cursor.takeWord(["C", "Close"]) != nil {
                try outline.close(asArc: isArcMode, cursor: cursor, at: token)
                closes = true
                break
            }

            if isArcMode {
                if cursor.takeWord(["L", "Line"]) != nil {
                    isArcMode = false
                    continue
                }
                try readArc(&cursor, into: &outline, document: document)
            } else {
                if cursor.takeWord(["A", "Arc"]) != nil {
                    isArcMode = true
                    continue
                }
                if cursor.takeWord(["L", "Line"]) != nil {
                    continue
                }
                let point = try cursor.point("next point", base: outline.current.position, in: document)
                try outline.addLine(to: point, cursor: cursor, at: token)
            }
        }
        try cursor.expectEnd()

        guard !outline.segments.isEmpty else {
            throw cursor.error("PLINE needs a first point and at least one more point")
        }
        if !closes {
            let first = outline.vertices[0]
            let last = outline.current
            if first.pointID != nil && first.pointID == last.pointID {
                throw cursor.error("the last point is the first point; add C to close the polyline")
            }
        }
        return Input(vertices: outline.vertices, segments: outline.segments, closes: closes)
    }

    /// One arc segment, after the arc option (if any) has been seen.
    private func readArc(_ cursor: inout ArgumentCursor,
                         into outline: inout Outline,
                         document: CAD.Document) throws {
        let tolerances = outline.tolerances
        let start = outline.current.position

        // S second end
        if cursor.takeWord(["S", "Second"]) != nil {
            let secondToken = cursor.peek()?.token
            let second = try cursor.point("second point", base: start, in: document)
            let endToken = cursor.peek()?.token
            let end = try cursor.point("end point", base: second.position, in: document)
            if tolerances.coincide(start, second.position) {
                throw cursor.error("the second point is the same as the current point, so no arc can be made",
                                   at: secondToken)
            }
            try outline.requireNewEnd(end, cursor: cursor, at: endToken)
            if tolerances.coincide(second.position, end.position) {
                throw cursor.error("the end point is the same as the second point, so no arc can be made",
                                   at: endToken)
            }
            guard let circle = Self.circle(through: start,
                                           second.position,
                                           end.position,
                                           angleTolerance: tolerances.angle) else {
                throw cursor.error("the three points are on one straight line, so no arc passes through them",
                                   at: endToken)
            }
            try outline.addArc(center: ResolvedPoint(position: circle.center),
                               isCounterClockwise: circle.isCounterClockwise,
                               to: end,
                               cursor: cursor,
                               at: endToken)
            return
        }

        // CE center end
        if cursor.takeWord(["CE", "Center"]) != nil {
            let centerToken = cursor.peek()?.token
            let center = try cursor.point("center point", base: start, in: document)
            let endToken = cursor.peek()?.token
            let end = try cursor.point("end point", base: center.position, in: document)
            let radius = center.position.distance(to: start)
            guard radius > tolerances.join else {
                throw cursor.error("the center is on the current point, so the arc would have no radius",
                                   at: centerToken)
            }
            let toEnd = end.position - center.position
            let endDistance = toEnd.length
            guard endDistance > tolerances.join else {
                throw cursor.error("the end point is on the center, so it gives no direction", at: endToken)
            }
            let startAngle = (start - center.position).angle
            guard !tolerances.equalAngles(startAngle, toEnd.angle) else {
                throw cursor.error("the end is in the same direction as the start, so this is a full circle; "
                                   + "use CIRCLE",
                                   at: endToken)
            }

            // The end point only gives the direction. A new point is put on the circle; an existing
            // point cannot be moved, so it has to be on the circle already.
            let resolvedEnd: ResolvedPoint
            if end.pointID != nil {
                guard abs(endDistance - radius) <= tolerances.join else {
                    throw cursor.error("this point is not on the circle: it is \(NumberText.format(endDistance)) "
                                       + "from the center and the radius is \(NumberText.format(radius))",
                                       at: endToken)
                }
                resolvedEnd = end
            } else {
                resolvedEnd = ResolvedPoint(position: center.position + toEnd * (radius / endDistance))
            }
            try outline.addArc(center: center,
                               isCounterClockwise: true,
                               to: resolvedEnd,
                               cursor: cursor,
                               at: endToken)
            return
        }

        // A angle end
        if cursor.takeWord(["A", "Angle"]) != nil {
            let angleToken = cursor.peek()?.token
            let degrees = try cursor.angleDegrees("included angle")
            try checkSweep(degrees, tolerances: tolerances, cursor: cursor, at: angleToken)
            let endToken = cursor.peek()?.token
            let end = try cursor.point("end point", base: start, in: document)
            try outline.requireNewEnd(end, cursor: cursor, at: endToken)

            let chord = end.position - start
            let length = chord.length
            let middle = (start + end.position) * 0.5
            let leftUnit = SIMD2<Double>(-chord.y / length, chord.x / length)
            let half = abs(degrees) * Double.pi / 360
            let radius = length / (2 * sin(half))
            let side: Double = degrees > 0 ? 1 : -1
            let center = middle + leftUnit * (side * radius * cos(half))
            try outline.addArc(center: ResolvedPoint(position: center),
                               isCounterClockwise: degrees > 0,
                               to: end,
                               cursor: cursor,
                               at: endToken)
            return
        }

        // R radius end
        if cursor.takeWord(["R", "Radius"]) != nil {
            let radiusToken = cursor.peek()?.token
            let signed = try cursor.length("radius")
            let endToken = cursor.peek()?.token
            let end = try cursor.point("end point", base: start, in: document)
            try outline.requireNewEnd(end, cursor: cursor, at: endToken)

            let chord = end.position - start
            let length = chord.length
            let radius = abs(signed)
            guard radius > tolerances.join else {
                throw cursor.error("the radius must not be zero", at: radiusToken)
            }
            guard radius >= length / 2 - tolerances.join else {
                throw cursor.error("the radius is too small: it must be at least half the distance between "
                                   + "the points (\(NumberText.format(length / 2)))",
                                   at: radiusToken)
            }
            let middle = (start + end.position) * 0.5
            let leftUnit = SIMD2<Double>(-chord.y / length, chord.x / length)
            let h = Swift.max(0, radius * radius - length * length / 4).squareRoot()
            let side: Double = signed > 0 ? 1 : -1
            let center = middle + leftUnit * (side * h)
            try outline.addArc(center: ResolvedPoint(position: center),
                               isCounterClockwise: true,
                               to: end,
                               cursor: cursor,
                               at: endToken)
            return
        }

        // D degrees end
        if cursor.takeWord(["D", "Direction"]) != nil {
            let degrees = try cursor.angleDegrees("direction")
            let direction = PointInput.polarVector(distance: 1, degrees: degrees)
            try readTangentEnd(&cursor, direction: direction, into: &outline, document: document)
            return
        }

        // end: tangent to the previous segment.
        let direction = outline.tangent ?? SIMD2<Double>(1, 0)
        try readTangentEnd(&cursor, direction: direction, into: &outline, document: document)
    }

    /// An arc that leaves the current point along `direction` and ends on the next point.
    private func readTangentEnd(_ cursor: inout ArgumentCursor,
                                direction: SIMD2<Double>,
                                into outline: inout Outline,
                                document: CAD.Document) throws {
        let endToken = cursor.peek()?.token
        let end = try cursor.point("end point", base: outline.current.position, in: document)
        try outline.requireNewEnd(end, cursor: cursor, at: endToken)
        guard let circle = Self.tangentCircle(start: outline.current.position,
                                              direction: direction,
                                              end: end.position,
                                              angleTolerance: outline.tolerances.angle) else {
            throw cursor.error("the end point is in line with the direction the arc leaves in, so no arc reaches it; "
                               + "use a line, or give the arc with S, CE, A, R or D",
                               at: endToken)
        }
        try outline.addArc(center: ResolvedPoint(position: circle.center),
                           isCounterClockwise: circle.isCounterClockwise,
                           to: end,
                           cursor: cursor,
                           at: endToken)
    }

    // MARK: geometry

    /// The circle that leaves `start` along `direction` (a unit vector) and passes through `end`.
    /// Its center is on the normal at `start`. Nil when `end` is on the tangent line, where the circle
    /// would be infinitely large. The arc turns counter-clockwise when the center is on the left.
    static func tangentCircle(start: SIMD2<Double>,
                              direction: SIMD2<Double>,
                              end: SIMD2<Double>,
                              angleTolerance: Double) -> (center: SIMD2<Double>, isCounterClockwise: Bool)? {
        let chord = end - start
        let normal = direction.perpendicular
        let across = chord.dot(normal)
        guard abs(across) > angleTolerance * chord.length else {
            return nil
        }
        let signedRadius = chord.lengthSquared / (2 * across)
        return (start + normal * signedRadius, signedRadius > 0)
    }

    /// The circle through three points, worked out relative to the first so large coordinates do not
    /// lose accuracy. The arc from `a` through `b` to `c` is counter-clockwise when the points turn left.
    private static func circle(through a: SIMD2<Double>,
                               _ b: SIMD2<Double>,
                               _ c: SIMD2<Double>,
                               angleTolerance: Double) -> Circle? {
        let ab = b - a
        let ac = c - a
        let cross = ab.cross(ac)
        guard abs(cross) > angleTolerance * ab.length * ac.length else {
            return nil
        }
        let d = 2 * cross
        let offset = SIMD2<Double>((ac.y * ab.lengthSquared - ab.y * ac.lengthSquared) / d,
                                   (ab.x * ac.lengthSquared - ac.x * ab.lengthSquared) / d)
        return Circle(center: a + offset, isCounterClockwise: cross > 0)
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
}
