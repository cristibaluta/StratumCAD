import CADModel

/// Keeps dimensions that follow the document's parameters up to date (step 9.4). After a command that
/// added, changed or removed a parameter, every driving dimension with an expression gets the value the
/// expression now gives, as operations of the same transaction; the solver then moves the geometry. So
/// `PARAMETERS SET stock_w 400` changes `pocket_w = stock_w - 2 * margin`, the dimensions that use it, and
/// the geometry, in one undo step. A value that a dimension cannot take throws, and nothing changes.
enum ParameterStep {
    static func run(in tx: inout CAD.Transaction) throws {
        let changes = tx.pendingChanges
        let touched = changes.added.union(changes.modified).union(changes.removed).contains { r in
            if case .parameter = r {
                return true
            }
            return false
        }
        guard touched else {
            return
        }
        let document = tx.document
        let values: [String: CAD.Quantity]
        do {
            values = try document.parameterValues()
        } catch let e as CAD.ModelError {
            throw CommandError(e.message)
        }
        for id in document.modelSpace.constraints.keys.sorted() {
            guard var constraint = document.modelSpace.constraints[id],
                  let dimension = constraint.dimension,
                  dimension.isDriving,
                  let expression = dimension.expression else {
                continue
            }
            let value: Double
            do {
                let typed = try document.dimensionValue(of: expression, for: constraint.kind, values: values)
                value = try checked(typed, kind: constraint.kind, like: dimension.value)
            } catch let e as CAD.ModelError {
                throw CommandError("dimension #\(id) \(e.message)")
            } catch let e as CommandError {
                throw CommandError("dimension #\(id) (\(expression)) \(e.message)")
            }
            guard value != dimension.value else {
                continue
            }
            constraint.dimension!.value = value
            try tx.apply(.setConstraint(id: id, constraint))
        }
    }

    /// `typed` as a dimension of `kind` takes it, with the sign of `current` (the way the geometry goes):
    /// an aligned distance, a radius and a diameter must be more than 0, and an angle at most 180 degrees.
    static func checked(_ typed: Double, kind: CAD.Constraint.Kind, like current: Double) throws -> Double {
        switch kind {
        case .angle:
            guard abs(typed) <= Double.pi + 1e-12 else {
                throw CommandError("would be \(NumberText.format(abs(typed) * 180 / Double.pi))°, "
                                   + "but the angle between two lines is at most 180°")
            }
        case .horizontalDistance, .verticalDistance:
            break
        default:
            guard typed > 1e-9 else {
                throw CommandError("would be \(NumberText.format(typed)), but it must be more than 0")
            }
        }
        return typed > 0 && current < 0 ? -typed : typed
    }
}
