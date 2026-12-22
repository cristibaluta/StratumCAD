import Foundation

extension CAD {
    /// A number with a kind. Lengths are held in millimetres and angles in degrees, whatever unit was typed.
    public struct Quantity: Sendable, Equatable {
        public enum Kind: String, Sendable {
            case length
            case angle
            /// A plain number, such as a count or a factor.
            case scalar

            /// "a length", for messages.
            var article: String {
                switch self {
                case .length: return "a length"
                case .angle: return "an angle"
                case .scalar: return "a plain number"
                }
            }
        }

        public var value: Double
        public var kind: Kind

        public init(_ value: Double, _ kind: Kind) {
            self.value = value
            self.kind = kind
        }
    }

    /// An expression that cannot be read or evaluated.
    public struct ExpressionError: Error, Equatable, Sendable, CustomStringConvertible {
        public var message: String
        /// Character offsets into the expression text, when the problem is at a known place.
        public var range: Range<Int>?

        public init(_ message: String, range: Range<Int>? = nil) {
            self.message = message
            self.range = range
        }

        public var description: String {
            guard let r = range else {
                return message
            }
            return "\(message) (column \(r.lowerBound + 1))"
        }
    }

    /// Reads and evaluates the text of a parameter: `300 mm`, `stock_w - 2 * margin`, `(a + b) / 2`, `45deg`.
    ///
    /// - Numbers may carry a unit written right after them: `mm`, `in`, `deg` or `rad`.
    /// - Operators are `+ - * / ^` and parentheses. `^` takes plain numbers only. `pi` is a constant.
    /// - Names are looked up through `lookup`, which returns nil for a name it does not know.
    /// - Only lengths, angles and plain numbers exist, so `length * length` is refused. Adding or
    ///   subtracting needs the same kind on both sides, so `margin + 5` is refused and `margin + 5mm` is not.
    public enum ParameterExpression {
        /// The value of a named parameter, or nil when there is none by that name.
        public typealias Lookup = (_ name: String) throws -> Quantity?

        public static func evaluate(_ text: String, lookup: Lookup) throws -> Quantity {
            let tokens = try tokenize(text)
            guard tokens.count > 1 else {
                throw ExpressionError("the expression is empty")
            }
            var i = 0
            let result = try parseSum(tokens, &i, lookup)
            guard tokens[i].kind == .end else {
                throw ExpressionError("unexpected \"\(tokens[i].text)\"", range: tokens[i].range)
            }
            return result
        }

        /// The names the expression uses, in order of appearance (with repeats removed, ignoring case).
        /// It checks the text but does not evaluate it, so unknown names are fine here.
        public static func names(in text: String) throws -> [String] {
            var seen = Set<String>()
            var out: [String] = []
            for t in try tokenize(text) where t.kind == .name {
                if seen.insert(t.text.lowercased()).inserted {
                    out.append(t.text)
                }
            }
            return out
        }

        /// Constants that cannot be used as a parameter name.
        static let constants: Set<String> = ["pi"]

        /// True for a constant such as `pi`, ignoring case.
        public static func isConstant(_ name: String) -> Bool {
            constants.contains(name.lowercased())
        }

        /// Unit words that cannot be used as a parameter name.
        static let unitWords: Set<String> = ["mm", "in", "deg", "rad"]

        // MARK: tokens

        private struct Token: Equatable {
            enum Kind {
                case number
                case name
                case op
                case end
            }

            var kind: Kind
            var text: String
            var range: Range<Int>
            var number: Double = 0
            var unit: String? = nil
        }

        private static func isDigit(_ c: Character) -> Bool {
            c >= "0" && c <= "9"
        }

        private static func isLetter(_ c: Character) -> Bool {
            c.isASCII && c.isLetter
        }

        private static func tokenize(_ text: String) throws -> [Token] {
            let chars = Array(text)
            let n = chars.count
            var tokens: [Token] = []
            var i = 0
            while i < n {
                let c = chars[i]
                if c == " " || c == "\t" || c == "\n" || c == "\r" {
                    i += 1
                    continue
                }
                let start = i
                if isDigit(c) || (c == "." && i + 1 < n && isDigit(chars[i + 1])) {
                    while i < n, isDigit(chars[i]) {
                        i += 1
                    }
                    if i < n, chars[i] == "." {
                        i += 1
                        while i < n, isDigit(chars[i]) {
                            i += 1
                        }
                    }
                    // An exponent only counts when digits follow, so `2e` is a 2 with a unit "e".
                    if i < n, chars[i] == "e" || chars[i] == "E" {
                        var j = i + 1
                        if j < n, chars[j] == "+" || chars[j] == "-" {
                            j += 1
                        }
                        if j < n, isDigit(chars[j]) {
                            while j < n, isDigit(chars[j]) {
                                j += 1
                            }
                            i = j
                        }
                    }
                    var numberText = String(chars[start..<i])
                    if numberText.hasPrefix(".") {
                        numberText = "0" + numberText
                    }
                    if numberText.hasSuffix(".") {
                        numberText += "0"
                    }
                    guard let value = Double(numberText), value.isFinite else {
                        throw ExpressionError("\"\(numberText)\" is not a number", range: start..<i)
                    }
                    var unit: String? = nil
                    let unitStart = i
                    while i < n, isLetter(chars[i]) {
                        i += 1
                    }
                    if i > unitStart {
                        // Letters right after a number are its unit.
                        let word = String(chars[unitStart..<i]).lowercased()
                        guard unitWords.contains(word) else {
                            throw ExpressionError("unknown unit \"\(String(chars[unitStart..<i]))\"; use mm, in, deg or rad",
                                                  range: unitStart..<i)
                        }
                        unit = word
                    } else {
                        // A unit may follow after spaces (`300 mm`). Any other word after a space is not a unit.
                        var k = i
                        while k < n, chars[k] == " " || chars[k] == "\t" {
                            k += 1
                        }
                        var end = k
                        while end < n, isLetter(chars[end]) || isDigit(chars[end]) || chars[end] == "_" {
                            end += 1
                        }
                        if end > k {
                            let word = String(chars[k..<end]).lowercased()
                            if unitWords.contains(word) {
                                unit = word
                                i = end
                            }
                        }
                    }
                    var token = Token(kind: .number, text: String(chars[start..<i]), range: start..<i)
                    token.number = value
                    token.unit = unit
                    tokens.append(token)
                } else if isLetter(c) || c == "_" {
                    while i < n, isLetter(chars[i]) || isDigit(chars[i]) || chars[i] == "_" {
                        i += 1
                    }
                    tokens.append(Token(kind: .name, text: String(chars[start..<i]), range: start..<i))
                } else if "+-*/^()".contains(c) {
                    i += 1
                    tokens.append(Token(kind: .op, text: String(c), range: start..<i))
                } else {
                    throw ExpressionError("unexpected character \"\(c)\"", range: start..<(start + 1))
                }
            }
            tokens.append(Token(kind: .end, text: "the end of the expression", range: n..<n))
            return tokens
        }

        // MARK: grammar
        //
        // sum     = product { ("+" | "-") product }
        // product = unary { ("*" | "/") unary }
        // unary   = ("-" | "+") unary | power
        // power   = primary [ "^" unary ]
        // primary = number [unit] | name | "(" sum ")"

        private static func isOperator(_ t: Token, _ symbols: String) -> Bool {
            t.kind == .op && symbols.contains(t.text)
        }

        private static func parseSum(_ tokens: [Token], _ i: inout Int, _ lookup: Lookup) throws -> Quantity {
            var left = try parseProduct(tokens, &i, lookup)
            while isOperator(tokens[i], "+-") {
                let op = tokens[i]
                i += 1
                let right = try parseProduct(tokens, &i, lookup)
                left = try addOrSubtract(left, right, subtract: op.text == "-", at: op.range)
            }
            return left
        }

        private static func parseProduct(_ tokens: [Token], _ i: inout Int, _ lookup: Lookup) throws -> Quantity {
            var left = try parseUnary(tokens, &i, lookup)
            while isOperator(tokens[i], "*/") {
                let op = tokens[i]
                i += 1
                let right = try parseUnary(tokens, &i, lookup)
                if op.text == "*" {
                    left = try multiply(left, right, at: op.range)
                } else {
                    left = try divide(left, right, at: op.range)
                }
            }
            return left
        }

        private static func parseUnary(_ tokens: [Token], _ i: inout Int, _ lookup: Lookup) throws -> Quantity {
            if isOperator(tokens[i], "+-") {
                let op = tokens[i]
                i += 1
                let operand = try parseUnary(tokens, &i, lookup)
                if op.text == "-" {
                    return Quantity(-operand.value, operand.kind)
                }
                return operand
            }
            return try parsePower(tokens, &i, lookup)
        }

        private static func parsePower(_ tokens: [Token], _ i: inout Int, _ lookup: Lookup) throws -> Quantity {
            let base = try parsePrimary(tokens, &i, lookup)
            guard isOperator(tokens[i], "^") else {
                return base
            }
            let op = tokens[i]
            i += 1
            let exponent = try parseUnary(tokens, &i, lookup)
            guard base.kind == .scalar, exponent.kind == .scalar else {
                throw ExpressionError("a power needs plain numbers on both sides", range: op.range)
            }
            return try checked(pow(base.value, exponent.value), .scalar, at: op.range)
        }

        private static func parsePrimary(_ tokens: [Token], _ i: inout Int, _ lookup: Lookup) throws -> Quantity {
            let t = tokens[i]
            switch t.kind {
            case .number:
                i += 1
                return quantity(of: t)
            case .name:
                i += 1
                if constants.contains(t.text.lowercased()) {
                    return Quantity(Double.pi, .scalar)
                }
                guard let found = try lookup(t.text) else {
                    throw ExpressionError("unknown parameter \"\(t.text)\"", range: t.range)
                }
                return found
            case .op where t.text == "(":
                i += 1
                let inner = try parseSum(tokens, &i, lookup)
                guard isOperator(tokens[i], ")") else {
                    throw ExpressionError("missing \")\"", range: tokens[i].range)
                }
                i += 1
                return inner
            default:
                throw ExpressionError("expected a number or a parameter name, found \(describe(t))", range: t.range)
            }
        }

        private static func describe(_ t: Token) -> String {
            if t.kind == .end {
                return t.text
            }
            return "\"\(t.text)\""
        }

        private static func quantity(of t: Token) -> Quantity {
            switch t.unit {
            case "mm": return Quantity(t.number, .length)
            case "in": return Quantity(t.number * 25.4, .length)
            case "deg": return Quantity(t.number, .angle)
            case "rad": return Quantity(t.number * 180 / Double.pi, .angle)
            default: return Quantity(t.number, .scalar)
            }
        }

        // MARK: arithmetic

        private static func checked(_ value: Double, _ kind: Quantity.Kind, at range: Range<Int>) throws -> Quantity {
            guard value.isFinite else {
                throw ExpressionError("the result is not a finite number", range: range)
            }
            return Quantity(value, kind)
        }

        private static func addOrSubtract(_ a: Quantity,
                                          _ b: Quantity,
                                          subtract: Bool,
                                          at range: Range<Int>) throws -> Quantity {
            guard a.kind == b.kind else {
                var message = "cannot add or subtract \(a.kind.article) and \(b.kind.article)"
                if a.kind == .scalar || b.kind == .scalar {
                    message += "; give the number a unit, such as 5mm or 90deg"
                }
                throw ExpressionError(message, range: range)
            }
            return try checked(subtract ? a.value - b.value : a.value + b.value, a.kind, at: range)
        }

        private static func multiply(_ a: Quantity, _ b: Quantity, at range: Range<Int>) throws -> Quantity {
            if a.kind == .scalar {
                return try checked(a.value * b.value, b.kind, at: range)
            }
            if b.kind == .scalar {
                return try checked(a.value * b.value, a.kind, at: range)
            }
            throw ExpressionError("cannot multiply \(a.kind.article) by \(b.kind.article); areas are not supported",
                                  range: range)
        }

        private static func divide(_ a: Quantity, _ b: Quantity, at range: Range<Int>) throws -> Quantity {
            guard b.value != 0 else {
                throw ExpressionError("division by zero", range: range)
            }
            if b.kind == .scalar {
                return try checked(a.value / b.value, a.kind, at: range)
            }
            guard a.kind == b.kind else {
                throw ExpressionError("cannot divide \(a.kind.article) by \(b.kind.article)", range: range)
            }
            return try checked(a.value / b.value, .scalar, at: range)
        }
    }
}
