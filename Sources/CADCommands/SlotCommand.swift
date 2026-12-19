import Foundation
import CADModel

/// `SLOT`: a straight slot, two lines joined by two half circles, drawn in one of the two ways that
/// Fusion 360 calls Center to Center and Overall.
///
/// ```text
/// SLOT C 0,0 60,0 20          center to center: the two arc centers, then the width (alias: just SLOT)
/// SLOT 0,0 @60<30 20          the same, without the type word: center to center is the default
/// SLOT O -10,0 70,0 20        overall: the two outermost ends of the slot, then the width
/// SLOT C #3.center #5.center 20   centers given as references are shared, not copied
/// ```
///
/// Center to center. The two points are the centers of the end arcs, so the slot is as long as they
/// are far apart plus one width. Overall. The two points are the farthest points of the end arcs on the
/// slot's axis, so the slot is exactly as long as they are far apart; this needs a distance greater than
/// the width, otherwise the slot would be a circle (use CIRCLE). The width is the distance between the
/// two lines, as a number with an optional unit (`20`, `1in`). The second point can be relative to the
/// first (`@60,0`, `@60<30`).
///
/// A slot is a closed path of two lines and two arcs that share their four corner points, with a path
/// record, like a closed `PLINE`. The arcs are counter-clockwise half circles. The two arc centers are
/// points of their own (the typed center points of center to center when they are references, shared),
/// and the axis is not stored. IDs are handed out in a fixed order: the four corners, starting at the
/// right side of the first center and going counter-clockwise, then the two centers (first, then
/// second), then the segments (first line, second arc, second line, first arc), then the path.
struct SlotCommand: CADCommand {
    var spec: CommandSpec {
        CommandSpec(
            name: "SLOT", summary: "Draw a slot",
            arguments: [
                .init(name: "type",
                      prompt: "Enter an option [Center to center/Overall]:",
                      kind: .keyword,
                      isRequired: false,
                      options: [.init(keyword: "C", label: "Center to center"),
                                .init(keyword: "O", label: "Overall")]),
                .init(name: "first", prompt: "Specify first point:", kind: .point),
                .init(name: "second", prompt: "Specify second point:", kind: .point),
                .init(name: "width", prompt: "Specify width of slot:", kind: .length)
            ])
    }

    func run(_ invocation: Invocation, in tx: inout CAD.Transaction) throws -> CommandOutput {
        let input = try read(invocation, document: tx.document)

        let axis = input.second.position - input.first.position
        let length = axis.length
        let along = SIMD2<Double>(axis.x / length, axis.y / length)
        let side = along.perpendicular * input.radius

        // Corners go counter-clockwise: along the right side, round the second end, back along the
        // left side, round the first end.
        let a = input.first.position
        let b = input.second.position
        let corners = [a - side, b - side, b + side, a + side]

        var cornerIDs: [CAD.ID] = []
        for position in corners {
            let id = tx.allocateID()
            try tx.apply(.addPoint(id: id, CAD.Point(position)))
            cornerIDs.append(id)
        }

        var centerIDs: [CAD.ID] = []
        for center in [input.first, input.second] {
            if let existing = center.pointID {
                centerIDs.append(existing)
            } else {
                let id = tx.allocateID()
                try tx.apply(.addPoint(id: id, CAD.Point(center.position)))
                centerIDs.append(id)
            }
        }

        let curves: [CAD.Curve] = [
            .line(start: cornerIDs[0], end: cornerIDs[1]),
            .arc(center: centerIDs[1], start: cornerIDs[1], end: cornerIDs[2], ccw: true),
            .line(start: cornerIDs[2], end: cornerIDs[3]),
            .arc(center: centerIDs[0], start: cornerIDs[3], end: cornerIDs[0], ccw: true)
        ]
        let layer = tx.document.tables.layerZeroID
        var segmentIDs: [CAD.ID] = []
        for curve in curves {
            let id = tx.allocateID()
            try tx.apply(.addEntity(id: id, CAD.Entity(curve: curve, layer: layer)))
            segmentIDs.append(id)
        }

        let pathID = tx.allocateID()
        try tx.apply(.addPath(id: pathID, CAD.Path(segments: segmentIDs, isClosed: true)))

        let message = "Slot #\(pathID): \(NumberText.format(length)) center to center, "
            + "\(NumberText.format(length + 2 * input.radius)) overall, "
            + "width \(NumberText.format(2 * input.radius))"
        return CommandOutput(messages: [message], createdIDs: segmentIDs + [pathID])
    }

    // MARK: reading the command text

    private struct Input {
        /// The centers of the two end arcs, first and second.
        var first: ResolvedPoint
        var second: ResolvedPoint
        var radius: Double
    }

    private func read(_ invocation: Invocation, document: CAD.Document) throws -> Input {
        var cursor = invocation.cursor()
        let tolerances = document.header.tolerances

        var isOverall = false
        if let word = cursor.takeWord(["C", "Center", "O", "Overall"]) {
            isOverall = word == "O" || word == "Overall"
        }

        let first = try cursor.point("first point", base: nil, in: document)
        let secondToken = cursor.peek()?.token
        let second = try cursor.point("second point", base: first.position, in: document)
        let widthToken = cursor.peek()?.token
        let width = try cursor.length("width")
        try cursor.expectEnd()

        guard width / 2 > tolerances.join else {
            throw cursor.error("the width must be greater than zero", at: widthToken)
        }
        let sameID = first.pointID != nil && first.pointID == second.pointID
        let distance = first.position.distance(to: second.position)
        guard !sameID, distance > tolerances.join else {
            throw cursor.error("the second point is the same as the first point, so the slot would have no length",
                               at: secondToken)
        }
        guard distance.isFinite, width.isFinite else {
            throw cursor.error("the slot is too large", at: secondToken)
        }

        let radius = width / 2
        guard isOverall else {
            return Input(first: first, second: second, radius: radius)
        }

        // Overall: the points are the outermost ends, so the centers are one radius inside them.
        guard distance - width > tolerances.join else {
            throw cursor.error("the overall length (\(NumberText.format(distance))) must be greater than the width "
                               + "(\(NumberText.format(width))); otherwise the slot is a circle, use CIRCLE",
                               at: secondToken)
        }
        let axis = second.position - first.position
        let along = SIMD2<Double>(axis.x / distance, axis.y / distance)
        return Input(first: ResolvedPoint(position: first.position + along * radius),
                     second: ResolvedPoint(position: second.position - along * radius),
                     radius: radius)
    }
}
