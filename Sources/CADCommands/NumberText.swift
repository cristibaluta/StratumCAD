import Foundation

/// Numbers in command messages: up to four decimals, a point as the separator, no trailing zeros.
enum NumberText {
    static func format(_ v: Double) -> String {
        var s = String(format: "%.4f", v)
        while s.hasSuffix("0") {
            s.removeLast()
        }
        if s.hasSuffix(".") {
            s.removeLast()
        }
        return (s == "-0" || s.isEmpty) ? "0" : s
    }
}
