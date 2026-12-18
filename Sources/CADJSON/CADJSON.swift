import Foundation
import CADModel

extension CAD {
    /// Reading and writing the native file. The text is deterministic: the same document always gives the
    /// same file, and `Double` values read back bit for bit.
    public enum JSON {
        public static func encode(_ document: Document) throws -> String {
            JSONWriter.write(try DocumentEncoder.encode(document))
        }

        public static func encodeData(_ document: Document) throws -> Data {
            Data(try encode(document).utf8)
        }

        /// Files from a newer schema are refused with `JSONError.Code.newerSchema`; older ones are migrated.
        /// Unknown fields and records are kept in `Document.unknown` and written back.
        public static func decode(_ text: String) throws -> Document {
            try DocumentDecoder.decode(text)
        }

        public static func decode(_ data: Data) throws -> Document {
            try decode(String(decoding: data, as: UTF8.self))
        }

        /// Save, load, save again: throws when the second file differs from the first.
        /// Meant for the round-trip check on every reference document (step 2.6).
        public static func verifyRoundTrip(_ document: Document) throws {
            let first = try encode(document)
            let second = try encode(try decode(first))
            guard first != second else {
                return
            }
            let a = first.split(separator: "\n", omittingEmptySubsequences: false)
            let b = second.split(separator: "\n", omittingEmptySubsequences: false)
            var line = 0
            while line < a.count, line < b.count, a[line] == b[line] {
                line += 1
            }
            throw JSONError(.invalidDocument, "round trip changed the file at line \(line + 1)")
        }
    }
}
