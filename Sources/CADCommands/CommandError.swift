import CADModel

/// A problem with command text, pointing at the faulty token.
public struct CommandError: Error, Equatable, Sendable, CustomStringConvertible {
    public var message: String
    /// Character offsets into the command text. Empty when the problem is a missing argument at the end.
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

    /// The command text with a marker under the faulty token, for display.
    public func diagnostic(in input: String) -> String {
        guard let r = range else {
            return message
        }
        let pad = String(repeating: " ", count: r.lowerBound)
        let marks = String(repeating: "^", count: Swift.max(1, r.count))
        return input + "\n" + pad + marks + " " + message
    }
}

extension StringProtocol {
    var trimmed: String {
        var s = Substring(self)
        while let f = s.first, f.isWhitespace {
            s.removeFirst()
        }
        while let l = s.last, l.isWhitespace {
            s.removeLast()
        }
        return String(s)
    }
}

extension CAD.LengthUnit {
    /// Internal units are millimetres.
    public var millimetresPerUnit: Double {
        switch self {
        case .millimetre: return 1
        case .inch: return 25.4
        }
    }
}
