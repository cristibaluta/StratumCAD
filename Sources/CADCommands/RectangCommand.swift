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
///
/// Inferred constraints (step 9.5, when the session's inference is on): the bottom and top sides are
/// horizontal and the others vertical; a typed size (`@120,80`, `D 120 80`, or parameters such as
/// `D stock_w stock_h`) gives a driving horizontal distance on the first side and a vertical distance on
/// the second; a new corner typed at 0,0 is fixed; a corner snapped to `#12.mid` stays at that middle. So
/// `REC 0,0 @120,80` is fully constrained.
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
        let a = input.first.resolved.position
        let c = input.opposite.position

        // The four corners in drawing order. The first and third may be existing points.
        let corners = [input.first.resolved,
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

        let layer = tx.document.currentLayerID
        var created: [CAD.ID] = []
        for i in 0..<4 {
            let id = tx.allocateID()
            let curve = CAD.Curve.line(start: pointIDs[i], end: pointIDs[(i + 1) % 4])
            try tx.apply(.addEntity(id: id, CAD.Entity(curve: curve, layer: layer)))
            created.append(id)
        }

        let message = "Rectangle: width \(NumberText.format(abs(c.x - a.x))), "
            + "height \(NumberText.format(abs(c.y - a.y)))"
        var output = CommandOutput(messages: [message], createdIDs: created)
        output.inferred = infer(input, pointIDs: pointIDs, lines: created, document: tx.document,
                                parameters: invocation.parameters)
        return output
    }

    private func infer(_ input: Input,
                       pointIDs: [CAD.ID],
                       lines: [CAD.ID],
                       document: CAD.Document,
                       parameters: CAD.GlobalParameters) -> [InferredConstraint] {
        var inference = Inference(document: document, parameters: parameters)
        inference.point(input.first, pointID: pointIDs[0])
        if let typed = input.oppositeTyped {
            inference.point(typed, pointID: pointIDs[2])
        }
        inference.add(.alignment, .horizontal, [lines[0]])
        inference.add(.alignment, .vertical, [lines[1]])
        inference.add(.alignment, .horizontal, [lines[2]])
        inference.add(.alignment, .vertical, [lines[3]])
        if let size = input.size {
            let a = input.first.resolved.position
            let c = input.opposite.position
            inference.dimension(.horizontalDistance, [lines[0]], value: size.x, expression: input.sizeExpressions.0,
                                label: SIMD2((a.x + c.x) / 2, a.y))
            inference.dimension(.verticalDistance, [lines[1]], value: size.y, expression: input.sizeExpressions.1,
                                label: SIMD2(c.x, (a.y + c.y) / 2))
        }
        return inference.items
    }

    // MARK: reading the command text

    private struct Input {
        var first: TypedPoint
        var opposite: ResolvedPoint
        /// How the opposite corner was given, when it was given as a point.
        var oppositeTyped: TypedPoint?
        /// The typed width and height (`D`, or `@x,y`), signed; nil for an absolute corner or a snap.
        var size: SIMD2<Double>?
        /// The parameter expressions the width and height came from.
        var sizeExpressions: (String?, String?) = (nil, nil)
    }

    private func read(_ invocation: Invocation, document: CAD.Document) throws -> Input {
        var cursor = invocation.cursor()
        let join = document.header.tolerances.join

        let firstTyped = try cursor.typedPoint("first corner", base: nil, in: document)
        let first = firstTyped.resolved

        if cursor.takeWord(["D", "Dimensions"]) != nil {
            let widthToken = cursor.peek()?.token
            let widthExpression = cursor.linkedExpression()
            let width = try cursor.length("width")
            let heightToken = cursor.peek()?.token
            let heightExpression = cursor.linkedExpression()
            let height = try cursor.length("height")
            try cursor.expectEnd()
            guard abs(width) > join else {
                throw cursor.error("the width must not be zero", at: widthToken)
            }
            guard abs(height) > join else {
                throw cursor.error("the height must not be zero", at: heightToken)
            }
            return Input(first: firstTyped,
                         opposite: ResolvedPoint(position: first.position + SIMD2(width, height)),
                         size: SIMD2(width, height),
                         sizeExpressions: (widthExpression, heightExpression))
        }

        let token = cursor.peek()?.token
        let oppositeTyped = try cursor.typedPoint("opposite corner", base: first.position, in: document)
        let opposite = oppositeTyped.resolved
        try cursor.expectEnd()
        guard abs(opposite.position.x - first.position.x) > join else {
            throw cursor.error("the two corners have the same X, so the rectangle would have no width",
                               at: token)
        }
        guard abs(opposite.position.y - first.position.y) > join else {
            throw cursor.error("the two corners have the same Y, so the rectangle would have no height",
                               at: token)
        }
        var input = Input(first: firstTyped, opposite: opposite, oppositeTyped: oppositeTyped)
        if case .relative(let d)? = oppositeTyped.input {
            input.size = d
            if let parts = Inference.components(oppositeTyped.token.text, separator: ",") {
                input.sizeExpressions = (Inference.linked(parts.0, invocation.parameters),
                                         Inference.linked(parts.1, invocation.parameters))
            }
        }
        return input
    }
}
