import CADModel

public struct CommandToken: Sendable, Equatable {
    public let text: String
    /// Character offsets into the command text.
    public let range: Range<Int>
}

/// Names a point on an existing object: `#12`, `#12.start`, `#12.end`, `#12.mid`, `#12.center`.
public struct Reference: Sendable, Equatable {
    public enum Part: String, Sendable, Equatable {
        case start, end, mid, center
    }
    public var id: CAD.ID
    public var part: Part?

    public init(id: CAD.ID, part: Part? = nil) {
        self.id = id
        self.part = part
    }
}

/// A point as typed. Lengths are already in millimetres; polar angles are in degrees.
public enum PointInput: Sendable, Equatable {
    case absolute(SIMD2<Double>)            // 100,200
    case relative(SIMD2<Double>)            // @50,30
    case polar(distance: Double, degrees: Double, relative: Bool)   // @100<45 or 100<45

    public var isRelative: Bool {
        switch self {
        case .absolute: return false
        case .relative: return true
        case .polar(_, _, let relative): return relative
        }
    }

    /// The position, given the previous point. Nil when the input is relative and there is no previous point.
    public func resolved(relativeTo base: SIMD2<Double>?) -> SIMD2<Double>? {
        switch self {
        case .absolute(let p):
            return p
        case .relative(let d):
            guard let base else {
                return nil
            }
            return base + d
        case let .polar(distance, degrees, relative):
            let v = Self.polarVector(distance: distance, degrees: degrees)
            if relative {
                guard let base else {
                    return nil
                }
                return base + v
            }
            return v
        }
    }

    /// Exact at 0, 90, 180 and 270 degrees, so `@100<90` is (0, 100) and not (6e-15, 100).
    static func polarVector(distance: Double, degrees: Double) -> SIMD2<Double> {
        var a = degrees.truncatingRemainder(dividingBy: 360)
        if a < 0 {
            a += 360
        }
        switch a {
        case 0: return SIMD2(distance, 0)
        case 90: return SIMD2(0, distance)
        case 180: return SIMD2(-distance, 0)
        case 270: return SIMD2(0, -distance)
        default: return SIMD2<Double>.polar(radius: distance, angle: a * Double.pi / 180)
        }
    }
}

public enum CommandArgument: Sendable, Equatable {
    /// A plain number, with the unit if one was typed (`25.4mm`, `1in`).
    case number(Double, unit: CAD.LengthUnit?)
    case point(PointInput)
    case reference(Reference)
    /// Letters only: an option such as `C`, or a parameter name. The command decides which.
    case word(String)
    /// `(pocket_w / 2)` without its parentheses, or a bare name or formula such as `pocket_w/2`.
    case expression(String)
    /// `"Layer name"` without its quotes.
    case text(String)
}

public struct ParsedArgument: Sendable, Equatable {
    public let value: CommandArgument
    public let token: CommandToken
}

public struct ParsedCommand: Sendable, Equatable {
    public let input: String
    public let name: CommandToken
    public let arguments: [ParsedArgument]
}

/// Parses one complete command line (step 3.1).
///
/// Tokens are separated by spaces. Points are `100,200`, `@50,30` or `@100<45` (no spaces inside).
/// Numbers use a decimal point and may carry a unit (`1.5in`, `25mm`). References are `#12` or `#12.end`.
/// An expression with spaces goes in parentheses. A bad token is reported with its position.
///
/// With `parameters`, the parts of a point and of an angle may be parameter names or expressions
/// (`@width,height/2`, `@100<ang`). They are evaluated here, so the command gets millimetres and degrees.
public enum CommandParser {
    public static func parse(_ input: String,
                             defaultUnit: CAD.LengthUnit = .millimetre,
                             parameters: CAD.GlobalParameters? = nil) throws -> ParsedCommand {
        let tokens = try tokenize(input)
        guard let first = tokens.first else {
            throw CommandError("empty command", range: 0..<0)
        }
        guard first.text.allSatisfy({ $0.isASCII && $0.isLetter }) else {
            throw CommandError("a command starts with its name, such as LINE or L", range: first.range)
        }
        var args: [ParsedArgument] = []
        for t in tokens.dropFirst() {
            args.append(ParsedArgument(value: try classify(t, defaultUnit: defaultUnit, parameters: parameters), token: t))
        }
        return ParsedCommand(input: input, name: first, arguments: args)
    }

    // MARK: tokens

    private static func isSpace(_ c: Character) -> Bool {
        c == " " || c == "\t" || c == "\n" || c == "\r"
    }

    static func tokenize(_ input: String) throws -> [CommandToken] {
        let chars = Array(input)
        var tokens: [CommandToken] = []
        var i = 0
        while i < chars.count {
            if isSpace(chars[i]) {
                i += 1
                continue
            }
            let start = i
            if chars[i] == "(" {
                var depth = 0
                var j = i
                while j < chars.count {
                    if chars[j] == "(" {
                        depth += 1
                    } else if chars[j] == ")" {
                        depth -= 1
                        if depth == 0 {
                            break
                        }
                    }
                    j += 1
                }
                guard j < chars.count else {
                    throw CommandError("missing ')' to close the expression", range: start..<chars.count)
                }
                i = j + 1
                if i < chars.count, !isSpace(chars[i]) {
                    throw CommandError("expected a space after ')'", range: start..<(i + 1))
                }
            } else if chars[i] == "\"" {
                var j = i + 1
                while j < chars.count, chars[j] != "\"" {
                    j += 1
                }
                guard j < chars.count else {
                    throw CommandError("missing closing quote", range: start..<chars.count)
                }
                i = j + 1
                if i < chars.count, !isSpace(chars[i]) {
                    throw CommandError("expected a space after the closing quote", range: start..<(i + 1))
                }
            } else {
                while i < chars.count, !isSpace(chars[i]) {
                    i += 1
                }
            }
            tokens.append(CommandToken(text: String(chars[start..<i]), range: start..<i))
        }
        return tokens
    }

    // MARK: one token

    static func classify(_ t: CommandToken,
                         defaultUnit: CAD.LengthUnit,
                         parameters: CAD.GlobalParameters? = nil) throws -> CommandArgument {
        let s = t.text
        func fail(_ m: String) -> CommandError {
            CommandError(m, range: t.range)
        }

        if s.hasPrefix("(") {
            let inner = String(s.dropFirst().dropLast()).trimmed
            guard !inner.isEmpty else {
                throw fail("empty expression")
            }
            return .expression(inner)
        }
        if s.hasPrefix("\"") {
            return .text(String(s.dropFirst().dropLast()))
        }
        if s.contains("(") || s.contains(")") || s.contains("\"") {
            throw fail("misplaced parenthesis or quote; put an expression that contains spaces in parentheses")
        }
        if s.hasPrefix("#") {
            return .reference(try parseReference(s, fail))
        }
        if s.hasPrefix("@") {
            return .point(try parsePoint(String(s.dropFirst()),
                                         relative: true,
                                         defaultUnit: defaultUnit,
                                         parameters: parameters,
                                         fail))
        }
        guard let first = s.first else {
            throw fail("empty token")
        }

        // `2P` and `3P` are options (CIRCLE 2P ...), not numbers.
        let upper = s.uppercased()
        if upper == "2P" || upper == "3P" {
            return .word(upper)
        }

        let startsNumeric = ("0"..."9").contains(first) || first == "-" || first == "+" || first == "."
        if startsNumeric {
            if s.contains("<") || s.contains(",") {
                return .point(try parsePoint(s,
                                             relative: false,
                                             defaultUnit: defaultUnit,
                                             parameters: parameters,
                                             fail))
            }
            guard let n = parseNumber(s) else {
                if parameters != nil, looksLikeExpression(s) {
                    return .expression(s)
                }
                throw fail("\"\(s)\" is not a number; use a decimal point (1.5), and a unit as 1.5in or 25mm")
            }
            return .number(n.value, unit: n.unit)
        }
        if s.allSatisfy({ $0.isASCII && $0.isLetter }) {
            return .word(s)
        }
        let nameChars = s.allSatisfy { c in
            c.isASCII && (c.isLetter || c.isNumber || "_.+-*/^".contains(c))
        }
        if nameChars, first.isASCII, first.isLetter || first == "_" {
            return .expression(s)
        }
        // A point written with parameters: `width,height` or `width<45`.
        if parameters != nil, first.isASCII, first.isLetter || first == "_", s.contains(",") || s.contains("<") {
            return .point(try parsePoint(s,
                                         relative: false,
                                         defaultUnit: defaultUnit,
                                         parameters: parameters,
                                         fail))
        }
        throw fail("unrecognised token \"\(s)\"")
    }

    static func parseReference(_ s: String, _ fail: (String) -> CommandError) throws -> Reference {
        let body = s.dropFirst()
        let pieces = body.split(separator: ".", omittingEmptySubsequences: false)
        guard pieces.count <= 2, let idText = pieces.first, let id = CAD.ID(idText), id != 0 else {
            throw fail("a reference is #12 or #12.end (end, start, mid or center)")
        }
        if pieces.count == 1 {
            return Reference(id: id)
        }
        guard let part = Reference.Part(rawValue: pieces[1].lowercased()) else {
            throw fail("unknown reference part \"\(pieces[1])\"; use start, end, mid or center")
        }
        return Reference(id: id, part: part)
    }

    /// Text that is not a plain number but may be an expression: `2*width`, `-margin`, `5mm+2mm`.
    static func looksLikeExpression(_ s: String) -> Bool {
        s.dropFirst().contains { c in
            c.isASCII && (c.isLetter || c == "_" || "*/^+-".contains(c))
        }
    }

    private static func parsePoint(_ s: String,
                                   relative: Bool,
                                   defaultUnit: CAD.LengthUnit,
                                   parameters: CAD.GlobalParameters?,
                                   _ fail: (String) -> CommandError) throws -> PointInput {
        func evaluate(_ text: Substring, _ parameters: CAD.GlobalParameters) throws -> CAD.Quantity {
            do {
                return try parameters.evaluate(String(text))
            } catch let e as CAD.ExpressionError {
                throw fail(e.message)
            }
        }
        func millimetres(_ text: Substring, _ what: String) throws -> Double {
            if let n = parseNumber(String(text)) {
                return n.value * (n.unit ?? defaultUnit).millimetresPerUnit
            }
            guard let parameters else {
                throw fail("\"\(text)\" is not a number in the \(what)")
            }
            let q = try evaluate(text, parameters)
            switch q.kind {
            case .length: return q.value
            case .scalar: return q.value * defaultUnit.millimetresPerUnit
            case .angle: throw fail("\"\(text)\" is an angle, but the \(what) is a length")
            }
        }
        func degrees(_ text: Substring) throws -> Double {
            if let n = parseNumber(String(text)) {
                guard n.unit == nil else {
                    throw fail("\"\(text)\" is not an angle in degrees")
                }
                return n.value
            }
            guard let parameters else {
                throw fail("\"\(text)\" is not an angle in degrees")
            }
            let q = try evaluate(text, parameters)
            guard q.kind != .length else {
                throw fail("\"\(text)\" is a length, but the angle is in degrees")
            }
            return q.value
        }
        if s.contains("<") {
            let parts = s.split(separator: "<", omittingEmptySubsequences: false)
            guard parts.count == 2 else {
                throw fail("a polar point is distance<angle, for example @100<45")
            }
            let distance = try millimetres(parts[0], "distance")
            let angle = try degrees(parts[1])
            return .polar(distance: distance, degrees: angle, relative: relative)
        }
        let parts = s.split(separator: ",", omittingEmptySubsequences: false)
        guard parts.count == 2 else {
            throw fail(relative ? "a relative point is @x,y or @distance<angle"
                               : "a point is x,y, with a point as the decimal separator and no spaces")
        }
        let p = SIMD2(try millimetres(parts[0], "x coordinate"), try millimetres(parts[1], "y coordinate"))
        return relative ? .relative(p) : .absolute(p)
    }

    /// `12`, `-3.5`, `.5`, `1e3`, with an optional `mm` or `in` suffix.
    static func parseNumber(_ s: String) -> (value: Double, unit: CAD.LengthUnit?)? {
        var body = s
        var unit: CAD.LengthUnit? = nil
        let lower = s.lowercased()
        if lower.hasSuffix("mm") {
            unit = .millimetre
            body = String(s.dropLast(2))
        } else if lower.hasSuffix("in") {
            unit = .inch
            body = String(s.dropLast(2))
        }
        guard isPlainDecimal(body) else {
            return nil
        }
        var text = body
        if text.hasSuffix(".") {
            text += "0"
        }
        if text.hasPrefix(".") {
            text = "0" + text
        }
        if text.hasPrefix("-.") {
            text = "-0" + text.dropFirst()
        }
        if text.hasPrefix("+.") {
            text = "0" + text.dropFirst()
        }
        guard let v = Double(text), v.isFinite else {
            return nil
        }
        return (v, unit)
    }

    private static func isPlainDecimal(_ s: String) -> Bool {
        let u = Array(s.utf8)
        func digit(_ b: UInt8) -> Bool {
            b >= 48 && b <= 57
        }
        var i = 0
        if i < u.count, u[i] == 43 || u[i] == 45 {
            i += 1
        }
        var digits = 0
        while i < u.count, digit(u[i]) {
            i += 1
            digits += 1
        }
        if i < u.count, u[i] == 46 {
            i += 1
            while i < u.count, digit(u[i]) {
                i += 1
                digits += 1
            }
        }
        guard digits > 0 else {
            return false
        }
        if i < u.count, u[i] == 101 || u[i] == 69 {
            i += 1
            if i < u.count, u[i] == 43 || u[i] == 45 {
                i += 1
            }
            var exp = 0
            while i < u.count, digit(u[i]) {
                i += 1
                exp += 1
            }
            guard exp > 0 else {
                return false
            }
        }
        return i == u.count
    }
}
