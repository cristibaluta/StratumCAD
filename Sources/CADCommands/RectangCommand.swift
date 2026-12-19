import CADModel

/// `RECTANG` (`REC`): a rectangle with its sides along the X and Y axes, from two opposite corners or
/// from one corner with a typed width and height.
///
/// ```text
/// REC 0,0 120,80            two opposite corners
/// REC 0,0 @120,80           the second corner relative to the first
/// REC 0,0 D 120 80          one corner, width (along X) and height (along Y)
/// REC 0,0 D -30 20          a negative size goes the other way: left of and above the corner
/// REC #4.start #4.end       corners given as references are shared, not copied
/// ```
///
/// The result is four lines that share four points, like a closed `LINE`; it makes no path record
/// (PLINE does, step 5.5). The lines run from the first corner along X, then Y, back along X and
/// down Y. A corner given as a reference is reused, so a rectangle can be joined to existing
/// geometry. Lengths take a unit (`1in`, `25mm`). In `spec(for:)` the `D` option replaces the opposite
/// corner argument with a width and a height.
struct RectangCommand: CADCommand {
    var spec: CommandSpec {
        CommandSpec(
            name: "RECTANG", aliases: ["REC"], summary: "Draw a rectangle",
            arguments: [
                .init(name: "first", prompt: "Specify first corner point:", kind: .point),
                .init(name: "other",
                      prompt: "Specify other corner point or [Dimensions]:",
                      kind: .point,
                      options: [.init(keyword: "D", label: "Dimensions")])
            ])
    }

    func run(_ invocation: Invocation, in tx: inout CAD.Transaction) throws -> CommandOutput {
        let input = try read(invocation, document: tx.document)
        let a = input.first.position
        let c = input.opposite.position

        // The four corners in drawing order. The first and third may be existing points.
        let corners = [input.first,
                       ResolvedPoint(position: SIMD2(c.x, a.y)),
                       input.opposite,
                       ResolvedPoint(position: SIMD2(a.x, c.y))]

        // Points first, then the lines, so IDs come out in a fixed order.
        var pointIDs: [CAD.ID] = []
        for corner in corners {
            if let existing = corner.pointID {
                pointIDs.append(existing)
            } else {
                let id = tx.allocateID()
                try tx.apply(.addPoint(id: id, CAD.Point(corner.position)))
                pointIDs.append(id)
            }
        }

        let layer = tx.document.tables.layerZeroID
        var created: [CAD.ID] = []
        for i in 0..<4 {
            let id = tx.allocateID()
            let curve = CAD.Curve.line(start: pointIDs[i], end: pointIDs[(i + 1) % 4])
            try tx.apply(.addEntity(id: id, CAD.Entity(curve: curve, layer: layer)))
            created.append(id)
        }

        let message = "Rectangle: width \(NumberText.format(abs(c.x - a.x))), "
            + "height \(NumberText.format(abs(c.y - a.y)))"
        return CommandOutput(messages: [message], createdIDs: created)
    }

    // MARK: reading the command text

    private struct Input {
        var first: ResolvedPoint
        var opposite: ResolvedPoint
    }

    private func read(_ invocation: Invocation, document: CAD.Document) throws -> Input {
        var cursor = invocation.cursor()
        let join = document.header.tolerances.join

        let first = try cursor.point("first corner", base: nil, in: document)

        if cursor.takeWord(["D", "Dimensions"]) != nil {
            let widthToken = cursor.peek()?.token
            let width = try cursor.length("width")
            let heightToken = cursor.peek()?.token
            let height = try cursor.length("height")
            try cursor.expectEnd()
            guard abs(width) > join else {
                throw cursor.error("the width must not be zero", at: widthToken)
            }
            guard abs(height) > join else {
                throw cursor.error("the height must not be zero", at: heightToken)
            }
            return Input(first: first,
                         opposite: ResolvedPoint(position: first.position + SIMD2(width, height)))
        }

        let token = cursor.peek()?.token
        let opposite = try cursor.point("opposite corner", base: first.position, in: document)
        try cursor.expectEnd()
        guard abs(opposite.position.x - first.position.x) > join else {
            throw cursor.error("the two corners have the same X, so the rectangle would have no width",
                               at: token)
        }
        guard abs(opposite.position.y - first.position.y) > join else {
            throw cursor.error("the two corners have the same Y, so the rectangle would have no height",
                               at: token)
        }
        return Input(first: first, opposite: opposite)
    }
}
