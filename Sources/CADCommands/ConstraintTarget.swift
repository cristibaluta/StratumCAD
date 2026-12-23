import CADModel

/// What a reference names, for checking the combinations a constraint takes.
enum ConstraintTarget {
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

    /// What `#12`, `#12.end` or `#12.center` names: a model point, a line, or a circle or arc.
    static func read(_ reference: Reference, token: CommandToken, in document: CAD.Document) throws -> ConstraintTarget {
        let space = document.modelSpace
        if reference.part != nil {
            let resolved = try ReferenceResolver.point(reference, in: document, token: token)
            guard let pointID = resolved.pointID else {
                throw CommandError("\(reference.text) is not a point of the model; use GC MIDPOINT to hold a point at the middle of a line, or dimension the line itself",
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
        case .text:
            throw CommandError("#\(id) is text, which cannot be constrained; MOVE it, or constrain its insertion point #\(id).start",
                               range: token.range)
        case .raw:
            throw CommandError("#\(id) is a record the library does not understand", range: token.range)
        }
    }

    /// What a stored reference of a constraint names; nil when it names nothing that can be constrained.
    static func of(_ id: CAD.ID, in document: CAD.Document) -> ConstraintTarget? {
        let space = document.modelSpace
        if space.points[id] != nil {
            return .point(id)
        }
        switch space.entities[id]?.curve {
        case .point(let p)?: return .point(p)
        case .line?: return .line(id)
        case .circle?, .arc?: return .round(id)
        default: return nil
        }
    }

    /// Constraining an object can move it, so objects on a locked layer, and points they use, are refused.
    static func rejectLocked(_ targets: [ConstraintTarget], tokens: [CommandToken], in document: CAD.Document) throws {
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
