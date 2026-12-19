import CADModel

/// `MOVE` (`M`): moves objects from a base point to a second point.
///
/// ```text
/// MOVE #4 #6 0,0 @30,10     two objects, from 0,0 by 30,10
/// M #11 #11.center 80,40    a circle, from its center to 80,40
/// ```
///
/// The objects are the leading `#12` references; then come the base point and the second point (any point
/// input: coordinates, `@x,y`, `@distance<angle`, `#12.end`). A relative second point is measured from the
/// base point. A polyline or slot moves whole when any one of its segments is named.
///
/// Objects that share a point stay together when they are moved together. A point that an object that is
/// not moved also uses is not dragged along: the moved objects get a copy of it, so they come away from
/// the others instead of stretching them. Locked layers cannot be moved.
struct MoveCommand: CADCommand {
    var spec: CommandSpec {
        CommandSpec(
            name: "MOVE", aliases: ["M"], summary: "Move objects",
            arguments: [
                .init(name: "object", prompt: "Select objects:", kind: .reference, repeats: true),
                .init(name: "base point", prompt: "Specify base point:", kind: .point),
                .init(name: "second point", prompt: "Specify second point:", kind: .point)
            ])
    }

    func run(_ invocation: Invocation, in tx: inout CAD.Transaction) throws -> CommandOutput {
        let document = tx.document
        let space = document.modelSpace

        var cursor = invocation.cursor()
        let count = ObjectSet.leadingCount(in: cursor, reserving: 2)
        guard count > 0 else {
            throw cursor.error("MOVE needs objects, a base point and a second point, such as MOVE #4 0,0 @10,0")
        }
        let objects = try ObjectSet.read(count: count, from: &cursor, command: "MOVE", document: document)
        let base = try cursor.point("base point", base: nil, in: document)
        let second = try cursor.point("second point", base: base.position, in: document)
        try cursor.expectEnd()
        try objects.rejectLocked(in: document)
        try objects.rejectRaw(command: "MOVE", in: document)

        let delta = second.position - base.position
        guard delta.x != 0 || delta.y != 0 else {
            throw cursor.error("the second point is the base point, so nothing would move")
        }

        // Points that something that stays also uses are copied, not dragged.
        let moved = objects.points(in: document)
        var shared = Set<CAD.ID>()
        for (id, entity) in space.entities where !objects.entities.contains(id) {
            for point in entity.curve.pointIDs where moved.contains(point) {
                shared.insert(point)
            }
        }
        var replacement: [CAD.ID: CAD.ID] = [:]
        for old in shared.sorted() {
            guard let position = space.points[old]?.position else {
                continue
            }
            let new = tx.allocateID()
            try tx.apply(.addPoint(id: new, CAD.Point(position + delta)))
            replacement[old] = new
        }
        for old in moved.sorted() where replacement[old] == nil {
            guard let position = space.points[old]?.position else {
                continue
            }
            try tx.apply(.movePoint(id: old, to: position + delta))
        }
        if !replacement.isEmpty {
            for id in objects.entities.sorted() {
                guard let entity = space.entities[id] else {
                    continue
                }
                var changed = entity
                changed.curve = entity.curve.replacingPoints { replacement[$0] ?? $0 }
                if changed != entity {
                    try tx.apply(.setEntity(id: id, changed))
                }
            }
        }

        let n = objects.entities.count
        return CommandOutput(messages: ["Moved \(n) object\(n == 1 ? "" : "s") by \(CommandText.point(delta))"])
    }
}
