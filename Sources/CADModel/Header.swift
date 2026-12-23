import CADGeometry

extension CAD {
    /// Schema version written by this library.
    public static let currentSchemaVersion = 1

    public enum LengthUnit: String, Sendable, Codable, CaseIterable {
        case millimetre = "mm"
        case inch = "in"

        /// Internal units are millimetres.
        public var millimetresPerUnit: Double {
            switch self {
            case .millimetre: return 1
            case .inch: return 25.4
            }
        }
    }

    public struct Header: Sendable, Equatable {
        public var schemaVersion: Int
        public var units: LengthUnit
        public var tolerances: Tolerances
        public var appVersion: String?
        public var libraryVersion: String
        /// The layer new objects are drawn on (AutoCAD's CLAYER). Nil means layer `0`.
        public var currentLayer: ID?
        /// The text style new text uses (AutoCAD's TEXTSTYLE). Nil means the built-in standard style.
        public var currentTextStyle: ID?

        public init(schemaVersion: Int = CAD.currentSchemaVersion,
                    units: LengthUnit = .millimetre,
                    tolerances: Tolerances = .standard,
                    appVersion: String? = nil,
                    libraryVersion: String = "0.1.0",
                    currentLayer: ID? = nil,
                    currentTextStyle: ID? = nil) {
            self.schemaVersion = schemaVersion
            self.units = units
            self.tolerances = tolerances
            self.appVersion = appVersion
            self.libraryVersion = libraryVersion
            self.currentLayer = currentLayer
            self.currentTextStyle = currentTextStyle
        }
    }
}
