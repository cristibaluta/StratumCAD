import CADModel

/// Reading the values of layer and object properties from command text (phase 8): names of layers and
/// linetypes, colours and lineweights.
extension ArgumentCursor {
    /// Characters a layer or linetype name may not contain (as in AutoCAD).
    static let forbiddenNameCharacters: Set<Character> = ["<", ">", "/", "\\", "\"", ":", ";", "?", "*", "|", ",", "=", "`"]

    /// A name: a word (`walls`), a name with digits or underscores (`layer_2`, `0`), or any text in
    /// quotes (`"Outer walls"`). Points, references and expressions in parentheses are refused.
    mutating func name(_ what: String) throws -> (name: String, token: CommandToken) {
        guard let a = take() else {
            throw error("missing \(what)")
        }
        let name: String
        switch a.value {
        case .word(let w):
            name = w
        case .text(let s):
            name = s
        case .number:
            name = a.token.text
        case .expression:
            guard !a.token.text.hasPrefix("(") else {
                throw error("\(what) with spaces goes in quotes, such as \"Outer walls\"", at: a.token)
            }
            name = a.token.text
        case .point, .reference:
            throw error("expected \(what), found \"\(a.token.text)\"", at: a.token)
        }
        guard !name.allSatisfy({ $0.isWhitespace }) else {
            throw error("\(what) must not be empty", at: a.token)
        }
        if let bad = name.first(where: { Self.forbiddenNameCharacters.contains($0) }) {
            throw error("\(what) must not contain \"\(bad)\"", at: a.token)
        }
        guard name.trimmed == name else {
            throw error("\(what) must not start or end with a space", at: a.token)
        }
        return (name, a.token)
    }

    /// A colour: an index from 1 to 255, a name (red, yellow, green, cyan, blue, magenta, white),
    /// a true colour in quotes (`"#FF8000"`) and, when `allowLogical` is true, BYLAYER or BYBLOCK.
    mutating func color(_ what: String, allowLogical: Bool) throws -> CAD.Color {
        guard let a = take() else {
            throw error("missing \(what)")
        }
        let logical = allowLogical ? ", BYLAYER, BYBLOCK" : ""
        let hint = "\(what) is 1 to 255, red, yellow, green, cyan, blue, magenta, white\(logical) or a true colour in quotes such as \"#FF8000\""
        switch a.value {
        case .number(let v, let unit):
            guard unit == nil, v == v.rounded(), (1...255).contains(v) else {
                throw error(hint, at: a.token)
            }
            return .index(Int(v))
        case .word(let w):
            switch w.uppercased() {
            case "BYLAYER" where allowLogical: return .byLayer
            case "BYBLOCK" where allowLogical: return .byBlock
            case "RED": return .index(1)
            case "YELLOW": return .index(2)
            case "GREEN": return .index(3)
            case "CYAN": return .index(4)
            case "BLUE": return .index(5)
            case "MAGENTA": return .index(6)
            case "WHITE": return .index(7)
            default: throw error(hint, at: a.token)
            }
        case .text(let s):
            let digits = Array(s.utf8)
            if digits.count == 7, digits[0] == UInt8(ascii: "#"),
               let r = UInt8(String(s.dropFirst().prefix(2)), radix: 16),
               let g = UInt8(String(s.dropFirst(3).prefix(2)), radix: 16),
               let b = UInt8(String(s.dropFirst(5).prefix(2)), radix: 16) {
                return .trueColor(red: r, green: g, blue: b)
            }
            throw error(hint, at: a.token)
        case .reference:
            throw error("a true colour goes in quotes, such as \"#FF8000\"; #12 names an object", at: a.token)
        default:
            throw error(hint, at: a.token)
        }
    }

    /// A lineweight in millimetres (zero or more), or nil for the word in `logical` (BYLAYER on an object,
    /// DEFAULT on a layer).
    mutating func lineweight(_ what: String, logical: String) throws -> Double? {
        if takeWord([logical]) != nil {
            return nil
        }
        let token = peek()?.token
        let value = try millimetres(what)
        guard value.isFinite, value >= 0, value <= 10 else {
            throw error("\(what) is from 0 to 10 mm, or \(logical)", at: token)
        }
        return value
    }
}

extension CAD.Color {
    /// `colour 1`, `colour #FF8000`, `colour ByLayer`: for messages.
    var text: String {
        switch self {
        case .byLayer: return "colour ByLayer"
        case .byBlock: return "colour ByBlock"
        case .index(let i): return "colour \(i)"
        case let .trueColor(r, g, b):
            let hex = [r, g, b].map { v -> String in
                let h = String(v, radix: 16, uppercase: true)
                return h.count == 1 ? "0" + h : h
            }
            return "colour #" + hex.joined()
        }
    }
}

extension CAD.Tables {
    /// The ID of the linetype a command names, or nil for CONTINUOUS when no linetype of that name exists
    /// (a layer with no linetype is continuous).
    func linetypeForLayer(named name: String) -> (found: Bool, id: CAD.ID?) {
        if let id = linetypeID(named: name) {
            return (true, id)
        }
        if name.uppercased() == "CONTINUOUS" {
            return (true, nil)
        }
        return (false, nil)
    }
}
