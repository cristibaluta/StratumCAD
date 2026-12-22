import CADModel

/// Reads a command's arguments one after the other, with errors that point at the faulty token.
public struct ArgumentCursor {
    private let arguments: [ParsedArgument]
    private var index = 0
    public let defaultUnit: CAD.LengthUnit
    public let command: ParsedCommand
    /// The global parameters that a name or an expression in the command can use.
    public let parameters: CAD.GlobalParameters

    init(_ command: ParsedCommand,
         defaultUnit: CAD.LengthUnit,
         parameters: CAD.GlobalParameters = CAD.GlobalParameters()) {
        self.command = command
        self.arguments = command.arguments
        self.defaultUnit = defaultUnit
        self.parameters = parameters
    }

    public var isAtEnd: Bool {
        index >= arguments.count
    }
    /// How many arguments are left.
    public var remaining: Int {
        arguments.count - index
    }
    /// The arguments from the current one on, without consuming them.
    public var upcoming: ArraySlice<ParsedArgument> {
        arguments[index...]
    }
    public func peek() -> ParsedArgument? {
        index < arguments.count ? arguments[index] : nil
    }

    @discardableResult
    public mutating func take() -> ParsedArgument? {
        guard index < arguments.count else {
            return nil
        }
        defer {
            index += 1
        }
        return arguments[index]
    }

    /// An error that points at `token`, or just past the end of the command when an argument is missing.
    public func error(_ message: String, at token: CommandToken? = nil) -> CommandError {
        if let token {
            return CommandError(message, range: token.range)
        }
        let end = command.input.count
        return CommandError(message, range: end..<end)
    }

    /// If the next argument is one of the given words (any case), consumes it and returns the
    /// word as listed in `allowed`.
    public mutating func takeWord(_ allowed: [String]) -> String? {
        guard let a = peek(), case .word(let w) = a.value else {
            return nil
        }
        guard let match = allowed.first(where: { $0.uppercased() == w.uppercased() }) else {
            return nil
        }
        index += 1
        return match
    }

    /// True when the next argument is a number, a parameter name or an expression, so a command can
    /// tell a value from a point.
    public var nextIsNumeric: Bool {
        guard let a = peek() else {
            return false
        }
        switch a.value {
        case .number, .expression: return true
        case .word(let w): return parameters.isKnownName(w)
        default: return false
        }
    }

    /// A length, converted to millimetres. A parameter or expression may be given instead of a number:
    /// a length keeps its value, a plain number takes the default unit, an angle is refused.
    public mutating func length(_ what: String) throws -> Double {
        if let found = try takeParameterValue() {
            switch found.quantity.kind {
            case .length: return found.quantity.value
            case .scalar: return found.quantity.value * defaultUnit.millimetresPerUnit
            case .angle: throw error("\(what) is a length, but \"\(found.token.text)\" is an angle", at: found.token)
            }
        }
        let (value, unit, _) = try numeric(what)
        return value * (unit ?? defaultUnit).millimetresPerUnit
    }

    /// A length in millimetres where a plain number is millimetres whatever the drawing unit, as for
    /// lineweights. A parameter or expression may be given: a length keeps its value, an angle is refused.
    public mutating func millimetres(_ what: String) throws -> Double {
        if let found = try takeParameterValue() {
            switch found.quantity.kind {
            case .length, .scalar: return found.quantity.value
            case .angle: throw error("\(what) is a length, but \"\(found.token.text)\" is an angle", at: found.token)
            }
        }
        let (value, unit, _) = try numeric(what)
        return value * (unit ?? .millimetre).millimetresPerUnit
    }

    /// A plain number. A parameter or expression must give a plain number too, not a length or an angle.
    public mutating func number(_ what: String) throws -> Double {
        if let found = try takeParameterValue() {
            return try plainNumber(found, what)
        }
        return try numeric(what).value
    }

    /// An angle in degrees. A parameter or expression may be an angle or a plain number (in degrees).
    public mutating func angleDegrees(_ what: String) throws -> Double {
        if let found = try takeParameterValue() {
            guard found.quantity.kind != .length else {
                throw error("\(what) is an angle, but \"\(found.token.text)\" is a length", at: found.token)
            }
            return found.quantity.value
        }
        let (value, unit, token) = try numeric(what)
        guard unit == nil else {
            throw error("\(what) is an angle and takes no length unit", at: token)
        }
        return value
    }

    public mutating func integer(_ what: String) throws -> Int {
        if let found = try takeParameterValue() {
            let value = try plainNumber(found, what)
            guard value == value.rounded(), abs(value) < 1e9 else {
                throw error("\(what) must be a whole number", at: found.token)
            }
            return Int(value)
        }
        let (value, unit, token) = try numeric(what)
        guard unit == nil, value == value.rounded(), abs(value) < 1e9 else {
            throw error("\(what) must be a whole number", at: token)
        }
        return Int(value)
    }

    /// A point: `100,200`, `@50,30`, `@100<45` or a reference such as `#12.end`.
    /// `base` is the previous point, which relative input is measured from.
    public mutating func point(_ what: String, base: SIMD2<Double>?, in doc: CAD.Document) throws -> ResolvedPoint {
        guard let a = take() else {
            throw error("missing \(what)")
        }
        switch a.value {
        case .point(let input):
            guard let p = input.resolved(relativeTo: base) else {
                throw error("a relative point needs a point before it", at: a.token)
            }
            return ResolvedPoint(position: p)
        case .reference(let r):
            return try ReferenceResolver.point(r, in: doc, token: a.token)
        default:
            throw error("expected \(what) (x,y or @x,y or @distance<angle or #12.end), found \"\(a.token.text)\"",
                        at: a.token)
        }
    }

    public mutating func reference(_ what: String) throws -> (reference: Reference, token: CommandToken) {
        guard let a = take() else {
            throw error("missing \(what)")
        }
        guard case .reference(let r) = a.value else {
            throw error("expected \(what) such as #12, found \"\(a.token.text)\"", at: a.token)
        }
        return (r, a.token)
    }

    /// Call when the command has read everything it takes: any argument left over is an error.
    public func expectEnd() throws {
        if let a = peek() {
            throw error("unexpected \"\(a.token.text)\"", at: a.token)
        }
    }

    /// The next argument when it is an expression or the name of a parameter, evaluated and consumed.
    /// Nil, with nothing consumed, for anything else, so the number reader can take over.
    private mutating func takeParameterValue() throws -> (quantity: CAD.Quantity, token: CommandToken)? {
        guard let a = peek() else {
            return nil
        }
        let text: String
        switch a.value {
        case .expression(let s):
            text = s
        case .word(let w):
            guard parameters.isKnownName(w) else {
                return nil
            }
            text = w
        default:
            return nil
        }
        index += 1
        do {
            return (try parameters.evaluate(text), a.token)
        } catch let e as CAD.ExpressionError {
            throw error(e.message, at: a.token)
        }
    }

    private func plainNumber(_ found: (quantity: CAD.Quantity, token: CommandToken), _ what: String) throws -> Double {
        guard found.quantity.kind == .scalar else {
            let kind = found.quantity.kind == .length ? "a length" : "an angle"
            throw error("\(what) is a plain number, but \"\(found.token.text)\" is \(kind)", at: found.token)
        }
        return found.quantity.value
    }

    private mutating func numeric(_ what: String) throws -> (value: Double, unit: CAD.LengthUnit?, token: CommandToken) {
        guard let a = take() else {
            throw error("missing \(what)")
        }
        switch a.value {
        case let .number(v, unit):
            return (v, unit, a.token)
        default:
            throw error("expected \(what) as a number, found \"\(a.token.text)\"", at: a.token)
        }
    }
}
