import CADModel

extension CAD {
    /// Why a file could not be read or written.
    public struct JSONError: Error, Equatable, Sendable, CustomStringConvertible {
        public enum Code: String, Sendable {
            case syntax
            case notStratumCAD
            /// The file was saved by a newer version of the library; it is refused, not half-read.
            case newerSchema
            case unsupportedSchema
            case missingField
            case wrongType
            case invalidValue
            case invalidDocument
            case nonFiniteNumber
        }

        public var code: Code
        public var message: String
        /// Where in the file, e.g. `modelSpace.entities[2].start`.
        public var path: String?
        /// For `newerSchema` and `unsupportedSchema`: the version found in the file.
        public var fileSchemaVersion: Int?

        public init(_ code: Code, _ message: String, path: String? = nil, fileSchemaVersion: Int? = nil) {
            self.code = code
            self.message = message
            self.path = path
            self.fileSchemaVersion = fileSchemaVersion
        }

        public var description: String {
            if let path, !path.isEmpty {
                return "\(path): \(message)"
            }
            return message
        }
    }
}
