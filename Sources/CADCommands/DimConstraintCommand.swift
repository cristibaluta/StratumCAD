import CADModel
import CADSolver
import Foundation

/// `DIMCONSTRAINT` (`DCON`): adds a dimensional constraint, or edits one (step 9.3).
///
/// ```text
/// DCON ALIGNED #4 50                length of a line (A); or two points, or a point and a line
/// DCON HORIZONTAL #4 120            horizontal distance across a line, or between two points (H)
/// DCON VERTICAL #4.start #9.end 80  vertical distance (V)
/// DCON ANGULAR #4 #7 30             angle between two lines, in degrees (AN)
/// DCON RADIUS #9 10                 radius of a circle or arc (R)
/// DCON DIAMETER #9 20               diameter of a circle or arc (D)
/// DCON R #9                         no value: the size the geometry has now
/// DCON A #4 DRIVEN                  a driven (reference) dimension: it reports, and never moves anything
/// DCON A #4 50 AT 100,20            places the label
///
/// DCON EDIT #12 60                  a new value: the geometry moves to match it (E)
/// DCON EDIT #12 DRIVEN              makes a dimension driven; DRIVING makes it drive again
/// DCON EDIT #12 AT 100,30           moves the label
/// ```
///
/// A driving dimension sets the size, and the solver moves the geometry as little as it can to match it; a
/// driven one is measured from the geometry and kept up to date. A value may be a number, a length such as
/// `2in`, a parameter or an expression; it is read once, so the dimension keeps the number. Horizontal and
/// vertical distances and angles keep the direction the geometry has: `DCON H #4 120` on a line drawn right
/// to left keeps it right to left, and an angle opens the way it already does (a negative value turns it
/// round). A dimension that conflicts with other constraints, or only repeats them, is refused, naming the
/// constraints concerned, and nothing changes. Remove a dimension with `ERASE #12`. One command is one undo
/// step.
struct DimConstraintCommand: CADCommand {
    private struct Option {
        let kind: CAD.Constraint.Kind?
        let keywords: [String]
        let label: String
    }

    private static let options: [Option] = [
        Option(kind: .distance, keywords: ["ALIGNED", "A"], label: "Aligned"),
        Option(kind: .horizontalDistance, keywords: ["HORIZONTAL", "H"], label: "Horizontal"),
        Option(kind: .verticalDistance, keywords: ["VERTICAL", "V"], label: "Vertical"),
        Option(kind: .angle, keywords: ["ANGULAR", "AN", "ANGLE"], label: "ANgular"),
        Option(kind: .radius, keywords: ["RADIUS", "R", "RADIAL"], label: "Radius"),
        Option(kind: .diameter, keywords: ["DIAMETER", "D"], label: "Diameter"),
        Option(kind: nil, keywords: ["EDIT", "E"], label: "Edit")
    ]

    var spec: CommandSpec {
        CommandSpec(
            name: "DIMCONSTRAINT", aliases: ["DCON"], summary: "Add or edit a dimensional constraint",
            arguments: [
                .init(name: "type",
                      prompt: "Enter dimension type [Aligned/Horizontal/Vertical/ANgular/Radius/Diameter/Edit]:",
                      kind: .keyword,
                      options: Self.options.map { .init(keyword: $0.keywords[1], label: $0.label) }),
                .init(name: "object",
                      prompt: "Select objects or points (#12, #12.end), or the dimension to edit:",
                      kind: .reference,
                      repeats: true),
                .init(name: "value",
                      prompt: "Enter value <as drawn>:",
                      kind: .length,
                      isRequired: false)
            ])
    }

    /// What follows the references: all optional.
    private struct Tail {
        var value: Double?
        var valueToken: CommandToken?
        /// The expression the value came from, when it uses the drawing's own parameters (step 9.4).
        var expression: String?
        var driving: Bool?
        var label: SIMD2<Double>?
    }

    func run(_ invocation: Invocation, in tx: inout CAD.Transaction) throws -> CommandOutput {
        var cursor = invocation.cursor()
        let typeToken = cursor.peek()?.token
        guard let word = cursor.takeWord(Self.options.flatMap { $0.keywords }),
              let option = Self.options.first(where: { $0.keywords.contains(word) }) else {
            let list = Self.options.map { $0.keywords[0] }.joined(separator: ", ")
            if let typeToken {
                throw cursor.error("expected a dimension type: \(list)", at: typeToken)
            }
            throw cursor.error("DIMCONSTRAINT needs a dimension type and objects, such as DCON ALIGNED #4 50")
        }
        guard let kind = option.kind else {
            return try edit(&cursor, in: &tx)
        }
        return try add(kind, &cursor, in: &tx)
    }

    // MARK: add

    private func add(_ kind: CAD.Constraint.Kind,
                     _ cursor: inout ArgumentCursor,
                     in tx: inout CAD.Transaction) throws -> CommandOutput {
        let document = tx.document
        var targets: [ConstraintTarget] = []
        var tokens: [CommandToken] = []
        while let next = cursor.peek(), case .reference = next.value {
            let (reference, token) = try cursor.reference("object or point")
            targets.append(try ConstraintTarget.read(reference, token: token, in: document))
            tokens.append(token)
        }
        try check(kind, targets, tokens: tokens, cursor: cursor)
        let tail = try readTail(kind, &cursor, document: document)
        let driving = tail.driving ?? true
        if driving {
            try ConstraintTarget.rejectLocked(targets, tokens: tokens, in: document)
        }

        let refs = targets.map { $0.id }
        var constraint = CAD.Constraint(kind, refs: refs, dimension: .init(value: 0, isDriving: driving))
        let measured: Double
        do {
            measured = try CAD.DimensionMeasure.value(of: constraint, in: document)
        } catch let error as CAD.ModelError {
            throw CommandError(error.message, range: tokens.first?.range)
        }
        var value = measured
        if let typed = tail.value, driving {
            value = Self.signed(typed, like: measured)
        } else if let token = tail.valueToken, !driving {
            throw cursor.error("a driven dimension takes its value from the geometry; leave out the value, or leave out DRIVEN",
                               at: token)
        }
        if kind != .angle && kind != .horizontalDistance && kind != .verticalDistance && value <= Self.tiny {
            throw CommandError("the \(Self.name(kind)) would be 0; use GC COINCIDENT to join points",
                               range: (tail.valueToken ?? tokens.first)?.range)
        }
        constraint.dimension!.value = value
        constraint.dimension!.expression = driving ? tail.expression : nil
        constraint.dimension!.labelPosition = tail.label ?? Self.defaultLabel(targets, in: document)

        let id = tx.allocateID()
        try tx.apply(.addConstraint(id: id, constraint))
        let on = refs.map { "#\($0)" }.joined(separator: ", ")
        let message = "Dimension #\(id): \(Self.name(kind)) \(Self.text(kind, value))"
            + Self.following(constraint.dimension!.expression) + " on \(on) ("
            + (driving ? "driving" : "driven") + ")"
        return CommandOutput(messages: [message], createdIDs: [id])
    }

    /// Checks the number and kinds of the references, pointing at the first one that does not fit.
    private func check(_ kind: CAD.Constraint.Kind,
                       _ t: [ConstraintTarget],
                       tokens: [CommandToken],
                       cursor: ArgumentCursor) throws {
        let ok: Bool
        let what: String
        switch kind {
        case .distance:
            what = "a line, two points, or a point and a line"
            ok = (t.count == 1 && t[0].isLine)
                || (t.count == 2 && t[0].isPoint && t[1].isPoint)
                || (t.count == 2 && ((t[0].isPoint && t[1].isLine) || (t[0].isLine && t[1].isPoint)))
        case .horizontalDistance, .verticalDistance:
            what = "a line, or two points"
            ok = (t.count == 1 && t[0].isLine) || (t.count == 2 && t[0].isPoint && t[1].isPoint)
        case .angle:
            what = "two lines"
            ok = t.count == 2 && t[0].isLine && t[1].isLine
        case .radius, .diameter:
            what = "a circle or arc"
            ok = t.count == 1 && t[0].isRound
        default:
            what = "a dimension type"
            ok = false
        }
        guard ok else {
            throw cursor.error("\(Self.name(kind).uppercased()) takes \(what)", at: tokens.first)
        }
        for i in 1..<Swift.max(1, t.count) where t[..<i].contains(where: { $0.id == t[i].id }) {
            if t[i].isPoint {
                throw cursor.error("this is the same point as before, so the distance is always 0", at: tokens[i])
            }
            throw cursor.error("#\(t[i].id) is named twice", at: tokens[i])
        }
    }

    // MARK: edit

    private func edit(_ cursor: inout ArgumentCursor, in tx: inout CAD.Transaction) throws -> CommandOutput {
        let document = tx.document
        guard !cursor.isAtEnd else {
            throw cursor.error("EDIT needs a dimension and what to change, such as DCON EDIT #12 60")
        }
        let (reference, token) = try cursor.reference("dimension")
        let id = reference.id
        guard reference.part == nil, var constraint = document.modelSpace.constraints[id] else {
            throw cursor.error("#\(reference.id) is not a dimension; DCON EDIT takes a dimension made with DIMCONSTRAINT",
                               at: token)
        }
        guard constraint.kind.isDimension, let old = constraint.dimension else {
            throw cursor.error("#\(id) is a \(constraint.kind.rawValue) constraint, which has no value to edit", at: token)
        }
        let kind = constraint.kind
        let tail = try readTail(kind, &cursor, document: document)
        guard tail.value != nil || tail.driving != nil || tail.label != nil else {
            throw cursor.error("give a new value, DRIVEN, DRIVING or AT and a point, such as DCON EDIT #\(id) 60")
        }
        let driving = tail.driving ?? old.isDriving
        if tail.valueToken != nil && !driving {
            throw cursor.error("#\(id) is a driven dimension, which takes its value from the geometry; "
                               + "write DCON EDIT #\(id) \(tail.valueToken!.text) DRIVING to make it drive",
                               at: tail.valueToken)
        }

        let measured: Double
        do {
            measured = try CAD.DimensionMeasure.value(of: constraint, in: document)
        } catch let error as CAD.ModelError {
            throw CommandError(error.message, range: token.range)
        }
        var value = old.value
        if let typed = tail.value {
            value = Self.signed(typed, like: old.isDriving ? old.value : measured)
        } else if driving != old.isDriving {
            value = measured
        }
        if kind != .angle && kind != .horizontalDistance && kind != .verticalDistance && value <= Self.tiny {
            throw CommandError("the \(Self.name(kind)) would be 0; use GC COINCIDENT to join points",
                               range: tail.valueToken?.range)
        }
        if driving && (tail.value != nil || !old.isDriving) {
            let targets = constraint.refs.compactMap { ConstraintTarget.of($0, in: document) }
            try ConstraintTarget.rejectLocked(targets, tokens: Array(repeating: token, count: targets.count),
                                              in: document)
        }

        constraint.dimension!.value = value
        constraint.dimension!.isDriving = driving
        if let label = tail.label {
            constraint.dimension!.labelPosition = label
        }
        if tail.value != nil {
            constraint.dimension!.expression = tail.expression
        } else if driving != old.isDriving {
            constraint.dimension!.expression = nil
        }
        guard constraint != document.modelSpace.constraints[id] else {
            return CommandOutput(messages: ["Dimension #\(id) is already like that"])
        }
        try tx.apply(.setConstraint(id: id, constraint))
        let message = "Dimension #\(id): \(Self.name(kind)) \(Self.text(kind, value))"
            + Self.following(constraint.dimension!.expression) + " ("
            + (driving ? "driving" : "driven") + ")"
        return CommandOutput(messages: [message])
    }

    // MARK: reading

    /// `[value] [DRIVEN|DRIVING] [AT point]`, in that order.
    private func readTail(_ kind: CAD.Constraint.Kind,
                          _ cursor: inout ArgumentCursor,
                          document: CAD.Document) throws -> Tail {
        var tail = Tail()
        if cursor.nextIsNumeric {
            let token = cursor.peek()!.token
            tail.expression = try linkedExpression(cursor)
            let typed: Double
            if kind == .angle {
                let degrees = try cursor.angleDegrees("angle")
                guard abs(degrees) <= 180 else {
                    throw cursor.error("the angle between two lines is at most 180 degrees, got \(NumberText.format(degrees))",
                                       at: token)
                }
                typed = degrees * .pi / 180
            } else {
                typed = try cursor.length(Self.name(kind))
                if kind != .horizontalDistance && kind != .verticalDistance && typed <= 0 {
                    throw cursor.error("the \(Self.name(kind)) must be more than 0, got \(NumberText.format(typed))",
                                       at: token)
                }
            }
            guard typed.isFinite else {
                throw cursor.error("the value must be a finite number", at: token)
            }
            tail.value = typed
            tail.valueToken = token
        }
        if let word = cursor.takeWord(["DRIVEN", "DRIVING", "REFERENCE"]) {
            tail.driving = word == "DRIVING"
        }
        if cursor.takeWord(["AT"]) != nil {
            tail.label = try cursor.point("label position", base: nil, in: document).position
        }
        try cursor.expectEnd()
        return tail
    }

    /// The text of the next argument when it is a name or an expression that uses the drawing's own
    /// parameters, so the dimension keeps it and follows them; nil for a number or global parameters only.
    /// Mixing the two is refused: the file would depend on parameters it does not hold.
    private func linkedExpression(_ cursor: ArgumentCursor) throws -> String? {
        guard let next = cursor.peek() else {
            return nil
        }
        let text: String
        switch next.value {
        case .word(let w): text = w
        case .expression(let x): text = x
        default: return nil
        }
        let names = (try? CAD.ParameterExpression.names(in: text)) ?? []
        guard names.contains(where: { cursor.parameters.isDocumentName($0) }) else {
            return nil
        }
        let global = names.first { !cursor.parameters.isDocumentName($0) && !CAD.ParameterExpression.isConstant($0) }
        if let global {
            throw cursor.error("\"\(global)\" is a global parameter; a dimension that follows the drawing's parameters "
                               + "can use only those: add it with PARAMETERS SET \(global) ...",
                               at: next.token)
        }
        return text
    }

    // MARK: values

    private static let tiny = 1e-9

    /// `typed` with the sign of `current`, so a positive value keeps the direction the geometry has.
    private static func signed(_ typed: Double, like current: Double) -> Double {
        typed > 0 && current < 0 ? -typed : typed
    }

    static func name(_ kind: CAD.Constraint.Kind) -> String {
        switch kind {
        case .distance: return "aligned distance"
        case .horizontalDistance: return "horizontal distance"
        case .verticalDistance: return "vertical distance"
        case .angle: return "angle"
        case .radius: return "radius"
        case .diameter: return "diameter"
        default: return kind.rawValue
        }
    }

    /// The value as it reads: mm, or degrees for an angle; the sign only says which way, so it is dropped.
    static func text(_ kind: CAD.Constraint.Kind, _ value: Double) -> String {
        kind == .angle ? NumberText.format(abs(value) * 180 / .pi) + "°" : NumberText.format(abs(value))
    }

    /// ` = pocket_w` after the value of a dimension that follows parameters; empty otherwise.
    private static func following(_ expression: String?) -> String {
        guard let expression else {
            return ""
        }
        return " = " + expression
    }

    /// Where a label goes when none is given: the middle of what the dimension measures.
    private static func defaultLabel(_ targets: [ConstraintTarget], in document: CAD.Document) -> SIMD2<Double> {
        let space = document.modelSpace
        var points: [SIMD2<Double>] = []
        for target in targets {
            switch target {
            case .point(let p):
                if let q = document.position(of: p) {
                    points.append(q)
                }
            case .line(let id):
                if case let .line(s, e)? = space.entities[id]?.curve,
                   let a = document.position(of: s), let b = document.position(of: e) {
                    points.append((a + b) / 2)
                }
            case .round(let id):
                let diagonal = SIMD2<Double>(1, 1) / 2.squareRoot()
                switch space.entities[id]?.curve {
                case let .circle(c, r)?:
                    if let center = document.position(of: c) {
                        points.append(center + diagonal * r)
                    }
                case let .arc(c, s, _, _)?:
                    if let center = document.position(of: c), let start = document.position(of: s) {
                        let r = ((start - center) * (start - center)).sum().squareRoot()
                        points.append(center + diagonal * r)
                    }
                default:
                    break
                }
            }
        }
        guard !points.isEmpty else {
            return .zero
        }
        return points.reduce(.zero, +) / Double(points.count)
    }
}
