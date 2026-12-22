import CADModel

/// `DRAG` (`DR`): pulls a point, or a whole object, toward a place, and lets the constraints decide where
/// everything ends up (step 9.7).
///
/// ```text
/// DRAG #4.end 60,40         the end of line #4 toward 60,40
/// DR #12 @10,0              a point (or POINT object), 10 to the right of where it is
/// DRAG #4 50,0 @10,5        line #4, all its points by the move from 50,0 to 60,5
/// ```
///
/// With one point after the reference, the reference is a point of the model (`#12`, `#4.start`, `#4.end`,
/// `#4.center`, or a POINT object) and the point is the place it goes to; a relative point is measured from
/// where it is. With two points the reference is an object (a line, arc, circle or spline) and all of its
/// points move by the difference of the two, as MOVE would.
///
/// Unlike MOVE, DRAG never takes objects apart: a point that other objects share is dragged with them, and
/// the solver then moves what the constraints tie to it, as little as it can. When the constraints allow
/// it, the dragged points end exactly where they were pulled. When they do not (a fixed point, a line of
/// driving length), the solver finds the nearest place they allow, and the message says where the point
/// stopped. Nothing is ever refused because of constraints, and no constraint is removed.
///
/// While the mouse moves, the app calls `preview("DRAG #4.end x,y")` with the cursor: that is live
/// solving, and the geometry is the same as `execute` with the same text gives when the button is
/// released. One `DRAG` is one undo step. Objects on a locked layer cannot be dragged.
struct DragCommand: CADCommand {
    var spec: CommandSpec {
        CommandSpec(
            name: "DRAG", aliases: ["DR"], summary: "Drag a point or an object, solving the constraints",
            arguments: [
                .init(name: "point or object", prompt: "Select a point or an object:", kind: .reference),
                .init(name: "first point", prompt: "Specify the point to drag to, or a base point:", kind: .point),
                .init(name: "second point", prompt: "Specify the second point:", kind: .point, isRequired: false)
            ])
    }

    func run(_ invocation: Invocation, in tx: inout CAD.Transaction) throws -> CommandOutput {
        let document = tx.document
        let space = document.modelSpace

        var cursor = invocation.cursor()
        let (reference, token) = try cursor.reference("a point or an object")
        let targets: [CAD.ID: SIMD2<Double>]
        let dragged: String
        let owners: [CAD.ID]
        if cursor.remaining == 1 {
            let target = try ConstraintTarget.read(reference, token: token, in: document)
            guard case .point(let id) = target, let from = space.points[id]?.position else {
                throw cursor.error("\(reference.text) is an object; drag a point of it (\(reference.text).end), "
                                   + "or give a base point and a second point", at: token)
            }
            let to = try cursor.point("point to drag to", base: from, in: document)
            targets = [id: to.position]
            dragged = "#\(id)"
            owners = space.entities.keys.sorted().filter { space.entities[$0]!.curve.pointIDs.contains(id) }
        } else {
            let id = try ReferenceResolver.entity(reference, in: document, token: token)
            guard let entity = space.entities[id] else {
                throw cursor.error("there is no object #\(id)", at: token)
            }
            if case .raw = entity.curve {
                throw cursor.error("#\(id) is a record the library does not understand", at: token)
            }
            let base = try cursor.point("base point", base: nil, in: document)
            let second = try cursor.point("second point", base: base.position, in: document)
            let delta = second.position - base.position
            var out: [CAD.ID: SIMD2<Double>] = [:]
            for p in entity.curve.pointIDs {
                if let position = space.points[p]?.position {
                    out[p] = position + delta
                }
            }
            targets = out
            dragged = "#\(id)"
            owners = [id]
        }
        try cursor.expectEnd()

        for id in owners {
            guard let entity = space.entities[id],
                  let layer = document.tables.layers[entity.layer], layer.isLocked else {
                continue
            }
            throw cursor.error("#\(id) is on the locked layer \"\(layer.name)\"", at: token)
        }

        if let result = try invocation.solver.drag(document, targets: targets) {
            try tx.apply(result.operations(in: document))
        } else {
            // A solver without a drag of its own: the solve step holds the moved points where they are
            // when it can, otherwise it finds a place the constraints allow.
            for id in targets.keys.sorted() where space.points[id]?.position != targets[id] {
                try tx.apply(.movePoint(id: id, to: targets[id]!))
            }
            try SolveStep.run(invocation.solver, before: document, in: &tx)
        }

        let ids = targets.keys.sorted()
        var missed = 0.0
        for id in ids {
            if let p = tx.document.position(of: id) {
                missed = Swift.max(missed, p.distance(to: targets[id]!))
            }
        }
        let tolerance = document.header.tolerances.join
        if ids.count == 1, let p = tx.document.position(of: ids[0]) {
            if missed <= tolerance {
                return solved(["Dragged \(dragged) to \(CommandText.point(p))"])
            }
            return solved(["Dragged \(dragged) toward \(CommandText.point(targets[ids[0]]!)); "
                                            + "the constraints stopped it at \(CommandText.point(p))"])
        }
        if missed <= tolerance {
            return solved(["Dragged \(dragged)"])
        }
        return solved(["Dragged \(dragged) as far as the constraints allow; it is up to "
                                        + "\(NumberText.format(missed)) from where it was pulled"])
    }

    private func solved(_ messages: [String]) -> CommandOutput {
        var output = CommandOutput(messages: messages)
        output.isSolved = true
        return output
    }
}
