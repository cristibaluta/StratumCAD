import CADModel

/// `POINT` (`PO`): one or more standalone points.
///
/// ```text
/// PO 10,20                  one point
/// POINT 0,0 @10,0 @0,10     three points, one undo step
/// POINT #12.end             a point object on an existing point: the two share it
/// ```
///
/// Every point is its own entity. Relative points (`@x,y`, `@distance<angle`) are measured from the
/// previous point of the same command, so the first point cannot be relative.
struct PointCommand: CADCommand {
    var spec: CommandSpec {
        CommandSpec(
            name: "POINT", aliases: ["PO"], summary: "Draw points",
            arguments: [
                .init(name: "location", prompt: "Specify a point:", kind: .point, repeats: true)
            ])
    }

    func run(_ invocation: Invocation, in tx: inout CAD.Transaction) throws -> CommandOutput {
        let input = try read(invocation, document: tx.document)

        // Points first, then the entities, so IDs come out in a fixed order.
        var pointIDs: [CAD.ID] = []
        for p in input {
            if let existing = p.pointID {
                pointIDs.append(existing)
            } else {
                let id = tx.allocateID()
                try tx.apply(.addPoint(id: id, CAD.Point(p.position)))
                pointIDs.append(id)
            }
        }

        let layer = tx.document.tables.layerZeroID
        var created: [CAD.ID] = []
        for pointID in pointIDs {
            let id = tx.allocateID()
            try tx.apply(.addEntity(id: id, CAD.Entity(curve: .point(pointID), layer: layer)))
            created.append(id)
        }
        return CommandOutput(createdIDs: created)
    }

    private func read(_ invocation: Invocation, document: CAD.Document) throws -> [ResolvedPoint] {
        var cursor = invocation.cursor()
        var points: [ResolvedPoint] = []
        while !cursor.isAtEnd {
            let p = try cursor.point("point", base: points.last?.position, in: document)
            points.append(p)
        }
        guard !points.isEmpty else {
            throw cursor.error("POINT needs a location, such as POINT 10,20")
        }
        return points
    }
}
