import Foundation
import CADModel
import CADSolver

/// `OFFSET` (`O`): a parallel copy of one object, at a distance, on the side that a point names.
///
/// ```text
/// OFFSET 10 #4 30,5          a line, 10 away, on the side of the point 30,5
/// O 8 #3 0,0                 a circle: the point inside it makes it smaller, outside makes it larger
/// OFFSET 5 #6 30,20          a polyline or slot (any one segment names it), 5 to the side of the point
/// ```
///
/// The distance is a length, above zero. The object is one `#12` reference. The side point says which side
/// of the object the copy goes to; it must not be on the object or in line with a line.
///
/// What is offset: a line, a circle, an arc, and a path (`PLINE`, `SLOT`) of lines and arcs. A line moves
/// sideways. A circle and an arc keep their center and change their radius: smaller on the inside, larger on
/// the outside; an offset that would take the radius to zero or below is refused. A path is offset segment by
/// segment, and neighbours are joined where they meet: at a sharp corner the offset segments are extended or
/// cut back to their intersection (a mitre), where the path is smooth the offset stays smooth. A closed path
/// gives a closed path. An offset that would turn a segment back on itself (a rectangle offset inwards by more
/// than half its height) is refused. An offset that crosses itself somewhere other than at a corner is not
/// detected. Points, splines and raw records are refused; splines have no exact offset.
///
/// The new objects have points of their own, the same layer, color, linetype and lineweight, and a path
/// record when a path was offset. IDs come out in a fixed order: the points of the new path, the centers of
/// its arcs, its segments, then the path. `createdIDs` lists the new entities and the path. Locked layers
/// cannot be offset.
///
/// Constraints (step 9.6): the offset is linked to the original. Each new line is PARALLEL to the line it
/// copies, each new arc or circle CONCENTRIC with its original, and one driving DISTANCE, from the start of
/// the first new line to the line it copies, holds the offset distance, so editing it moves the offset. A
/// circle or an arc on its own gets no distance: there is no dimension between two circles, so its radius is
/// left free. Constraints the solver refuses (already implied) are left out.
struct OffsetCommand: CADCommand {
    private static let tolerance = 1e-9

    var spec: CommandSpec {
        CommandSpec(
            name: "OFFSET", aliases: ["O"], summary: "Offset an object",
            arguments: [
                .init(name: "distance", prompt: "Specify offset distance:", kind: .length),
                .init(name: "object", prompt: "Select object to offset:", kind: .reference),
                .init(name: "side point", prompt: "Specify point on side to offset:", kind: .point)
            ])
    }

    func run(_ invocation: Invocation, in tx: inout CAD.Transaction) throws -> CommandOutput {
        let document = tx.document
        let space = document.modelSpace

        var cursor = invocation.cursor()
        let distanceToken = cursor.peek()?.token
        let distance = try cursor.length("distance")
        guard distance.isFinite, distance > 0 else {
            throw cursor.error("the offset distance must be above zero, got \(NumberText.format(distance))",
                               at: distanceToken)
        }
        let objects = try ObjectSet.read(count: 1, from: &cursor, command: "OFFSET", document: document)
        let sideToken = cursor.peek()?.token
        let side = try cursor.point("side point", base: nil, in: document)
        try cursor.expectEnd()
        try objects.rejectLocked(in: document)
        try objects.rejectRaw(command: "OFFSET", in: document)
        let objectToken = objects.entities.sorted().first.flatMap { objects.tokenOf[$0] }
        let noSide = "the side point is on the object (or in line with it), so it does not say which side to offset to"

        func position(_ id: CAD.ID) throws -> SIMD2<Double> {
            guard let p = space.points[id]?.position else {
                throw CommandError("point #\(id) is missing", range: objectToken?.range)
            }
            return p
        }

        // A circle has no ends to join: its center stays and its radius changes.
        if objects.paths.isEmpty, let id = objects.entities.first,
           case let .circle(centerID, radius)? = space.entities[id]?.curve {
            let center = try position(centerID)
            let away = side.position.distance(to: center)
            guard abs(away - radius) > Self.tolerance else {
                throw cursor.error(noSide, at: sideToken)
            }
            let inside = away < radius
            let newRadius = inside ? radius - distance : radius + distance
            guard newRadius > Self.tolerance else {
                throw cursor.error("an offset of \(NumberText.format(distance)) inwards would make the circle vanish: "
                                   + "its radius is \(NumberText.format(radius))", at: distanceToken)
            }
            var entity = space.entities[id]!
            let centerCopy = tx.allocateID()
            try tx.apply(.addPoint(id: centerCopy, CAD.Point(center)))
            entity.curve = .circle(center: centerCopy, radius: newRadius)
            let new = tx.allocateID()
            try tx.apply(.addEntity(id: new, entity))
            ConstraintPolicy.addSkippingRefused([CAD.Constraint(.concentric, refs: [id, new])],
                                                solver: invocation.solver,
                                                before: document,
                                                in: &tx)
            return CommandOutput(messages: ["Offset a circle by \(NumberText.format(distance)), made #\(new)"],
                                 createdIDs: [new])
        }

        let (segments, path) = try gather(objects, in: document, token: objectToken)
        let isClosed = (path?.isClosed ?? false) && segments.count >= 2
        let n = segments.count

        guard let sign = Self.side(of: side.position, segments: segments) else {
            throw cursor.error(noSide, at: sideToken)
        }
        let amount = sign * distance

        let offsets = try segments.map { try Self.offset($0, by: amount, distance: distance) }

        // Where the neighbours meet: the ends of the first and last segment of an open path, and every corner.
        var joints: [SIMD2<Double>] = []
        if !isClosed {
            joints.append(offsets[0].start)
        }
        for i in (isClosed ? 0 : 1)..<n {
            let previous = (i + n - 1) % n
            guard let joint = Self.join(offsets[previous], offsets[i]) else {
                throw CommandError("the offsets of #\(segments[previous].entity) and #\(segments[i].entity) do not meet, "
                                   + "so the offset cannot be joined there", range: objectToken?.range)
            }
            joints.append(joint)
        }
        if !isClosed {
            joints.append(offsets[n - 1].end)
        }

        // Nothing is made until every segment is known to survive its joints.
        for i in 0..<n {
            let a = joints[i]
            let b = joints[isClosed ? (i + 1) % n : i + 1]
            guard Self.survives(offsets[i], from: a, to: b) else {
                throw CommandError("the offset by \(NumberText.format(distance)) would turn #\(segments[i].entity) back on "
                                   + "itself (the object is too small for that distance on that side)",
                                   range: distanceToken?.range)
            }
        }

        var vertexIDs: [CAD.ID] = []
        for joint in joints {
            let id = tx.allocateID()
            try tx.apply(.addPoint(id: id, CAD.Point(joint)))
            vertexIDs.append(id)
        }
        var centerIDs: [CAD.ID?] = []
        for offset in offsets {
            if let center = offset.center {
                let id = tx.allocateID()
                try tx.apply(.addPoint(id: id, CAD.Point(center)))
                centerIDs.append(id)
            } else {
                centerIDs.append(nil)
            }
        }
        var created: [CAD.ID] = []
        for i in 0..<n {
            guard var entity = space.entities[segments[i].entity] else {
                continue
            }
            let start = vertexIDs[i]
            let end = vertexIDs[isClosed ? (i + 1) % n : i + 1]
            if let center = centerIDs[i] {
                entity.curve = .arc(center: center, start: start, end: end, ccw: segments[i].ccw)
            } else {
                entity.curve = .line(start: start, end: end)
            }
            let id = tx.allocateID()
            try tx.apply(.addEntity(id: id, entity))
            created.append(id)
        }
        var links: [CAD.Constraint] = []
        for i in 0..<n {
            let kind: CAD.Constraint.Kind = centerIDs[i] == nil ? .parallel : .concentric
            links.append(CAD.Constraint(kind, refs: [segments[i].entity, created[i]]))
        }
        if let first = (0..<n).first(where: { centerIDs[$0] == nil }) {
            let size = CAD.Constraint.Dimension(value: distance,
                                                labelPosition: (joints[first] + segments[first].start) / 2)
            links.append(CAD.Constraint(.distance, refs: [vertexIDs[first], segments[first].entity], dimension: size))
        }
        if let path {
            let id = tx.allocateID()
            try tx.apply(.addPath(id: id, CAD.Path(segments: created, isClosed: path.isClosed)))
            created.append(id)
        }
        ConstraintPolicy.addSkippingRefused(links, solver: invocation.solver, before: document, in: &tx)

        let what: String
        if path != nil {
            what = "a path of \(n) segment\(n == 1 ? "" : "s")"
        } else {
            what = segments[0].center == nil ? "a line" : "an arc"
        }
        return CommandOutput(messages: ["Offset \(what) by \(NumberText.format(distance)), made "
                                        + created.map { "#\($0)" }.joined(separator: " ")],
                             createdIDs: created)
    }

    // MARK: the object, in the order of travel

    /// A line or arc of the object with its points resolved, in the order of travel.
    private struct Segment {
        var entity: CAD.ID
        var start: SIMD2<Double>
        var end: SIMD2<Double>
        /// The center of an arc; nil for a line.
        var center: SIMD2<Double>?
        var ccw: Bool

        var radius: Double {
            center.map { start.distance(to: $0) } ?? 0
        }
    }

    private struct Part {
        var entity: CAD.ID
        var start: CAD.ID
        var end: CAD.ID
        var center: CAD.ID?
        var ccw: Bool

        var reversed: Part {
            Part(entity: entity, start: end, end: start, center: center, ccw: center == nil ? ccw : !ccw)
        }
    }

    /// The segments of the object, each running from where the one before it ends, and the path record if it
    /// is a path. One line or arc is a single segment with no path.
    private func gather(_ objects: ObjectSet,
                        in document: CAD.Document,
                        token: CommandToken?) throws -> (segments: [Segment], path: CAD.Path?) {
        let space = document.modelSpace

        func part(_ id: CAD.ID) throws -> Part {
            guard let entity = space.entities[id] else {
                throw CommandError("there is no object #\(id)", range: token?.range)
            }
            switch entity.curve {
            case let .line(s, e):
                return Part(entity: id, start: s, end: e, center: nil, ccw: true)
            case let .arc(c, s, e, ccw):
                return Part(entity: id, start: s, end: e, center: c, ccw: ccw)
            case .circle:
                throw CommandError("OFFSET cannot offset a circle that is part of a path", range: token?.range)
            case .point:
                throw CommandError("#\(id) is a point, which has no offset", range: token?.range)
            case .spline:
                throw CommandError("OFFSET does not offset splines: the offset of a spline is not a spline",
                                   range: token?.range)
            case .text:
                throw CommandError("#\(id) is text, which has no offset", range: token?.range)
            case .raw:
                throw CommandError("#\(id) is a record the library does not understand, so OFFSET cannot use it",
                                   range: token?.range)
            }
        }
        let notJoined = CommandError("the segments of that path are not joined end to end, so it cannot be offset",
                                     range: token?.range)

        var path: CAD.Path? = nil
        var parts: [Part] = []
        if let pathID = objects.paths.first, let found = space.paths[pathID] {
            path = found
            parts = try found.segments.map { try part($0) }
        } else if let id = objects.entities.first {
            parts = [try part(id)]
        }
        guard !parts.isEmpty else {
            throw CommandError("there is nothing to offset", range: token?.range)
        }

        // Turn each segment to run in the order of travel.
        var ordered = parts
        if parts.count >= 2 {
            var first = parts[0]
            let next = parts[1]
            if !(first.end == next.start || first.end == next.end) {
                guard first.start == next.start || first.start == next.end else {
                    throw notJoined
                }
                first = first.reversed
            }
            ordered = [first]
            for p in parts.dropFirst() {
                let last = ordered[ordered.count - 1]
                if p.start == last.end {
                    ordered.append(p)
                } else if p.end == last.end {
                    ordered.append(p.reversed)
                } else {
                    throw notJoined
                }
            }
            if path?.isClosed == true, ordered[ordered.count - 1].end != ordered[0].start {
                throw notJoined
            }
        }

        var segments: [Segment] = []
        for p in ordered {
            guard let a = space.points[p.start]?.position, let b = space.points[p.end]?.position else {
                throw CommandError("a point of #\(p.entity) is missing", range: token?.range)
            }
            var center: SIMD2<Double>? = nil
            if let centerID = p.center {
                guard let c = space.points[centerID]?.position else {
                    throw CommandError("the center of #\(p.entity) is missing", range: token?.range)
                }
                center = c
            }
            segments.append(Segment(entity: p.entity, start: a, end: b, center: center, ccw: p.ccw))
        }
        return (segments, path)
    }

    // MARK: which side

    /// +1 when `p` is to the left of the object as it is travelled (inside a counter-clockwise arc), -1 when it
    /// is to the right, nil when it is on the object or in line with a line. The nearest segment decides.
    private static func side(of p: SIMD2<Double>, segments: [Segment]) -> Double? {
        var best: (distance: Double, sign: Double)? = nil
        for segment in segments {
            let found = measure(p, segment)
            if best == nil || found.distance < best!.distance - 1e-12 {
                best = found
            }
        }
        guard let best, best.distance > tolerance, best.sign != 0 else {
            return nil
        }
        return best.sign
    }

    private static func measure(_ p: SIMD2<Double>, _ s: Segment) -> (distance: Double, sign: Double) {
        guard let c = s.center else {
            let ab = s.end - s.start
            let length = ab.length
            let t = Swift.min(1, Swift.max(0, (p - s.start).dot(ab) / (length * length)))
            let nearest = s.start + ab * t
            let perpendicular = ab.cross(p - s.start) / length
            let sign: Double = abs(perpendicular) < tolerance ? 0 : (perpendicular > 0 ? 1 : -1)
            return (p.distance(to: nearest), sign)
        }
        let r = s.radius
        let away = p.distance(to: c)
        let a0 = (s.start - c).angle
        let a1 = (s.end - c).angle
        let low = s.ccw ? a0 : a1
        let high = s.ccw ? a1 : a0
        let span = CAD.ccwSweep(from: low, to: high)
        let relative = CAD.ccwSweep(from: low, to: (p - c).angle)
        let distance: Double
        if relative <= span {
            distance = abs(away - r)
        } else {
            distance = Swift.min(p.distance(to: s.start), p.distance(to: s.end))
        }
        let inside = away < r - tolerance
        let outside = away > r + tolerance
        let sign: Double = (!inside && !outside) ? 0 : (inside == s.ccw ? 1 : -1)
        return (distance, sign)
    }

    // MARK: offsetting and joining

    /// The segment moved `amount` to its left (a negative amount moves it to the right).
    private static func offset(_ s: Segment, by amount: Double, distance: Double) throws -> Segment {
        var out = s
        guard let c = s.center else {
            let axis = s.end - s.start
            let normal = axis.perpendicular / axis.length
            out.start = s.start + normal * amount
            out.end = s.end + normal * amount
            return out
        }
        let r = s.radius
        let newRadius = s.ccw ? r - amount : r + amount
        guard newRadius > tolerance else {
            throw CommandError("an offset of \(NumberText.format(distance)) to that side would make the arc #\(s.entity) "
                               + "vanish: its radius is \(NumberText.format(r))")
        }
        let k = newRadius / r
        out.start = c + (s.start - c) * k
        out.end = c + (s.end - c) * k
        return out
    }

    /// Where two neighbouring offset segments meet: their own ends when they already do (a smooth join), else the
    /// intersection of the lines and circles they lie on that is nearest to the gap between them.
    private static func join(_ a: Segment, _ b: Segment) -> SIMD2<Double>? {
        let middle = (a.end + b.start) / 2
        let scale = Swift.max(1, abs(middle.x), abs(middle.y))
        if a.end.distance(to: b.start) <= 1e-7 * scale {
            return middle
        }
        let candidates: [SIMD2<Double>]
        switch (a.center, b.center) {
        case (nil, nil):
            candidates = lineLine(a, b)
        case (nil, let c?):
            candidates = lineCircle(a, center: c, radius: b.radius)
        case (let c?, nil):
            candidates = lineCircle(b, center: c, radius: a.radius)
        case (let c1?, let c2?):
            candidates = circleCircle(c1, a.radius, c2, b.radius)
        }
        return candidates.min { $0.distance(to: middle) < $1.distance(to: middle) }
    }

    private static func lineLine(_ a: Segment, _ b: Segment) -> [SIMD2<Double>] {
        let d = a.end - a.start
        let e = b.end - b.start
        let denominator = d.cross(e)
        guard abs(denominator) > 1e-12 * d.length * e.length else {
            return []
        }
        let t = (b.start - a.start).cross(e) / denominator
        return [a.start + d * t]
    }

    private static func lineCircle(_ line: Segment, center: SIMD2<Double>, radius: Double) -> [SIMD2<Double>] {
        let direction = (line.end - line.start) / (line.end - line.start).length
        let f = line.start - center
        let b = f.dot(direction)
        let c = f.dot(f) - radius * radius
        let discriminant = b * b - c
        guard discriminant >= -1e-9 * Swift.max(1, radius * radius) else {
            return []
        }
        let root = Swift.max(0, discriminant).squareRoot()
        return [line.start + direction * (-b + root), line.start + direction * (-b - root)]
    }

    private static func circleCircle(_ c1: SIMD2<Double>, _ r1: Double,
                                     _ c2: SIMD2<Double>, _ r2: Double) -> [SIMD2<Double>] {
        let delta = c2 - c1
        let d = delta.length
        guard d > 1e-12 else {
            return []
        }
        let a = (r1 * r1 - r2 * r2 + d * d) / (2 * d)
        let h2 = r1 * r1 - a * a
        guard h2 >= -1e-9 * Swift.max(1, r1 * r1) else {
            return []
        }
        let h = Swift.max(0, h2).squareRoot()
        let u = delta / d
        let base = c1 + u * a
        let normal = u.perpendicular * h
        return [base + normal, base - normal]
    }

    /// Whether the offset segment, cut or extended to run from `a` to `b`, still runs the way it did.
    private static func survives(_ s: Segment, from a: SIMD2<Double>, to b: SIMD2<Double>) -> Bool {
        guard let c = s.center else {
            let before = s.end - s.start
            return (b - a).dot(before) > 1e-9 * Swift.max(1, before.length)
        }
        let a0 = (s.start - c).angle
        let a1 = (s.end - c).angle
        let sweep = s.ccw ? CAD.ccwSweep(from: a0, to: a1) : -CAD.ccwSweep(from: a1, to: a0)
        let startShift = CAD.signedAngle((a - c).angle - a0)
        let endShift = CAD.signedAngle((b - c).angle - a1)
        let newSweep = sweep + endShift - startShift
        let fullTurn = 2 * Double.pi
        return s.ccw
            ? (newSweep > 1e-9 && newSweep < fullTurn - 1e-9)
            : (newSweep < -1e-9 && newSweep > -fullTurn + 1e-9)
    }
}
