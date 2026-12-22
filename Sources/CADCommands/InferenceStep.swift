import CADModel
import CADSolver

/// Adds the constraints a command inferred (step 9.5), before the solve step. Only the ones the options
/// allow are added; when they cannot all hold together with the constraints already there, they are tried
/// one at a time in the order the command gave them, and those the solver refuses (conflicting or
/// redundant) are left out, so inference never makes a command fail.
enum InferenceStep {
    static func run(_ candidates: [InferredConstraint],
                    options: InferenceOptions,
                    solver: any ConstraintSolver,
                    before: CAD.Document,
                    in tx: inout CAD.Transaction) -> [InferredItem] {
        let wanted = candidates.filter { options.allows($0) }
        guard !wanted.isEmpty else {
            return []
        }

        let ids = ConstraintPolicy.addSkippingRefused(wanted.map(\.constraint),
                                                      solver: solver,
                                                      before: before,
                                                      in: &tx)
        return zip(wanted, ids).compactMap { c, id in
            id.map { InferredItem(id: $0, source: c.source, constraint: c.constraint) }
        }
    }

    /// `Inferred: #10 horizontal, #14 horizontal distance 120`, or nil when nothing was inferred.
    static func message(_ items: [InferredItem]) -> String? {
        guard !items.isEmpty else {
            return nil
        }
        let parts = items.map { item -> String in
            let kind = item.constraint.kind
            guard let d = item.constraint.dimension else {
                return "#\(item.id) \(kind.rawValue)"
            }
            var text = "#\(item.id) \(DimConstraintCommand.name(kind)) \(DimConstraintCommand.text(kind, d.value))"
            if let x = d.expression {
                text += " = " + x
            }
            return text
        }
        return "Inferred: " + parts.joined(separator: ", ")
    }
}
