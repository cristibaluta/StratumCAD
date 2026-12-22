extension CAD.ParameterTable {
    /// The evaluated parameters by lowercased name: lengths in millimetres, angles in degrees. Throws
    /// `ModelError` when a name or an expression breaks the rules of `CAD.GlobalParameters`, or when
    /// parameters depend on each other in a circle (step 9.4).
    public func values() throws -> [String: CAD.Quantity] {
        try CAD.ParameterEvaluation.values(of: all)
    }

    /// The parameters whose expressions use `name`, in order.
    public func dependents(of name: String) -> [String] {
        let key = name.lowercased()
        return all.filter { p in
            guard p.name.lowercased() != key,
                  let used = try? CAD.ParameterExpression.names(in: p.expression) else {
                return false
            }
            return used.contains { $0.lowercased() == key }
        }.map { $0.name }
    }
}

extension CAD.Document {
    /// The document's parameters, evaluated (see `CAD.ParameterTable.values()`).
    public func parameterValues() throws -> [String: CAD.Quantity] {
        try parameters.values()
    }

    /// What the expression of a dimension of `kind` gives with the document's own parameters `values`:
    /// millimetres for a distance, radius or diameter (a plain number is in the drawing unit), radians for
    /// an angle (a plain number is in degrees). The value has no sign; the dimension keeps the one it has.
    /// Throws `ModelError` when the expression does not evaluate, uses a name that is not a parameter of
    /// the document, or gives the wrong kind of value.
    public func dimensionValue(of expression: String,
                               for kind: CAD.Constraint.Kind,
                               values: [String: CAD.Quantity]) throws -> Double {
        let q: CAD.Quantity
        do {
            q = try CAD.ParameterExpression.evaluate(expression) { name in
                values[name.lowercased()]
            }
        } catch let e as CAD.ExpressionError {
            throw CAD.ModelError(.invalidExpression, "\"\(expression)\": \(e.message)")
        }
        switch (kind, q.kind) {
        case (.angle, .angle), (.angle, .scalar):
            return q.value * Double.pi / 180
        case (.angle, .length):
            throw CAD.ModelError(.invalidExpression, "\"\(expression)\" gives a length, but an angle is needed")
        case (_, .length):
            return q.value
        case (_, .scalar):
            return q.value * header.units.millimetresPerUnit
        case (_, .angle):
            throw CAD.ModelError(.invalidExpression, "\"\(expression)\" gives an angle, but a length is needed")
        }
    }

    /// The dimensions whose expressions use the parameter `name` directly, in ID order.
    public func dimensions(using name: String) -> [CAD.ID] {
        let key = name.lowercased()
        return modelSpace.constraints.keys.sorted().filter { id in
            guard let x = modelSpace.constraints[id]?.dimension?.expression,
                  let used = try? CAD.ParameterExpression.names(in: x) else {
                return false
            }
            return used.contains { $0.lowercased() == key }
        }
    }

    /// Problems with the parameters and with the expressions of dimensions, for `validate()`.
    func parameterIssues() -> [CAD.ModelError] {
        let values: [String: CAD.Quantity]
        do {
            values = try parameterValues()
        } catch let e as CAD.ModelError {
            return [e]
        } catch {
            return [CAD.ModelError(.invalidExpression, "\(error)")]
        }
        var issues: [CAD.ModelError] = []
        for id in modelSpace.constraints.keys.sorted() {
            guard let constraint = modelSpace.constraints[id],
                  let expression = constraint.dimension?.expression else {
                continue
            }
            do {
                _ = try dimensionValue(of: expression, for: constraint.kind, values: values)
            } catch var e as CAD.ModelError {
                e.message = "dimension #\(id) \(e.message)"
                e.object = id
                issues.append(e)
            } catch {
            }
        }
        return issues
    }
}
