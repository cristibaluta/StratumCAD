extension CAD {
    /// Checks and evaluates a list of parameters (global or of a document): names are valid and unique
    /// (ignoring case), not a unit or a constant; every expression evaluates, none depends on itself, and
    /// each gives the kind of value its unit asks for. Values are keyed by lowercased name (step 9.4).
    enum ParameterEvaluation {
        /// Checks a whole list and evaluates it.
        static func values(of list: [Parameter]) throws -> [String: Quantity] {
            var byName: [String: Parameter] = [:]
            for p in list {
                let key = p.name.lowercased()
                guard ParameterTable.isValidName(p.name) else {
                    throw ModelError(.invalidName,
                                     "parameter name \"\(p.name)\" must be letters, digits and underscores, not starting with a digit")
                }
                guard !ParameterExpression.constants.contains(key), !ParameterExpression.unitWords.contains(key) else {
                    throw ModelError(.invalidName, "\"\(p.name)\" is a unit or a constant and cannot be a parameter name")
                }
                guard byName[key] == nil else {
                    throw ModelError(.duplicateName, "parameter \"\(p.name)\" already exists")
                }
                guard !p.expression.allSatisfy({ $0.isWhitespace }) else {
                    throw ModelError(.invalidValue, "parameter \"\(p.name)\" has an empty expression")
                }
                byName[key] = p
            }
            var resolver = Resolver(parameters: byName)
            for p in list {
                _ = try resolver.resolve(p.name.lowercased())
            }
            return resolver.values
        }

        /// Evaluates parameters on demand, each once, and finds cycles.
        private struct Resolver {
            let parameters: [String: Parameter]
            var values: [String: Quantity] = [:]
            var stack: [String] = []

            init(parameters: [String: Parameter]) {
                self.parameters = parameters
            }

            mutating func resolve(_ key: String) throws -> Quantity {
                if let done = values[key] {
                    return done
                }
                let table = parameters
                guard let p = table[key] else {
                    throw ModelError(.danglingReference, "parameter \"\(key)\" does not exist")
                }
                if let start = stack.firstIndex(of: key) {
                    let names = (stack[start...] + [key]).map { table[$0]?.name ?? $0 }
                    throw ModelError(.parameterCycle,
                                     "parameters depend on each other in a circle: " + names.joined(separator: " -> "))
                }
                stack.append(key)
                defer {
                    stack.removeLast()
                }

                let result: Quantity
                do {
                    result = try ParameterExpression.evaluate(p.expression) { name in
                        let dependency = name.lowercased()
                        guard table[dependency] != nil else {
                            return nil
                        }
                        return try self.resolve(dependency)
                    }
                } catch let e as ExpressionError {
                    throw ModelError(.invalidExpression, "parameter \"\(p.name)\": \(e.message)")
                }
                guard let coerced = Self.coerce(result, to: p.unit) else {
                    throw ModelError(.invalidExpression,
                                     "parameter \"\(p.name)\" has unit \"\(p.unit.rawValue)\", but its expression gives \(result.kind.article)")
                }
                values[key] = coerced
                return coerced
            }

            /// A plain number takes the parameter's unit. Anything else must already be the right kind.
            static func coerce(_ q: Quantity, to unit: ParameterUnit) -> Quantity? {
                switch (unit, q.kind) {
                case (.millimetre, .length), (.inch, .length), (.degree, .angle), (.radian, .angle), (.unitless, .scalar):
                    return q
                case (.millimetre, .scalar): return Quantity(q.value, .length)
                case (.inch, .scalar): return Quantity(q.value * 25.4, .length)
                case (.degree, .scalar): return Quantity(q.value, .angle)
                case (.radian, .scalar): return Quantity(q.value * 180 / Double.pi, .angle)
                default: return nil
                }
            }
        }
    }
}
