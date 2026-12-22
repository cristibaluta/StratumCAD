import Foundation
import CADModel

/// `CIRCLE` (`C`): a circle from its center and radius, its center and diameter, two points on the
/// diameter, or three points on the circle.
///
/// ```text
/// C 0,0 25                  center and radius
/// CIRCLE 0,0 D 50           center and diameter
/// CIRCLE 2P -25,0 25,0      the two points are the ends of a diameter
/// CIRCLE 3P 0,0 40,0 0,30   the circle that passes through all three points
/// CIRCLE #12.end 10         the center is an existing point: the circle shares it
/// ```
///
/// The center is a point of the document, like the end of a line. In the center forms, a center given
/// as a reference (`#12.end`, `#12.center`) is reused, so concentric circles share one center. The
/// 2P and 3P forms compute a new center, and the points typed there only place the circle: they are
/// not stored. Lengths take a unit (`1in`, `25mm`). In `spec(for:)` the 2P and 3P options replace the
/// center and radius arguments.
///
/// Inferred constraints (step 9.5, when the session's inference is on): in the center forms, the typed
/// radius or diameter becomes a driving dimension (following a parameter such as `hole_d/2`), a new center
/// typed at 0,0 is fixed, and a center snapped to `#12.mid` stays at the middle of that line. The 2P and 3P
/// forms infer nothing.
struct CircleCommand: CADCommand {
    var spec: CommandSpec {
        CommandSpec(
            name: "CIRCLE", aliases: ["C"], summary: "Draw a circle",
            arguments: [
                .init(name: "center",
                      prompt: "Specify center point or [2P/3P]:",
                      kind: .point,
                      options: [.init(keyword: "2P", label: "Two points on the diameter"),
                                .init(keyword: "3P", label: "Three points on the circle")]),
                .init(name: "radius",
                      prompt: "Specify radius or [Diameter]:",
                      kind: .length,
                      options: [.init(keyword: "D", label: "Diameter")])
            ])
    }

    func run(_ invocation: Invocation, in tx: inout CAD.Transaction) throws -> CommandOutput {
        let input = try read(invocation, document: tx.document)

        let centerID: CAD.ID
        if let existing = input.center.pointID {
            centerID = existing
        } else {
            centerID = tx.allocateID()
            try tx.apply(.addPoint(id: centerID, CAD.Point(input.center.position)))
        }

        let layer = tx.document.currentLayerID
        let id = tx.allocateID()
        let curve = CAD.Curve.circle(center: centerID, radius: input.radius)
        try tx.apply(.addEntity(id: id, CAD.Entity(curve: curve, layer: layer)))

        let message = "Circle #\(id): center \(NumberText.format(input.center.position.x)),"
            + "\(NumberText.format(input.center.position.y)), radius \(NumberText.format(input.radius))"
        var output = CommandOutput(messages: [message], createdIDs: [id])
        if let typed = input.typedCenter {
            var inference = Inference(document: tx.document, parameters: invocation.parameters)
            inference.point(typed, pointID: centerID)
            let label = input.center.position + SIMD2<Double>(1, 1) / 2.squareRoot() * input.radius
            if input.isDiameter {
                inference.dimension(.diameter, [id], value: input.radius * 2, expression: input.expression, label: label)
            } else {
                inference.dimension(.radius, [id], value: input.radius, expression: input.expression, label: label)
            }
            output.inferred = inference.items
        }
        return output
    }

    // MARK: reading the command text

    private struct Input {
        var center: ResolvedPoint
        var radius: Double
        /// The center forms only: how the center was given, and how the size was typed.
        var typedCenter: TypedPoint?
        var isDiameter = false
        var expression: String?
    }

    private func read(_ invocation: Invocation, document: CAD.Document) throws -> Input {
        var cursor = invocation.cursor()
        let tolerances = document.header.tolerances

        if let mode = cursor.takeWord(["2P", "3P"]) {
            let count = mode == "2P" ? 2 : 3
            var points: [ResolvedPoint] = []
            var tokens: [CommandToken] = []
            for i in 0..<count {
                let token = cursor.peek()?.token
                let p = try cursor.point("point \(i + 1) of \(mode)", base: points.last?.position, in: document)
                if let token {
                    tokens.append(token)
                }
                for earlier in 0..<points.count {
                    if tolerances.coincide(points[earlier].position, p.position) {
                        throw cursor.error("this point is the same as point \(earlier + 1), "
                                           + "so no circle can be made",
                                           at: token)
                    }
                }
                points.append(p)
            }
            try cursor.expectEnd()

            let a = points[0].position
            let b = points[1].position
            if count == 2 {
                return Input(center: ResolvedPoint(position: (a + b) * 0.5),
                             radius: a.distance(to: b) / 2)
            }

            // Circumscribed circle of the triangle a, b, c, worked out relative to a so large
            // coordinates do not lose accuracy.
            let c = points[2].position
            let ab = b - a
            let ac = c - a
            let cross = ab.cross(ac)
            guard abs(cross) > tolerances.angle * ab.length * ac.length else {
                throw cursor.error("the three points are on one straight line, so no circle passes through them",
                                   at: tokens.last)
            }
            let d = 2 * cross
            let abSquared = ab.lengthSquared
            let acSquared = ac.lengthSquared
            let offset = SIMD2<Double>((ac.y * abSquared - ab.y * acSquared) / d,
                                       (ab.x * acSquared - ac.x * abSquared) / d)
            let radius = offset.length
            guard radius.isFinite else {
                throw cursor.error("the circle through these points is too large", at: tokens.last)
            }
            return Input(center: ResolvedPoint(position: a + offset), radius: radius)
        }

        let typedCenter = try cursor.typedPoint("center point", base: nil, in: document)
        let center = typedCenter.resolved
        let isDiameter = cursor.takeWord(["D", "Diameter"]) != nil
        let what = isDiameter ? "diameter" : "radius"
        let valueToken = cursor.peek()?.token
        let expression = cursor.linkedExpression()
        let value = try cursor.length(what)
        guard value > 0 else {
            throw cursor.error("the \(what) must be greater than zero", at: valueToken)
        }
        try cursor.expectEnd()
        return Input(center: center,
                     radius: isDiameter ? value / 2 : value,
                     typedCenter: typedCenter,
                     isDiameter: isDiameter,
                     expression: expression)
    }
}
