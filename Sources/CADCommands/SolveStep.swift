import CADModel
import CADSolver

/// Runs the constraint solver at the end of a command, inside its transaction (step 9.1). The solver's
/// moves become operations of the same transaction, so they are part of the command's undo step, and a
/// conflict throws before anything is committed: the document stays as it was.
enum SolveStep {
    /// `before` is the document as it was before the command ran.
    static func run(_ solver: any ConstraintSolver, before: CAD.Document, in tx: inout CAD.Transaction) throws {
        try ParameterStep.run(in: &tx)
        let document = tx.document
        guard !document.modelSpace.constraints.isEmpty else {
            return
        }
        let changes = tx.pendingChanges
        var changed = Set<CAD.ID>()
        var held = Set<CAD.ID>()
        for r in changes.added.union(changes.modified) {
            switch r {
            case .point(let id):
                changed.insert(id)
                held.insert(id)
            case .entity(let id):
                changed.insert(id)
                if case .circle? = document.modelSpace.entities[id]?.curve {
                    held.insert(id)
                }
            case .constraint(let id):
                changed.insert(id)
            default:
                break
            }
        }
        guard !changed.isEmpty else {
            return
        }
        let result = try solver.solve(document, previous: before, changed: changed, held: held)
        try tx.apply(result.operations(in: document))
    }
}
