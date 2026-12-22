import CADModel

/// `GEOMCONSTRAINT` (`GC`): adds a geometric constraint (step 9.2).
///
/// ```text
/// GC HORIZONTAL #4                  a line (H); or two points: GC H #4.start #9.end
/// GC VERTICAL #4                    a line (V), or two points
/// GC PARALLEL #4 #7                 two lines (PA)
/// GC PERPENDICULAR #4 #7            two lines (P)
/// GC TANGENT #4 #9                  a line and a circle or arc, or two circles or arcs (T)
/// GC COINCIDENT #4.end #7.start     two points, or a point and a line, circle or arc it lies on (C)
/// GC CONCENTRIC #9 #12              two circles or arcs (CON)
/// GC COLLINEAR #4 #7                two lines on one infinite line (COL)
/// GC SYMMETRIC #4.end #7.end #10    two points, symmetric about a line (S)
/// GC EQUAL #4 #7                    two lines (length), or two circles or arcs (radius) (E)
/// GC MIDPOINT #12 #4                a point at the middle of a line (MID)
/// GC FIX #4.start                   a point, line, circle or arc stays where it is (F)
/// ```
///
/// Points are written `#4.start`, `#4.end`, `#9.center` or `#12` (a POINT object); `.mid` is not a point
/// of the model (use MIDPOINT). A segment of a polyline or slot is named by its own ID. The constraint
/// refers to the IDs, and the solver moves the geometry as little as it can to satisfy it. A constraint that
/// conflicts with others, or only repeats them, is refused, naming the constraints concerned, and nothing
/// changes. Objects on a locked layer cannot be constrained. One command is one undo step.
struct GeomConstraintCommand: CADCommand {
    private struct Option {
        let kind: CAD.Constraint.Kind
        let keywords: [String]
        let label: String
    }

    private static let options: [Option] = [
        Option(kind: .horizontal, keywords: ["HORIZONTAL", "H"], label: "Horizontal"),
        Option(kind: .vertical, keywords: ["VERTICAL", "V"], label: "Vertical"),
        Option(kind: .perpendicular, keywords: ["PERPENDICULAR", "P"], label: "Perpendicular"),
        Option(kind: .parallel, keywords: ["PARALLEL", "PA"], label: "PArallel"),
        Option(kind: .tangent, keywords: ["TANGENT", "T"], label: "Tangent"),
        Option(kind: .coincident, keywords: ["COINCIDENT", "C"], label: "Coincident"),
        Option(kind: .concentric, keywords: ["CONCENTRIC", "CON"], label: "CONcentric"),
        Option(kind: .collinear, keywords: ["COLLINEAR", "COL"], label: "COLlinear"),
        Option(kind: .symmetric, keywords: ["SYMMETRIC", "S"], label: "Symmetric"),
        Option(kind: .equal, keywords: ["EQUAL", "E"], label: "Equal"),
        Option(kind: .midpoint, keywords: ["MIDPOINT", "MID"], label: "MIDpoint"),
        Option(kind: .fixed, keywords: ["FIX", "F", "FIXED"], label: "Fix")
    ]

    var spec: CommandSpec {
        CommandSpec(
            name: "GEOMCONSTRAINT", aliases: ["GC"], summary: "Add a geometric constraint",
            arguments: [
                .init(name: "type",
                      prompt: "Enter constraint type [Horizontal/Vertical/Perpendicular/PArallel/Tangent/Coincident/CONcentric/COLlinear/Symmetric/Equal/MIDpoint/Fix]:",
                      kind: .keyword,
                      options: Self.options.map { .init(keyword: $0.keywords[1], label: $0.label) }),
                .init(name: "object",
                      prompt: "Select objects or points (#12, #12.end):",
                      kind: .reference,
                      repeats: true)
            ])
    }

    /// What a reference names, for checking the combinations a constraint takes.
    private enum Target {
        case point(CAD.ID)
        case line(CAD.ID)
        case round(CAD.ID)

        var id: CAD.ID {
            switch self {
            case .point(let id), .line(let id), .round(let id): return id
            }
        }

        var isPoint: Bool {
            if case .point = self {
                return true
            }
            return false
        }

        var isLine: Bool {
            if case .line = self {
                return true
            }
            return false
        }

        var isRound: Bool {
            if case .round = self {
                return true
            }
            return false
        }
    }

    func run(_ invocation: Invocation, in tx: inout CAD.Transaction) throws -> CommandOutput {
        let document = tx.document
        var cursor = invocation.cursor()
        let typeToken = cursor.peek()?.token
        guard let word = cursor.takeWord(Self.options.flatMap { $0.keywords }),
              let option = Self.options.first(where: { $0.keywords.contains(word) }) else {
            let list = Self.options.map { $0.keywords[0] }.joined(separator: ", ")
            if let typeToken {
                throw cursor.error("expected a constraint type: \(list)", at: typeToken)
            }
            throw cursor.error("GEOMCONSTRAINT needs a constraint type and objects, such as GC HORIZONTAL #4")
        }
        let kind = option.kind

        var targets: [Target] = []
        var tokens: [CommandToken] = []
        while !cursor.isAtEnd {
            let (reference, token) = try cursor.reference("object or point")
            targets.append(try target(reference, token: token, in: document))
            tokens.append(token)
        }
        try check(kind, targets, tokens: tokens, cursor: cursor)
        try rejectLocked(targets, tokens: tokens, in: document)

        let refs = targets.map { $0.id }
        let id = tx.allocateID()
        try tx.apply(.addConstraint(id: id, CAD.Constraint(kind, refs: refs)))
        let on = refs.map { "#\($0)" }.joined(separator: ", ")
        return CommandOutput(messages: ["\(option.keywords[0].capitalized) constraint #\(id) on \(on)"],
                             createdIDs: [id])
    }

    // MARK: references

    private func target(_ reference: Reference, token: CommandToken, in document: CAD.Document) throws -> Target {
        let space = document.modelSpace
        if reference.part != nil {
            let resolved = try ReferenceResolver.point(reference, in: document, token: token)
            guard let pointID = resolved.pointID else {
                throw CommandError("\(reference.text) is not a point of the model; use GC MIDPOINT to hold a point at the middle of a line",
                                   range: token.range)
            }
            return .point(pointID)
        }
        let id = reference.id
        if space.points[id] != nil {
            return .point(id)
        }
        if space.paths[id] != nil {
            throw CommandError("#\(id) is a polyline; name one of its segments", range: token.range)
        }
        guard let entity = space.entities[id] else {
            throw CommandError("there is no object #\(id)", range: token.range)
        }
        switch entity.curve {
        case .point(let p): return .point(p)
        case .line: return .line(id)
        case .circle, .arc: return .round(id)
        case .spline:
            throw CommandError("#\(id) is a spline, which cannot be constrained yet; constrain its fit points (#\(id).start, #\(id).end)",
                               range: token.range)
        case .raw:
            throw CommandError("#\(id) is a record the library does not understand", range: token.range)
        }
    }

    /// Checks the number and kinds of the references, pointing at the first one that does not fit.
    private func check(_ kind: CAD.Constraint.Kind,
                       _ t: [Target],
                       tokens: [CommandToken],
                       cursor: ArgumentCursor) throws {
        let name = kind.rawValue.uppercased()
        func fail(_ what: String) -> CommandError {
            cursor.error("\(name) takes \(what)", at: t.isEmpty ? nil : tokens[0])
        }
        let ok: Bool
        let what: String
        switch kind {
        case .horizontal, .vertical:
            what = "a line, or two points"
            ok = (t.count == 1 && t[0].isLine) || (t.count == 2 && t[0].isPoint && t[1].isPoint)
        case .parallel, .perpendicular, .collinear:
            what = "two lines"
            ok = t.count == 2 && t[0].isLine && t[1].isLine
        case .tangent:
            what = "a line and a circle or arc, or two circles or arcs"
            ok = t.count == 2 && (t[0].isRound || t[1].isRound) && !t[0].isPoint && !t[1].isPoint
        case .coincident:
            what = "two points, or a point and the line, circle or arc it lies on"
            ok = t.count == 2 && (t[0].isPoint || t[1].isPoint)
        case .concentric:
            what = "two circles or arcs"
            ok = t.count == 2 && t[0].isRound && t[1].isRound
        case .equal:
            what = "two lines, or two circles or arcs"
            ok = t.count == 2 && ((t[0].isLine && t[1].isLine) || (t[0].isRound && t[1].isRound))
        case .midpoint:
            what = "a point and a line"
            ok = t.count == 2 && ((t[0].isPoint && t[1].isLine) || (t[0].isLine && t[1].isPoint))
        case .symmetric:
            what = "two points and the line they are symmetric about"
            ok = t.count == 3 && t[0].isPoint && t[1].isPoint && t[2].isLine
        case .fixed:
            what = "one point, line, circle or arc"
            ok = t.count == 1
        default:
            what = "a geometric constraint type; dimensions are DIMCONSTRAINT"
            ok = false
        }
        guard ok else {
            throw fail(what)
        }
        for i in 1..<Swift.max(1, t.count) where t[..<i].contains(where: { $0.id == t[i].id }) {
            if t[i].isPoint {
                throw cursor.error("this is the same point as before: the two are already joined", at: tokens[i])
            }
            throw cursor.error("#\(t[i].id) is named twice", at: tokens[i])
        }
    }

    /// Constraining an object can move it, so objects on a locked layer, and points they use, are refused.
    private func rejectLocked(_ targets: [Target], tokens: [CommandToken], in document: CAD.Document) throws {
        let space = document.modelSpace
        for (target, token) in zip(targets, tokens) {
            var owners: [CAD.ID] = []
            switch target {
            case .point(let p):
                owners = space.entities.filter { $0.value.curve.pointIDs.contains(p) }.keys.sorted()
            case .line(let id), .round(let id):
                owners = [id]
            }
            for id in owners {
                guard let entity = space.entities[id],
                      let layer = document.tables.layers[entity.layer], layer.isLocked else {
                    continue
                }
                throw CommandError("#\(id) is on the locked layer \"\(layer.name)\"", range: token.range)
            }
        }
    }
}
