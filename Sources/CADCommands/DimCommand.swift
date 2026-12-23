import CADModel
import CADSolver

/// `DIM`: a dimension annotation (step 10.3).
///
/// ```text
/// DIM #4                        a line: its length; a circle: its diameter; an arc: its radius
/// DIM #4 #7                     two lines: the angle between them
/// DIM #4.start #9.end           two points: the distance; a point and a line: the distance between them
/// DIM #4 AT 50,-15              places the label
/// DIM L #4 AT 50,-15            linear: horizontal or vertical, chosen by where the label is (H and V force it)
/// DIM A #4 / DIM R #9 / DIM D #9 / DIM AN #4 #7    aligned, radius, diameter, angular
/// ```
///
/// A dimension annotation is linked to the dimensions of the drawing: when a dimension of the same kind already
/// measures the same objects (a driving dimension made with DIMCONSTRAINT, or one inferred by REC), DIM uses it
/// and only moves its label when AT is given, so there is never a second, conflicting size. Otherwise DIM adds a
/// driven (reference) dimension, which reports the size and follows the geometry but never moves it; make it drive
/// with `DCON EDIT #n 120 DRIVING`. All dimensions are drawn by `Snapshot.dimensionBatch`. One command is one undo
/// step.
struct DimCommand: CADCommand {
    private enum Kind: String, CaseIterable {
        case aligned = "A", linear = "L", horizontal = "H", vertical = "V", angular = "AN", radius = "R", diameter = "D"
    }

    private static let words: [String: Kind] = [
        "A": .aligned, "ALIGNED": .aligned,
        "L": .linear, "LINEAR": .linear,
        "H": .horizontal, "HORIZONTAL": .horizontal,
        "V": .vertical, "VERTICAL": .vertical,
        "AN": .angular, "ANGULAR": .angular, "ANGLE": .angular,
        "R": .radius, "RADIUS": .radius,
        "D": .diameter, "DIAMETER": .diameter
    ]

    var spec: CommandSpec {
        CommandSpec(
            name: "DIM", aliases: ["DIMENSION"], summary: "Dimension objects: show their size, linked to the drawing's dimensions",
            arguments: [
                .init(name: "type",
                      prompt: "Select objects or [Aligned/Linear/Horizontal/Vertical/ANgular/Radius/Diameter]:",
                      kind: .keyword,
                      isRequired: false,
                      options: [.init(keyword: "A", label: "Aligned"),
                                .init(keyword: "L", label: "Linear"),
                                .init(keyword: "H", label: "Horizontal"),
                                .init(keyword: "V", label: "Vertical"),
                                .init(keyword: "AN", label: "ANgular"),
                                .init(keyword: "R", label: "Radius"),
                                .init(keyword: "D", label: "Diameter")]),
                .init(name: "object", prompt: "Select objects or points (#12, #12.end):", kind: .reference, repeats: true),
                .init(name: "label",
                      prompt: "Specify dimension line location [AT]:",
                      kind: .point,
                      isRequired: false,
                      options: [.init(keyword: "AT", label: "At")])
            ])
    }

    func run(_ invocation: Invocation, in tx: inout CAD.Transaction) throws -> CommandOutput {
        var cursor = invocation.cursor()
        let document = tx.document
        let typeToken = cursor.peek()?.token
        var requested: Kind?
        if let word = cursor.takeWord(Array(Self.words.keys)) {
            requested = Self.words[word.uppercased()]
        }
        var targets: [ConstraintTarget] = []
        var tokens: [CommandToken] = []
        while let next = cursor.peek(), case .reference = next.value {
            let (reference, token) = try cursor.reference("object or point")
            targets.append(try ConstraintTarget.read(reference, token: token, in: document))
            tokens.append(token)
        }
        guard !targets.isEmpty else {
            throw cursor.error("DIM needs the objects to dimension, such as DIM #4", at: cursor.peek()?.token ?? typeToken)
        }
        var label: SIMD2<Double>?
        if cursor.takeWord(["AT"]) != nil {
            label = try cursor.point("label position", base: nil, in: document).position
        }
        try cursor.expectEnd()

        let kind = try modelKind(requested, targets, tokens: tokens, label: label, cursor: cursor, in: document)
        let refs = targets.map { $0.id }
        for i in 1..<Swift.max(1, refs.count) where refs[..<i].contains(refs[i]) {
            throw cursor.error("#\(refs[i]) is named twice", at: tokens[i])
        }

        // Linked: a dimension that already measures this.
        let space = document.modelSpace
        if let existing = space.constraints.keys.sorted().first(where: { id in
            let c = space.constraints[id]!
            return c.kind == kind && Set(c.refs) == Set(refs) && c.refs.count == refs.count
        }) {
            var c = space.constraints[existing]!
            let role = c.dimension!.isDriving ? "driving" : "driven"
            guard let label, label != c.dimension!.labelPosition else {
                return CommandOutput(messages: ["Dimension #\(existing) (\(role)) already shows this "
                                                + DimConstraintCommand.name(kind)])
            }
            c.dimension!.labelPosition = label
            try tx.apply(.setConstraint(id: existing, c))
            return CommandOutput(messages: ["Moved the label of dimension #\(existing) (\(role))"])
        }

        var constraint = CAD.Constraint(kind, refs: refs, dimension: .init(value: 0, isDriving: false))
        let value: Double
        do {
            value = try CAD.DimensionMeasure.value(of: constraint, in: document)
        } catch let error as CAD.ModelError {
            throw CommandError(error.message, range: tokens.first?.range)
        }
        constraint.dimension!.value = value
        constraint.dimension!.labelPosition = label ?? Self.defaultLabel(constraint, in: document)
        let id = tx.allocateID()
        try tx.apply(.addConstraint(id: id, constraint))
        let on = refs.map { "#\($0)" }.joined(separator: ", ")
        return CommandOutput(messages: ["Dimension #\(id): \(DimConstraintCommand.name(kind)) "
                                        + "\(DimConstraintCommand.text(kind, value)) on \(on) (driven)"],
                             createdIDs: [id])
    }

    /// The kind of dimension: the one asked for, or the one the references call for.
    private func modelKind(_ requested: Kind?,
                           _ t: [ConstraintTarget],
                           tokens: [CommandToken],
                           label: SIMD2<Double>?,
                           cursor: ArgumentCursor,
                           in document: CAD.Document) throws -> CAD.Constraint.Kind {
        let isPair = (t.count == 1 && t[0].isLine) || (t.count == 2 && t[0].isPoint && t[1].isPoint)
        let isPointLine = t.count == 2 && ((t[0].isPoint && t[1].isLine) || (t[0].isLine && t[1].isPoint))
        let isAngle = t.count == 2 && t[0].isLine && t[1].isLine
        let isRound = t.count == 1 && t[0].isRound
        func fail(_ what: String) -> CommandError {
            cursor.error(what, at: tokens.first)
        }
        switch requested {
        case nil:
            if isPair || isPointLine {
                return .distance
            }
            if isAngle {
                return .angle
            }
            if isRound, case .round(let id) = t[0] {
                if case .circle? = document.modelSpace.entities[id]?.curve {
                    return .diameter
                }
                return .radius
            }
            throw fail("DIM takes a line, two points, a point and a line, two lines, or a circle or arc")
        case .aligned?:
            guard isPair || isPointLine else {
                throw fail("ALIGNED takes a line, two points, or a point and a line")
            }
            return .distance
        case .horizontal?, .vertical?, .linear?:
            guard isPair else {
                throw fail("a linear dimension takes a line or two points")
            }
            if requested == .horizontal {
                return .horizontalDistance
            }
            if requested == .vertical {
                return .verticalDistance
            }
            let probe = CAD.Constraint(.distance, refs: t.map { $0.id }, dimension: .init(value: 0))
            guard case let .aligned(a, b)? = document.dimensionMeasurement(of: probe) else {
                return .horizontalDistance
            }
            if let label {
                // As AutoCAD: a label above or below the points measures across X, one beside them across Y.
                let low = Swift.min(a.y, b.y)
                let high = Swift.max(a.y, b.y)
                let left = Swift.min(a.x, b.x)
                let right = Swift.max(a.x, b.x)
                if label.y > high || label.y < low {
                    if label.x >= left && label.x <= right {
                        return .horizontalDistance
                    }
                }
                if label.x > right || label.x < left {
                    if label.y >= low && label.y <= high {
                        return .verticalDistance
                    }
                }
            }
            return abs(b.x - a.x) >= abs(b.y - a.y) ? .horizontalDistance : .verticalDistance
        case .angular?:
            guard isAngle else {
                throw fail("ANGULAR takes two lines")
            }
            return .angle
        case .radius?, .diameter?:
            guard isRound else {
                throw fail("\(requested == .radius ? "RADIUS" : "DIAMETER") takes a circle or arc")
            }
            return requested == .radius ? .radius : .diameter
        }
    }

    /// Where a label goes when none is given: beside the middle of a distance (the layout keeps it clear of the
    /// geometry), outside a circle up and to the right, inside an angle.
    static func defaultLabel(_ constraint: CAD.Constraint, in document: CAD.Document) -> SIMD2<Double> {
        switch document.dimensionMeasurement(of: constraint) {
        case let .aligned(a, b)?, let .horizontal(a, b)?, let .vertical(a, b)?:
            return (a + b) / 2
        case let .radius(c, r)?, let .diameter(c, r)?:
            return c + SIMD2<Double>(1, 1) / 2.squareRoot() * (r * 1.4)
        case let .angle(first, second)?:
            return (first.0 + first.1 + second.0 + second.1) / 4
        default:
            return .zero
        }
    }
}
