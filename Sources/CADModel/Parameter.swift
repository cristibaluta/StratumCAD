extension CAD {
    public enum ParameterUnit: String, Sendable, Codable, CaseIterable {
        case millimetre = "mm"
        case inch = "in"
        case degree = "deg"
        case radian = "rad"
        case unitless = "none"
    }

    /// A named value. The expression is stored as text and evaluated by `CAD.ParameterTable.values()` or
    /// `CAD.GlobalParameters` (step 9.4).
    public struct Parameter: Sendable, Equatable {
        public var name: String
        public var unit: ParameterUnit
        public var expression: String

        public init(name: String, unit: ParameterUnit = .millimetre, expression: String) {
            self.name = name
            self.unit = unit
            self.expression = expression
        }
    }

    public struct ParameterTable: Sendable, Equatable {
        /// In the order they were added.
        public internal(set) var all: [Parameter] = []

        public init() {}

        /// Builds a table from loaded parameters, applying the same rules as `add`.
        public init(_ parameters: [Parameter]) throws {
            for p in parameters {
                try add(p)
            }
        }

        public func parameter(named name: String) -> Parameter? {
            let key = name.lowercased()
            return all.first { $0.name.lowercased() == key }
        }

        /// Names are identifiers (letters, digits, underscore; not starting with a digit)
        /// and are unique, ignoring case.
        public mutating func add(_ p: Parameter) throws {
            guard Self.isValidName(p.name) else {
                throw ModelError(.invalidName,
                                 "parameter name \"\(p.name)\" must be letters, digits and underscores, not starting with a digit")
            }
            guard parameter(named: p.name) == nil else {
                throw ModelError(.duplicateName, "parameter \"\(p.name)\" already exists")
            }
            guard !p.expression.allSatisfy({ $0.isWhitespace }) else {
                throw ModelError(.invalidValue, "parameter \"\(p.name)\" has an empty expression")
            }
            all.append(p)
        }

        static func isValidName(_ s: String) -> Bool {
            guard let first = s.unicodeScalars.first else {
                return false
            }
            func isAlpha(_ c: Unicode.Scalar) -> Bool {
                (65...90).contains(c.value) || (97...122).contains(c.value) || c == "_"
            }
            func isDigit(_ c: Unicode.Scalar) -> Bool {
                (48...57).contains(c.value)
            }
            return isAlpha(first) && s.unicodeScalars.allSatisfy { isAlpha($0) || isDigit($0) }
        }
    }
}
