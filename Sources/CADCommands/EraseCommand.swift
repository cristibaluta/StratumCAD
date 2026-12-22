import CADModel

/// `ERASE` (`E`): removes objects.
///
/// ```text
/// ERASE #12 #15             two objects, one undo step
/// ERASE #20                 a constraint or dimension
/// E #12                     a segment of a polyline, slot or other path takes its whole path
/// ```
///
/// The objects are named by reference (`#12`), which is what `pick(at:)` and `Selection.references` give
/// the app. A reference to a point of an object (`#12.end`) is refused. A path (`PLINE`, `SLOT`) is one
/// object: naming its path record, or any one of its segments, removes the path with all of its segments.
/// `RECTANG` and `POLYGON` make no path record, so there each line is its own object.
///
/// Points that no remaining object uses go with the objects that used them (a circle's center, the corners
/// of an erased line). A point that a remaining object still uses stays, so erasing one of two lines that
/// meet at a corner leaves the corner on the other line. Constraints and dimensions that refer to anything
/// removed are removed too. Objects on a locked layer are not erased. Undo restores everything.
///
/// A constraint or dimension is erased on its own by naming it (`ERASE #20`); the geometry stays where it
/// is.
struct EraseCommand: CADCommand {
    var spec: CommandSpec {
        CommandSpec(
            name: "ERASE", aliases: ["E"], summary: "Remove objects",
            arguments: [
                .init(name: "object", prompt: "Select objects:", kind: .reference, repeats: true)
            ])
    }

    func run(_ invocation: Invocation, in tx: inout CAD.Transaction) throws -> CommandOutput {
        let document = tx.document
        let space = document.modelSpace

        var cursor = invocation.cursor()
        guard !cursor.isAtEnd else {
            throw cursor.error("ERASE needs at least one object, such as ERASE #12")
        }
        let objects = try ObjectSet.read(count: cursor.remaining, from: &cursor, command: "ERASE", document: document,
                                         takesConstraints: true)
        try objects.rejectLocked(in: document)
        let erasedEntities = objects.entities
        let erasedPaths = objects.paths

        // A point goes only when nothing that stays uses it.
        var stillUsed = Set<CAD.ID>()
        for (id, entity) in space.entities where !erasedEntities.contains(id) {
            stillUsed.formUnion(entity.curve.pointIDs)
        }
        var erasedPoints = Set<CAD.ID>()
        for id in erasedEntities {
            guard let entity = space.entities[id] else {
                continue
            }
            for point in entity.curve.pointIDs where !stillUsed.contains(point) {
                erasedPoints.insert(point)
            }
        }

        let gone = erasedEntities.union(erasedPaths).union(erasedPoints)
        let erasedConstraints = space.constraints
            .filter { !Set($0.value.refs).isDisjoint(with: gone) || objects.constraints.contains($0.key) }
            .keys
            .sorted()

        // Constraints first, then paths, entities and points, so undo (the reverse) brings the points
        // back before the objects that use them.
        for id in erasedConstraints {
            try tx.apply(.removeConstraint(id: id))
        }
        for id in erasedPaths.sorted() {
            try tx.apply(.removePath(id: id))
        }
        for id in erasedEntities.sorted() {
            try tx.apply(.removeEntity(id: id))
        }
        for id in erasedPoints.sorted() {
            try tx.apply(.removePoint(id: id))
        }

        var message = "Erased \(erasedEntities.count) object\(erasedEntities.count == 1 ? "" : "s")"
        if erasedEntities.isEmpty {
            message = "Erased \(erasedConstraints.count) constraint\(erasedConstraints.count == 1 ? "" : "s")"
        } else if !erasedConstraints.isEmpty {
            message += " and \(erasedConstraints.count) constraint\(erasedConstraints.count == 1 ? "" : "s")"
        }
        return CommandOutput(messages: [message])
    }
}
