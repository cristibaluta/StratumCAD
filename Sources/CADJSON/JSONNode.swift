import CADModel

/// A parsed JSON tree that keeps object member order and the exact text of numbers
/// (so whole numbers such as 64-bit IDs never pass through `Double`).
enum JSONNode: Equatable {
    struct Member: Equatable {
        var key: String
        var value: JSONNode
    }

    case null
    case bool(Bool)
    case number(String)
    case string(String)
    case array([JSONNode])
    case object([Member])

    var isScalar: Bool {
        switch self {
        case .array, .object: return false
        default: return true
        }
    }
}

// MARK: - Parser

struct JSONParser {
    private let bytes: [UInt8]
    private var pos = 0
    private var depth = 0
    private static let maxDepth = 256

    static func parse(_ text: String) throws -> JSONNode {
        var p = JSONParser(bytes: Array(text.utf8))
        if p.bytes.starts(with: [0xEF, 0xBB, 0xBF]) {
            p.pos = 3
        } // byte order mark
        p.skipWhitespace()
        let value = try p.parseValue()
        p.skipWhitespace()
        guard p.pos == p.bytes.count else {
            throw p.error("unexpected content after the end of the document")
        }
        return value
    }

    private init(bytes: [UInt8]) {
        self.bytes = bytes
    }

    private func error(_ message: String) -> CAD.JSONError {
        var line = 1, column = 1
        for b in bytes.prefix(pos) {
            if b == 0x0A {
                line += 1
                column = 1
            } else {
                column += 1
            }
        }
        return CAD.JSONError(.syntax, "\(message) (line \(line), column \(column))")
    }

    private mutating func skipWhitespace() {
        while pos < bytes.count, [0x20, 0x09, 0x0A, 0x0D].contains(bytes[pos]) {
            pos += 1
        }
    }

    private mutating func parseValue() throws -> JSONNode {
        guard pos < bytes.count else {
            throw error("unexpected end of file")
        }
        switch bytes[pos] {
        case UInt8(ascii: "{"): return try parseObject()
        case UInt8(ascii: "["): return try parseArray()
        case UInt8(ascii: "\""): return .string(try parseString())
        case UInt8(ascii: "t"):
            try expect("true")
            return .bool(true)
        case UInt8(ascii: "f"):
            try expect("false")
            return .bool(false)
        case UInt8(ascii: "n"):
            try expect("null")
            return .null
        case UInt8(ascii: "-"), UInt8(ascii: "0")...UInt8(ascii: "9"): return try parseNumber()
        default: throw error("unexpected character")
        }
    }

    private mutating func expect(_ word: String) throws {
        let w = Array(word.utf8)
        guard pos + w.count <= bytes.count, Array(bytes[pos..<pos + w.count]) == w else {
            throw error("invalid literal")
        }
        pos += w.count
    }

    private mutating func parseObject() throws -> JSONNode {
        depth += 1
        guard depth <= Self.maxDepth else {
            throw error("nesting is too deep")
        }
        defer {
            depth -= 1
        }
        pos += 1                                                    // {
        var members: [JSONNode.Member] = []
        var keys = Set<String>()
        skipWhitespace()
        if pos < bytes.count, bytes[pos] == UInt8(ascii: "}") {
            pos += 1
            return .object(members)
        }
        while true {
            skipWhitespace()
            guard pos < bytes.count, bytes[pos] == UInt8(ascii: "\"") else {
                throw error("expected a key")
            }
            let key = try parseString()
            guard keys.insert(key).inserted else {
                throw error("duplicate key \"\(key)\"")
            }
            skipWhitespace()
            guard pos < bytes.count, bytes[pos] == UInt8(ascii: ":") else {
                throw error("expected ':'")
            }
            pos += 1
            skipWhitespace()
            members.append(JSONNode.Member(key: key, value: try parseValue()))
            skipWhitespace()
            guard pos < bytes.count else {
                throw error("unexpected end of file")
            }
            if bytes[pos] == UInt8(ascii: ",") {
                pos += 1
                continue
            }
            if bytes[pos] == UInt8(ascii: "}") {
                pos += 1
                return .object(members)
            }
            throw error("expected ',' or '}'")
        }
    }

    private mutating func parseArray() throws -> JSONNode {
        depth += 1
        guard depth <= Self.maxDepth else {
            throw error("nesting is too deep")
        }
        defer {
            depth -= 1
        }
        pos += 1                                                    // [
        var items: [JSONNode] = []
        skipWhitespace()
        if pos < bytes.count, bytes[pos] == UInt8(ascii: "]") {
            pos += 1
            return .array(items)
        }
        while true {
            skipWhitespace()
            items.append(try parseValue())
            skipWhitespace()
            guard pos < bytes.count else {
                throw error("unexpected end of file")
            }
            if bytes[pos] == UInt8(ascii: ",") {
                pos += 1
                continue
            }
            if bytes[pos] == UInt8(ascii: "]") {
                pos += 1
                return .array(items)
            }
            throw error("expected ',' or ']'")
        }
    }

    private mutating func parseNumber() throws -> JSONNode {
        let start = pos
        func isDigit(_ b: UInt8) -> Bool {
            b >= UInt8(ascii: "0") && b <= UInt8(ascii: "9")
        }
        if bytes[pos] == UInt8(ascii: "-") {
            pos += 1
        }
        guard pos < bytes.count, isDigit(bytes[pos]) else {
            throw error("invalid number")
        }
        if bytes[pos] == UInt8(ascii: "0") {
            pos += 1
        } else {
            while pos < bytes.count, isDigit(bytes[pos]) {
                pos += 1
            }
        }
        if pos < bytes.count, bytes[pos] == UInt8(ascii: ".") {
            pos += 1
            guard pos < bytes.count, isDigit(bytes[pos]) else {
                throw error("invalid number")
            }
            while pos < bytes.count, isDigit(bytes[pos]) {
                pos += 1
            }
        }
        if pos < bytes.count, bytes[pos] == UInt8(ascii: "e") || bytes[pos] == UInt8(ascii: "E") {
            pos += 1
            if pos < bytes.count, bytes[pos] == UInt8(ascii: "+") || bytes[pos] == UInt8(ascii: "-") {
                pos += 1
            }
            guard pos < bytes.count, isDigit(bytes[pos]) else {
                throw error("invalid number")
            }
            while pos < bytes.count, isDigit(bytes[pos]) {
                pos += 1
            }
        }
        return .number(String(decoding: bytes[start..<pos], as: UTF8.self))
    }

    private mutating func parseHex4() throws -> UInt32 {
        guard pos + 4 <= bytes.count else {
            throw error("invalid \\u escape")
        }
        var v: UInt32 = 0
        for _ in 0..<4 {
            let b = bytes[pos]
            let d: UInt32
            switch b {
            case UInt8(ascii: "0")...UInt8(ascii: "9"): d = UInt32(b - UInt8(ascii: "0"))
            case UInt8(ascii: "a")...UInt8(ascii: "f"): d = UInt32(b - UInt8(ascii: "a")) + 10
            case UInt8(ascii: "A")...UInt8(ascii: "F"): d = UInt32(b - UInt8(ascii: "A")) + 10
            default: throw error("invalid \\u escape")
            }
            v = v * 16 + d
            pos += 1
        }
        return v
    }

    private mutating func parseString() throws -> String {
        pos += 1                                                    // opening quote
        var out: [UInt8] = []
        while true {
            guard pos < bytes.count else {
                throw error("unterminated string")
            }
            let b = bytes[pos]
            if b == UInt8(ascii: "\"") {
                pos += 1
                break
            }
            if b < 0x20 {
                throw error("control character in string")
            }
            if b != UInt8(ascii: "\\") {
                out.append(b)
                pos += 1
                continue
            }
            pos += 1
            guard pos < bytes.count else {
                throw error("unterminated string")
            }
            let e = bytes[pos]
            pos += 1
            switch e {
            case UInt8(ascii: "\""): out.append(0x22)
            case UInt8(ascii: "\\"): out.append(0x5C)
            case UInt8(ascii: "/"): out.append(0x2F)
            case UInt8(ascii: "b"): out.append(0x08)
            case UInt8(ascii: "f"): out.append(0x0C)
            case UInt8(ascii: "n"): out.append(0x0A)
            case UInt8(ascii: "r"): out.append(0x0D)
            case UInt8(ascii: "t"): out.append(0x09)
            case UInt8(ascii: "u"):
                var cp = try parseHex4()
                if (0xD800...0xDBFF).contains(cp) {
                    guard pos + 1 < bytes.count, bytes[pos] == UInt8(ascii: "\\"), bytes[pos + 1] == UInt8(ascii: "u") else {
                        throw error("unpaired surrogate in string")
                    }
                    pos += 2
                    let low = try parseHex4()
                    guard (0xDC00...0xDFFF).contains(low) else {
                        throw error("unpaired surrogate in string")
                    }
                    cp = 0x10000 + ((cp - 0xD800) << 10) + (low - 0xDC00)
                } else if (0xDC00...0xDFFF).contains(cp) {
                    throw error("unpaired surrogate in string")
                }
                guard let scalar = Unicode.Scalar(cp) else {
                    throw error("invalid character in string")
                }
                out.append(contentsOf: Array(String(Character(scalar)).utf8))
            default:
                throw error("invalid escape in string")
            }
        }
        return String(decoding: out, as: UTF8.self)
    }
}

// MARK: - Writer

/// Writes a tree in a fixed layout: two-space indent, members in the order given,
/// and short records on one line so diffs stay small.
enum JSONWriter {
    static func write(_ node: JSONNode) -> String {
        var out = ""
        block(node, indent: 0, into: &out, forceBlock: true)
        out += "\n"
        return out
    }

    private static let maxInlineLength = 100

    private static func scalarText(_ n: JSONNode) -> String? {
        switch n {
        case .null: return "null"
        case .bool(let b): return b ? "true" : "false"
        case .number(let s): return s
        case .string(let s): return quoted(s)
        default: return nil
        }
    }

    /// One-line form, when the node is simple and short enough.
    private static func inline(_ n: JSONNode) -> String? {
        if let s = scalarText(n) {
            return s
        }
        let text: String
        switch n {
        case .array(let items):
            var parts: [String] = []
            for i in items {
                guard let s = scalarText(i) else {
                    return nil
                }
                parts.append(s)
            }
            text = "[" + parts.joined(separator: ", ") + "]"
        case .object(let members):
            if members.isEmpty {
                return "{}"
            }
            var parts: [String] = []
            for m in members {
                guard let s = inline(m.value), m.value.isScalar || isScalarArray(m.value) else {
                    return nil
                }
                parts.append(quoted(m.key) + ": " + s)
            }
            text = "{ " + parts.joined(separator: ", ") + " }"
        default:
            return nil
        }
        return text.count <= maxInlineLength ? text : nil
    }

    private static func isScalarArray(_ n: JSONNode) -> Bool {
        if case .array(let items) = n {
            return items.allSatisfy { $0.isScalar }
        }
        return false
    }

    private static func block(_ node: JSONNode, indent: Int, into out: inout String, forceBlock: Bool = false) {
        if indent > 0 || !forceBlock, let s = inline(node) {
            out += s
            return
        }
        let pad = String(repeating: "  ", count: indent + 1)
        let closePad = String(repeating: "  ", count: indent)
        switch node {
        case .array(let items):
            out += "[\n"
            for (i, item) in items.enumerated() {
                out += pad
                block(item, indent: indent + 1, into: &out)
                out += i < items.count - 1 ? ",\n" : "\n"
            }
            out += closePad + "]"
        case .object(let members):
            out += "{\n"
            for (i, m) in members.enumerated() {
                out += pad + quoted(m.key) + ": "
                block(m.value, indent: indent + 1, into: &out)
                out += i < members.count - 1 ? ",\n" : "\n"
            }
            out += closePad + "}"
        default:
            out += scalarText(node) ?? ""
        }
    }

    static func quoted(_ s: String) -> String {
        var out = "\""
        for u in s.unicodeScalars {
            switch u {
            case "\"": out += "\\\""
            case "\\": out += "\\\\"
            case "\n": out += "\\n"
            case "\r": out += "\\r"
            case "\t": out += "\\t"
            default:
                if u.value < 0x20 {
                    let hex = String(u.value, radix: 16)
                    out += "\\u" + String(repeating: "0", count: 4 - hex.count) + hex
                } else {
                    out.unicodeScalars.append(u)
                }
            }
        }
        return out + "\""
    }
}
