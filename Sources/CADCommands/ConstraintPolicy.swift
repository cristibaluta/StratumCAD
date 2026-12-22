import CADModel
import CADSolver

/// The constraint policies of the modify commands (step 9.6; the table "What modify commands do to
/// constraints" in the specification).
///
/// - A constraint is **internal** to a selection when everything it refers to belongs to the selection: its
///   entities and paths, and the points they use.
/// - A constraint is **kept** when it still holds after the change, possibly read the other way round: a
///   signed distance or angle whose sign a turn or mirror reversed takes the new sign, and a quarter turn
///   makes a horizontal constraint vertical and a horizontal distance vertical (`carried`).
/// - A constraint **blocks** a change when the solver could not keep the changed objects where the change
///   put them unless the constraint were removed. The library does not ask questions, so the command is
///   refused, naming those constraints, unless it ends with `RELEASE`, which removes them.
enum ConstraintPolicy {
    /// How closely a constraint must hold to count as kept: mm, or radians for angles.
    static let tolerance = 1e-7

    /// How far the solver may move a changed point before the change counts as blocked.
    static let drift = 1e-6

    /// The word that removes the constraints that block a change.
    static let releaseWords = ["RELEASE", "REL"]

    /// True when the last argument is `RELEASE`, which the command then reads after everything else.
    static func endsWithRelease(_ cursor: ArgumentCursor) -> Bool {
        guard let last = cursor.upcoming.last, case .word(let word) = last.value else {
            return false
        }
        return releaseWords.contains(word.uppercased())
    }

    // MARK: text

    /// `#10 (fixed)`, `#10 (fixed) and #15 (horizontal distance)`.
    static func describe(_ ids: [CAD.ID], in document: CAD.Document) -> String {
        let parts = ids.map { id -> String in
            guard let c = document.modelSpace.constraints[id] else {
                return "#\(id)"
            }
            let name = c.kind.isDimension ? DimConstraintCommand.name(c.kind) : c.kind.rawValue
            return "#\(id) (\(name))"
        }
        guard parts.count > 1 else {
            return parts.first ?? ""
        }
        return parts.dropLast().joined(separator: ", ") + " and " + parts[parts.count - 1]
    }

    // MARK: kinds

    static func isLength(_ kind: CAD.Constraint.Kind) -> Bool {
        switch kind {
        case .distance, .horizontalDistance, .verticalDistance, .radius, .diameter: return true
        default: return false
        }
    }

    private static func swapped(_ kind: CAD.Constraint.Kind) -> CAD.Constraint.Kind? {
        switch kind {
        case .horizontal: return .vertical
        case .vertical: return .horizontal
        case .horizontalDistance: return .verticalDistance
        case .verticalDistance: return .horizontalDistance
        default: return nil
        }
    }

    /// The IDs of the constraints whose references all lie in `members`, in order.
    static func internalConstraints(_ members: Set<CAD.ID>, in document: CAD.Document) -> [CAD.ID] {
        let constraints = document.modelSpace.constraints
        return constraints.keys.sorted().filter { id in
            constraints[id]!.refs.allSatisfy { members.contains($0) }
        }
    }

    /// The IDs of the constraints that refer to anything in `ids`, in order.
    static func constraints(touching ids: Set<CAD.ID>, in document: CAD.Document) -> [CAD.ID] {
        let constraints = document.modelSpace.constraints
        return constraints.keys.sorted().filter { id in
            constraints[id]!.refs.contains { ids.contains($0) }
        }
    }

    // MARK: carrying

    /// `c` as it reads on the geometry of `document`: unchanged when it holds, with a new sign when a turn or
    /// mirror reversed a signed distance or angle, horizontal and vertical swapped after a quarter turn; nil
    /// when it no longer holds. FIXED and driven dimensions are returned as they are (FIXED is judged
    /// against the document before the change; driven dimensions are measured again by the solve step).
    static func carried(_ c: CAD.Constraint, in document: CAD.Document) -> CAD.Constraint? {
        if c.kind == .fixed {
            return c
        }
        if let d = c.dimension, !d.isDriving {
            return c
        }
        if CAD.ConstraintCheck.holds(c, in: document, tolerance: tolerance) {
            return c
        }
        if let d = c.dimension, let m = try? CAD.DimensionMeasure.value(of: c, in: document) {
            switch c.kind {
            case .horizontalDistance, .verticalDistance:
                if abs(m + d.value) <= tolerance {
                    var flipped = c
                    flipped.dimension!.value = m
                    return flipped
                }
            case .angle:
                let sum = abs(m + d.value)
                if sum <= tolerance || abs(sum - 2 * Double.pi) <= tolerance {
                    var flipped = c
                    flipped.dimension!.value = m
                    return flipped
                }
            default:
                break
            }
        }
        guard let other = swapped(c.kind) else {
            return nil
        }
        var turned = c
        turned.kind = other
        if let d = c.dimension {
            guard let m = try? CAD.DimensionMeasure.value(of: turned, in: document),
                  abs(abs(m) - abs(d.value)) <= tolerance else {
                return nil
            }
            turned.dimension!.value = m
            return turned
        }
        return CAD.ConstraintCheck.holds(turned, in: document, tolerance: tolerance) ? turned : nil
    }

    // MARK: adding

    /// Adds `constraints` in order, all together when the solver accepts them, otherwise one at a time,
    /// leaving out those it refuses (conflicting, redundant or unsupported). Returns the ID each one got,
    /// or nil when it was left out.
    @discardableResult
    static func addSkippingRefused(_ constraints: [CAD.Constraint],
                                   solver: any ConstraintSolver,
                                   before: CAD.Document,
                                   in tx: inout CAD.Transaction) -> [CAD.ID?] {
        guard !constraints.isEmpty else {
            return []
        }
        var all = tx
        var ids: [CAD.ID?] = []
        do {
            for c in constraints {
                let id = all.allocateID()
                try all.apply(.addConstraint(id: id, c))
                ids.append(id)
            }
            try SolveStep.run(solver, before: before, in: &all)
            tx = all
            return ids
        } catch {
            ids = []
        }
        for c in constraints {
            var trial = tx
            let id = trial.allocateID()
            do {
                try trial.apply(.addConstraint(id: id, c))
                try SolveStep.run(solver, before: before, in: &trial)
            } catch {
                ids.append(nil)
                continue
            }
            tx = trial
            ids.append(id)
        }
        return ids
    }

    // MARK: cutting

    /// After a command changed the entities `changed` in place (TRIM, EXTEND, FILLET, CHAMFER): the
    /// constraints on them that no longer hold are removed (a length that was cut). Returns their IDs.
    static func removeBroken(on changed: Set<CAD.ID>, in tx: inout CAD.Transaction) throws -> [CAD.ID] {
        let document = tx.document
        var removed: [CAD.ID] = []
        for id in constraints(touching: changed, in: document) {
            let c = document.modelSpace.constraints[id]!
            guard c.kind != .fixed, !CAD.ConstraintCheck.holds(c, in: document, tolerance: tolerance) else {
                continue
            }
            try tx.apply(.removeConstraint(id: id))
            removed.append(id)
        }
        return removed
    }

    /// `; removed #15 (aligned distance), which no longer held`, or empty.
    static func removedNote(_ ids: [CAD.ID], in document: CAD.Document) -> String {
        guard !ids.isEmpty else {
            return ""
        }
        return "; removed \(describe(ids, in: document)), which no longer held"
    }
}

extension ObjectSet {
    /// Changes the objects where they are (MOVE, ROTATE, SCALE, MIRROR with E) and applies the policy:
    /// internal constraints are carried along (lengths scaled by SCALE: a dimension that follows parameters
    /// is replaced by a number only with `release`), and constraints that block the change are refused, or
    /// removed with `release`. `verb` is "moved", "rotated" and so on, for messages. Returns notes for the
    /// command's message.
    func apply(_ transform: PlaneTransform,
               keepingConstraintsWith solver: any ConstraintSolver,
               release: Bool,
               verb: String,
               in tx: inout CAD.Transaction) throws -> [String] {
        let before = tx.document
        let space = before.modelSpace
        let members = entities.union(paths).union(points(in: before))
        let inside = ConstraintPolicy.internalConstraints(members, in: before)

        let replacement = try apply(transform, in: &tx)

        // Internal constraints follow the objects.
        var linked: [CAD.ID] = []
        for id in inside {
            let original = space.constraints[id]!
            var c = original
            c.refs = c.refs.map { replacement[$0] ?? $0 }
            if transform.lengthFactor != 1, var d = c.dimension, ConstraintPolicy.isLength(c.kind) {
                if d.isDriving && d.expression != nil {
                    linked.append(id)
                    d.expression = nil
                }
                d.value *= transform.lengthFactor
                c.dimension = d
            }
            guard let kept = ConstraintPolicy.carried(c, in: tx.document), kept != original else {
                continue
            }
            try tx.apply(.setConstraint(id: id, kept))
        }
        var notes: [String] = []
        if !linked.isEmpty {
            let what = ConstraintPolicy.describe(linked, in: before)
            guard release else {
                let follows = linked.count == 1 ? "follows parameters" : "follow parameters"
                throw CommandError("\(what) \(follows); scaling would replace "
                                   + (linked.count == 1 ? "it" : "them")
                                   + " with a number, so nothing was \(verb). Add RELEASE at the end to do that")
            }
            notes.append("\(what) scaled to a number")
        }

        // Constraints that do not hold now, and could block the change.
        let touched = members.union(replacement.values)
        let candidates = ConstraintPolicy.constraints(touching: touched, in: tx.document).filter { id in
            !CAD.ConstraintCheck.holds(tx.document.modelSpace.constraints[id]!,
                                      in: tx.document,
                                      previous: before,
                                      tolerance: ConstraintPolicy.tolerance)
        }
        guard !candidates.isEmpty else {
            return notes
        }
        var targets: [CAD.ID: SIMD2<Double>] = [:]
        for id in points(in: tx.document) {
            if let p = tx.document.position(of: id) {
                targets[id] = p
            }
        }
        func keeps(_ t: CAD.Transaction) -> Bool {
            var trial = t
            do {
                try SolveStep.run(solver, before: before, in: &trial)
            } catch {
                return false
            }
            return targets.allSatisfy { id, p in
                guard let q = trial.document.position(of: id) else {
                    return false
                }
                return q.distance(to: p) <= ConstraintPolicy.drift
            }
        }
        if keeps(tx) {
            return notes
        }
        var trial = tx
        for id in candidates {
            try trial.apply(.removeConstraint(id: id))
        }
        guard keeps(trial) else {
            return notes
        }
        var blocking: [CAD.ID] = []
        for id in candidates {
            var t = trial
            try t.apply(.addConstraint(id: id, tx.document.modelSpace.constraints[id]!))
            if keeps(t) {
                trial = t
            } else {
                blocking.append(id)
            }
        }
        guard !blocking.isEmpty else {
            return notes
        }
        let what = ConstraintPolicy.describe(blocking, in: tx.document)
        guard release else {
            let one = blocking.count == 1
            throw CommandError("\(what) \(one ? "holds" : "hold") the objects where they are, so they cannot be "
                               + "\(verb); nothing was changed. Add RELEASE at the end to remove "
                               + (one ? "it" : "them"))
        }
        for id in blocking {
            try tx.apply(.removeConstraint(id: id))
        }
        notes.append("released \(what)")
        return notes
    }
}
