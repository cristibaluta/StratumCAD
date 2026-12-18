import CADModel

/// `LINE` (`L`): one or more straight segments.
///
/// ```text
/// L 0,0 @100,0              one line, two points
/// L 0,0 @100,0 @0,50 C     three lines, three points, closed back to the first point
/// L #12.end @30<45          starts on an existing point: the new line shares that point
/// ```
///
/// Every segment is its own line entity. Neighbouring segments share their point, so dragging a corner
/// moves both lines. Unlike PLINE, LINE makes no path record. A point given as a reference with a point
/// (`#12.end`) is reused instead of copied, which is how a snap becomes a connection. Relative points
/// (`@x,y`, `@distance<angle`) are measured from the previous point of the same command.
struct LineCommand: CADCommand {
    var spec: CommandSpec {
        CommandSpec(
            name: "LINE", aliases: ["L"], summary: "Draw straight line segments",
            arguments: [
                .init(name: "first", prompt: "Specify first point:", kind: .point),
                .init(name: "next",
                      prompt: "Specify next point or [Close]:",
                      kind: .point,
                      isRequired: true,
                      repeats: true,
                      options: [.init(keyword: "C", label: "Close")])
            ])
    }

    func run(_ invocation: Invocation, in tx: inout CAD.Transaction) throws -> CommandOutput {
        let input = try read(invocation, document: tx.document)

        // Points first, then the lines, so IDs come out in a fixed order.
        var pointIDs: [CAD.ID] = []
        for p in input.points {
            if let existing = p.pointID {
                pointIDs.append(existing)
            } else {
                let id = tx.allocateID()
                try tx.apply(.addPoint(id: id, CAD.Point(p.position)))
                pointIDs.append(id)
            }
        }

        var segments: [(CAD.ID, CAD.ID)] = []
        for i in 0..<(pointIDs.count - 1) {
            segments.append((pointIDs[i], pointIDs[i + 1]))
        }
        if input.closes {
            segments.append((pointIDs[pointIDs.count - 1], pointIDs[0]))
        }

        let layer = tx.document.tables.layerZeroID
        var created: [CAD.ID] = []
        for (start, end) in segments {
            let id = tx.allocateID()
            try tx.apply(.addEntity(id: id, CAD.Entity(curve: .line(start: start, end: end), layer: layer)))
            created.append(id)
        }
        return CommandOutput(createdIDs: created)
    }

    // MARK: reading the command text

    private struct Input {
        var points: [ResolvedPoint]
        var closes: Bool
    }

    private func read(_ invocation: Invocation, document: CAD.Document) throws -> Input {
        var cursor = invocation.cursor()
        let tolerances = document.header.tolerances
        var points: [ResolvedPoint] = []
        var closes = false
        var closeToken: CommandToken?

        while !cursor.isAtEnd {
            let token = cursor.peek()?.token
            if cursor.takeWord(["C", "Close"]) != nil {
                closes = true
                closeToken = token
                break
            }
            let p = try cursor.point(points.isEmpty ? "first point" : "next point",
                                     base: points.last?.position,
                                     in: document)
            if let last = points.last,
               tolerances.coincide(last.position, p.position) || (p.pointID != nil && p.pointID == last.pointID) {
                throw cursor.error("this point is the same as the one before it, so the line would have zero length",
                                   at: token)
            }
            points.append(p)
        }
        try cursor.expectEnd()

        guard points.count >= 2 else {
            throw cursor.error("LINE needs a first point and at least one next point")
        }
        if closes {
            guard points.count >= 3 else {
                throw cursor.error("Close needs at least two segments, so three points", at: closeToken)
            }
            if tolerances.coincide(points[points.count - 1].position, points[0].position) {
                throw cursor.error("the last point is on the first point, so closing would make a line of zero length",
                                   at: closeToken)
            }
        }
        return Input(points: points, closes: closes)
    }
}
