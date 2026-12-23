import CADModel

/// A point the command can use, and the ID of the existing point it came from (if any).
/// Reusing the existing point ID is how a snap becomes a connection: two curves that share a
/// point are joined.
public struct ResolvedPoint: Sendable, Equatable {
    public var position: SIMD2<Double>
    public var pointID: CAD.ID?

    public init(position: SIMD2<Double>, pointID: CAD.ID? = nil) {
        self.position = position
        self.pointID = pointID
    }
}

public enum ReferenceResolver {
    /// Resolves `#12` (a point), `#12.start`, `#12.end`, `#12.center` (existing points of an entity)
    /// or `#12.mid` (a computed position, with no point ID).
    public static func point(_ ref: Reference, in doc: CAD.Document, token: CommandToken?) throws -> ResolvedPoint {
        func fail(_ m: String) -> CommandError {
            CommandError(m, range: token?.range)
        }

        guard let part = ref.part else {
            if let p = doc.modelSpace.points[ref.id] {
                return ResolvedPoint(position: p.position, pointID: ref.id)
            }
            if let e = doc.modelSpace.entities[ref.id], case .point(let pid) = e.curve,
               let p = doc.modelSpace.points[pid] {
                return ResolvedPoint(position: p.position, pointID: pid)
            }
            if doc.modelSpace.entities[ref.id] != nil {
                throw fail("#\(ref.id) is not a point; add .start, .end, .mid or .center")
            }
            throw fail("there is no object #\(ref.id)")
        }

        guard let entity = doc.modelSpace.entities[ref.id] else {
            throw fail("there is no object #\(ref.id)")
        }
        func existing(_ pid: CAD.ID) throws -> ResolvedPoint {
            guard let p = doc.modelSpace.points[pid] else {
                throw fail("#\(ref.id) uses a missing point")
            }
            return ResolvedPoint(position: p.position, pointID: pid)
        }
        func computed(_ t: Double) throws -> ResolvedPoint {
            guard let shape = entity.curve.primitive(position: { doc.position(of: $0) }) else {
                throw fail("#\(ref.id) has no geometry")
            }
            return ResolvedPoint(position: shape.point(at: t), pointID: nil)
        }

        switch (entity.curve, part) {
        case let (.line(s, _), .start): return try existing(s)
        case let (.line(_, e), .end): return try existing(e)
        case (.line, .mid): return try computed(0.5)
        case let (.arc(_, s, _, _), .start): return try existing(s)
        case let (.arc(_, _, e, _), .end): return try existing(e)
        case (.arc, .mid): return try computed(0.5)
        case let (.arc(c, _, _, _), .center): return try existing(c)
        case let (.circle(c, _), .center): return try existing(c)
        case let (.spline(fit, isClosed), .start) where !isClosed && fit.first != nil: return try existing(fit[0])
        case let (.spline(fit, isClosed), .end) where !isClosed && fit.last != nil: return try existing(fit[fit.count - 1])
        case (.spline, .mid): return try computed(0.5)
        case let (.point(p), _): return try existing(p)
        case let (.text(t), .start): return try existing(t.position)
        default:
            throw fail("#\(ref.id) has no .\(part.rawValue) point")
        }
    }

    /// Checks that `#12` names an entity and returns its ID.
    public static func entity(_ ref: Reference, in doc: CAD.Document, token: CommandToken?) throws -> CAD.ID {
        guard doc.modelSpace.entities[ref.id] != nil else {
            throw CommandError("there is no object #\(ref.id)", range: token?.range)
        }
        return ref.id
    }
}

extension Reference {
    /// The reference as it is written in command text: `#12` or `#12.end`.
    public var text: String {
        if let part {
            return "#\(id).\(part.rawValue)"
        }
        return "#\(id)"
    }

    /// Reads `#12` or `#12.end` (any case for the part). Nil when the text is not a reference.
    public init?(text: String) {
        let trimmed = text.trimmed
        guard trimmed.hasPrefix("#"),
              let parsed = try? CommandParser.parseReference(trimmed, { CommandError($0) }) else {
            return nil
        }
        self = parsed
    }
}
