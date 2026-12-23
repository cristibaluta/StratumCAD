import CADModel

/// The objects a modify command works on, read from references such as `#12 #15`.
///
/// A path (`PLINE`, `SLOT`) is one object: naming its path record, or any one of its segments, takes the
/// path with all of its segments. `RECTANG` and `POLYGON` make no path record, so each of their lines is
/// its own object.
struct ObjectSet {
    var entities: Set<CAD.ID> = []
    var paths: Set<CAD.ID> = []
    /// Constraints and dimensions named directly, when the command takes them (`ERASE #12`).
    var constraints: Set<CAD.ID> = []
    /// The token that led to each entity, so an error points at the text that named it.
    var tokenOf: [CAD.ID: CommandToken] = [:]

    /// How many leading arguments of `cursor` are objects, when the command ends with at least `reserving`
    /// arguments that are not objects (points). The objects are the leading bare `#12` references; one
    /// that is needed to make up the points stays with the points, so `MOVE #4 #12 #13` moves #4 from the
    /// point of the point object #12 to that of #13. Write `#12.start` to use a point of a line, or give
    /// coordinates, if a point must come first.
    static func leadingCount(in cursor: ArgumentCursor, reserving: Int) -> Int {
        var run = 0
        for argument in cursor.upcoming {
            guard case .reference(let r) = argument.value, r.part == nil else {
                break
            }
            run += 1
        }
        return max(0, min(run, cursor.remaining - reserving))
    }

    /// Reads `count` whole-object references.
    static func read(count: Int,
                     from cursor: inout ArgumentCursor,
                     command: String,
                     document: CAD.Document,
                     takesConstraints: Bool = false) throws -> ObjectSet {
        let space = document.modelSpace
        var set = ObjectSet()
        for _ in 0..<count {
            let (reference, token) = try cursor.reference("object")
            guard reference.part == nil else {
                throw cursor.error("\(command) takes whole objects such as #\(reference.id); \(reference.text) names a point of an object",
                                   at: token)
            }
            let id = reference.id
            if let path = space.paths[id] {
                set.take(path: id, path, token: token)
            } else if space.entities[id] != nil {
                set.entities.insert(id)
                if set.tokenOf[id] == nil {
                    set.tokenOf[id] = token
                }
                if let owner = space.paths.first(where: { $0.value.segments.contains(id) }) {
                    set.take(path: owner.key, owner.value, token: token)
                }
            } else if space.points[id] != nil {
                throw cursor.error("#\(id) is a point, not an object; points go with the last object that uses them",
                                   at: token)
            } else if takesConstraints && space.constraints[id] != nil {
                set.constraints.insert(id)
            } else if space.constraints[id] != nil || document.tables.layers[id] != nil
                        || document.tables.linetypes[id] != nil {
                throw cursor.error("#\(id) is not an object that \(command) can use", at: token)
            } else {
                throw cursor.error("there is no object #\(id)", at: token)
            }
        }
        return set
    }

    private mutating func take(path id: CAD.ID, _ path: CAD.Path, token: CommandToken) {
        paths.insert(id)
        for segment in path.segments {
            entities.insert(segment)
            if tokenOf[segment] == nil {
                tokenOf[segment] = token
            }
        }
    }

    /// Objects on a locked layer cannot be changed.
    func rejectLocked(in document: CAD.Document) throws {
        let space = document.modelSpace
        for id in entities.sorted() {
            guard let entity = space.entities[id],
                  let layer = document.tables.layers[entity.layer], layer.isLocked else {
                continue
            }
            throw CommandError("#\(id) is on the locked layer \"\(layer.name)\"", range: tokenOf[id]?.range)
        }
    }

    /// Raw records (things the library keeps but does not understand) have no points to move or copy.
    func rejectRaw(command: String, in document: CAD.Document) throws {
        let space = document.modelSpace
        for id in entities.sorted() {
            guard let entity = space.entities[id], case .raw = entity.curve else {
                continue
            }
            throw CommandError("#\(id) is a record the library does not understand, so \(command) cannot use it",
                               range: tokenOf[id]?.range)
        }
    }

    /// The points that the objects use.
    func points(in document: CAD.Document) -> Set<CAD.ID> {
        var out = Set<CAD.ID>()
        for id in entities {
            if let entity = document.modelSpace.entities[id] {
                out.formUnion(entity.curve.pointIDs)
            }
        }
        return out
    }
}

extension CAD.Curve {
    /// The same curve on other points.
    func replacingPoints(_ transform: (CAD.ID) -> CAD.ID) -> CAD.Curve {
        switch self {
        case .point(let p):
            return .point(transform(p))
        case let .line(s, e):
            return .line(start: transform(s), end: transform(e))
        case let .circle(c, r):
            return .circle(center: transform(c), radius: r)
        case let .arc(c, s, e, ccw):
            return .arc(center: transform(c), start: transform(s), end: transform(e), ccw: ccw)
        case let .spline(fit, isClosed):
            return .spline(fit: fit.map { transform($0) }, isClosed: isClosed)
        case .text(var t):
            t.position = transform(t.position)
            return .text(t)
        case .raw:
            return self
        }
    }
}
