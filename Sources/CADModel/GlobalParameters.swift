import Foundation

extension CAD {
    /// Named values that belong to the user and not to one document, so every command can use them
    /// (`CIRCLE 0,0 pocket_w/2`). They are kept in their own file (see `CAD.JSON.encode(_:)`).
    ///
    /// A parameter is a name, a unit and an expression, as in `CAD.Parameter`. An expression may use
    /// other parameters. The set always holds: every name is valid and unique (ignoring case), every
    /// expression evaluates, none depends on itself and each one gives the kind of value its unit
    /// asks for. A change that would break one of these throws and leaves the set as it was.
    ///
    /// Commands use the value a parameter has when the command runs. Nothing in a drawing remembers
    /// the parameter, so changing a parameter later does not move existing objects.
    public struct GlobalParameters: Sendable, Equatable {
        /// In the order they were added.
        public private(set) var all: [Parameter] = []

        /// Evaluated values by lowercased name.
        private var values: [String: Quantity] = [:]

        public init() {}

        /// Builds a set from a list (a loaded file), applying the same rules as `set`.
        public init(_ parameters: [Parameter]) throws {
            values = try Self.checkedValues(parameters)
            all = parameters
        }

        public var isEmpty: Bool {
            all.isEmpty
        }

        // MARK: reading

        public func parameter(named name: String) -> Parameter? {
            let key = name.lowercased()
            return all.first { $0.name.lowercased() == key }
        }

        /// The evaluated value of a parameter: lengths in millimetres, angles in degrees.
        public func value(of name: String) -> Quantity? {
            values[name.lowercased()]
        }

        /// True for a parameter name and for a constant such as `pi`: names an expression can use.
        public func isKnownName(_ name: String) -> Bool {
            values[name.lowercased()] != nil || ParameterExpression.constants.contains(name.lowercased())
        }

        /// Evaluates text such as `pocket_w / 2` with these parameters.
        public func evaluate(_ expression: String) throws -> Quantity {
            try ParameterExpression.evaluate(expression) { name in
                values[name.lowercased()]
            }
        }

        /// The parameters whose expressions use `name`, in order.
        public func dependents(of name: String) -> [String] {
            let key = name.lowercased()
            return all.filter { p in
                guard p.name.lowercased() != key,
                      let used = try? ParameterExpression.names(in: p.expression) else {
                    return false
                }
                return used.contains { $0.lowercased() == key }
            }.map { $0.name }
        }

        // MARK: changing

        /// Adds a parameter, or replaces the one with the same name (ignoring case) and keeps its place.
        public mutating func set(_ parameter: Parameter) throws {
            var list = all
            let key = parameter.name.lowercased()
            if let i = list.firstIndex(where: { $0.name.lowercased() == key }) {
                list[i] = parameter
            } else {
                list.append(parameter)
            }
            values = try Self.checkedValues(list)
            all = list
        }

        /// Removes a parameter and returns it. A parameter that others use cannot be removed.
        @discardableResult
        public mutating func remove(named name: String) throws -> Parameter {
            let key = name.lowercased()
            guard let i = all.firstIndex(where: { $0.name.lowercased() == key }) else {
                throw ModelError(.danglingReference, "parameter \"\(name)\" does not exist")
            }
            let users = dependents(of: name)
            guard users.isEmpty else {
                let list = users.map { "\"\($0)\"" }.joined(separator: ", ")
                throw ModelError(.parameterInUse, "parameter \"\(all[i].name)\" is used by \(list)")
            }
            values[key] = nil
            return all.remove(at: i)
        }

        // MARK: checking

        /// Checks a whole list and evaluates it.
        private static func checkedValues(_ list: [Parameter]) throws -> [String: Quantity] {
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
