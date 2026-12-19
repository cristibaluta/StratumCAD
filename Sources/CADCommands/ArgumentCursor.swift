import CADModel

/// Reads a command's arguments one after the other, with errors that point at the faulty token.
public struct ArgumentCursor {
    private let arguments: [ParsedArgument]
    private var index = 0
    public let defaultUnit: CAD.LengthUnit
    public let command: ParsedCommand

    init(_ command: ParsedCommand, defaultUnit: CAD.LengthUnit) {
        self.command = command
        self.arguments = command.arguments
        self.defaultUnit = defaultUnit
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

    /// A length, converted to millimetres.
    public mutating func length(_ what: String) throws -> Double {
        let (value, unit, _) = try numeric(what)
        return value * (unit ?? defaultUnit).millimetresPerUnit
    }

    public mutating func number(_ what: String) throws -> Double {
        try numeric(what).value
    }

    /// An angle in degrees.
    public mutating func angleDegrees(_ what: String) throws -> Double {
        let (value, unit, token) = try numeric(what)
        guard unit == nil else {
            throw error("\(what) is an angle and takes no length unit", at: token)
        }
        return value
    }

    public mutating func integer(_ what: String) throws -> Int {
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

    private mutating func numeric(_ what: String) throws -> (value: Double, unit: CAD.LengthUnit?, token: CommandToken) {
        guard let a = take() else {
            throw error("missing \(what)")
        }
        switch a.value {
        case let .number(v, unit):
            return (v, unit, a.token)
        case .expression:
            throw error("expressions such as \"\(a.token.text)\" are evaluated from step 9.4; type a number for now",
                        at: a.token)
        default:
            throw error("expected \(what) as a number, found \"\(a.token.text)\"", at: a.token)
        }
    }
}
