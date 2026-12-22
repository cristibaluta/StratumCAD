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

        /// Values of the document's own parameters, by lowercased name, laid over the global ones for
        /// one command (see `overlaid(by:)`). Empty in the set the session keeps.
        public private(set) var documentValues: [String: Quantity] = [:]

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

        /// The evaluated value of a parameter: lengths in millimetres, angles in degrees. A document
        /// parameter wins over a global one with the same name.
        public func value(of name: String) -> Quantity? {
            documentValues[name.lowercased()] ?? values[name.lowercased()]
        }

        /// True for a parameter name and for a constant such as `pi`: names an expression can use.
        public func isKnownName(_ name: String) -> Bool {
            value(of: name) != nil || ParameterExpression.isConstant(name)
        }

        /// True when `name` is a parameter of the document laid over this set.
        public func isDocumentName(_ name: String) -> Bool {
            documentValues[name.lowercased()] != nil
        }

        /// Evaluates text such as `pocket_w / 2` with these parameters.
        public func evaluate(_ expression: String) throws -> Quantity {
            try ParameterExpression.evaluate(expression) { name in
                value(of: name)
            }
        }

        /// This set with the document parameters `documentValues` (lowercased names) laid over it, so a
        /// command can use both; a document parameter hides a global one with the same name.
        public func overlaid(by documentValues: [String: Quantity]) -> GlobalParameters {
            var copy = self
            copy.documentValues = documentValues
            return copy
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

        /// Checks a whole list and evaluates it.
        private static func checkedValues(_ list: [Parameter]) throws -> [String: Quantity] {
            try ParameterEvaluation.values(of: list)
        }
    }
}
