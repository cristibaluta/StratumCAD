import CADGeometry

extension CAD {
    /// Colour of an entity or layer: by layer, by block, an AutoCAD index (1...255) or true colour.
    public enum Color: Sendable, Hashable, Codable {
        case byLayer
        case byBlock
        case index(Int)
        case trueColor(red: UInt8, green: UInt8, blue: UInt8)

        func validate() throws {
            if case let .index(i) = self, !(1...255).contains(i) {
                throw ModelError(.invalidValue, "colour index \(i) is outside 1...255")
            }
        }
    }

    public struct Linetype: Sendable, Equatable {
        public var name: String
        /// Dash pattern in mm: positive = dash, negative = gap (DXF convention). Empty = continuous.
        public var pattern: [Double]
        public var details: String

        public init(name: String, pattern: [Double] = [], details: String = "") {
            self.name = name
            self.pattern = pattern
            self.details = details
        }
    }

    public struct Layer: Sendable, Equatable {
        public var name: String
        public var color: Color
        /// Linetype table ID; nil means continuous.
        public var linetype: ID?
        public var lineweight: Double?
        public var isHidden: Bool
        public var isFrozen: Bool
        public var isLocked: Bool

        public init(name: String,
                    color: Color = .index(7),
                    linetype: ID? = nil,
                    lineweight: Double? = nil,
                    isHidden: Bool = false,
                    isFrozen: Bool = false,
                    isLocked: Bool = false) {
            self.name = name
            self.color = color
            self.linetype = linetype
            self.lineweight = lineweight
            self.isHidden = isHidden
            self.isFrozen = isFrozen
            self.isLocked = isLocked
        }
    }

    /// Layers, linetypes and text styles (dimension styles and blocks follow in later phases).
    /// Layer `0` always exists and cannot be removed. The standard text style is built in and not stored.
    public struct Tables: Sendable, Equatable {
        public let layerZeroID: ID
        public internal(set) var layers: [ID: Layer]
        public internal(set) var linetypes: [ID: Linetype]
        public internal(set) var textStyles: [ID: TextStyle]

        /// Assembles tables from loaded records (used by file readers); `Document.validate()` checks them.
        public init(layerZeroID: ID,
                    layers: [ID: Layer],
                    linetypes: [ID: Linetype],
                    textStyles: [ID: TextStyle] = [:]) {
            self.layerZeroID = layerZeroID
            self.layers = layers
            self.linetypes = linetypes
            self.textStyles = textStyles
        }

        init(layerZeroID: ID) {
            self.layerZeroID = layerZeroID
            self.layers = [layerZeroID: Layer(name: "0")]
            self.linetypes = [:]
            self.textStyles = [:]
        }

        public func textStyleID(named name: String) -> ID? {
            let key = name.lowercased()
            return textStyles.first { $0.value.name.lowercased() == key }?.key
        }

        /// Checks a text style that would be stored under `id`: its values, a unique name, and not the name of the
        /// built-in standard style.
        func checkTextStyle(_ style: TextStyle, id: ID) throws {
            try Self.checkName(style.name)
            guard style.name.lowercased() != TextStyle.standard.name.lowercased() else {
                throw ModelError(.duplicateName, "\"\(TextStyle.standard.name)\" is the built-in text style", object: id)
            }
            if let other = textStyleID(named: style.name), other != id {
                throw ModelError(.duplicateName, "text style \"\(style.name)\" already exists", object: id)
            }
            try style.validate()
        }

        mutating func addTextStyle(id: ID, _ style: TextStyle) throws {
            try checkTextStyle(style, id: id)
            textStyles[id] = style
        }

        mutating func setTextStyle(id: ID, _ style: TextStyle) throws {
            guard textStyles[id] != nil else {
                throw ModelError(.danglingReference, "text style #\(id) does not exist", object: id)
            }
            try checkTextStyle(style, id: id)
            textStyles[id] = style
        }

        mutating func removeTextStyle(id: ID) throws {
            guard textStyles[id] != nil else {
                throw ModelError(.danglingReference, "text style #\(id) does not exist", object: id)
            }
            textStyles[id] = nil
        }

        public func layerID(named name: String) -> ID? {
            let key = name.lowercased()
            return layers.first { $0.value.name.lowercased() == key }?.key
        }

        public func linetypeID(named name: String) -> ID? {
            let key = name.lowercased()
            return linetypes.first { $0.value.name.lowercased() == key }?.key
        }

        mutating func addLinetype(id: ID, _ linetype: Linetype) throws {
            try Self.checkName(linetype.name)
            guard linetypeID(named: linetype.name) == nil else {
                throw ModelError(.duplicateName, "linetype \"\(linetype.name)\" already exists")
            }
            guard linetype.pattern.allSatisfy({ $0.isFinite }) else {
                throw ModelError(.invalidValue, "linetype \"\(linetype.name)\" has a non-finite pattern value")
            }
            linetypes[id] = linetype
        }

        mutating func addLayer(id: ID, _ layer: Layer) throws {
            try Self.checkName(layer.name)
            guard layerID(named: layer.name) == nil else {
                throw ModelError(.duplicateName, "layer \"\(layer.name)\" already exists")
            }
            try checkLayerProperties(layer)
            layers[id] = layer
        }

        func checkLayerProperties(_ layer: Layer) throws {
            try layer.color.validate()
            if let lt = layer.linetype, linetypes[lt] == nil {
                throw ModelError(.unknownLinetype, "linetype #\(lt) does not exist")
            }
            if let w = layer.lineweight, !(w.isFinite && w >= 0) {
                throw ModelError(.invalidValue, "lineweight \(w) must be zero or positive")
            }
        }

        /// Replaces a layer's properties. Names stay unique, and layer 0 keeps its name.
        mutating func setLayer(id: ID, _ layer: Layer) throws {
            guard layers[id] != nil else {
                throw ModelError(.unknownLayer, "layer #\(id) does not exist", object: id)
            }
            try Self.checkName(layer.name)
            if let other = layerID(named: layer.name), other != id {
                throw ModelError(.duplicateName, "layer \"\(layer.name)\" already exists", object: id)
            }
            if id == layerZeroID && layer.name != "0" {
                throw ModelError(.invalidName, "layer 0 cannot be renamed", object: id)
            }
            try checkLayerProperties(layer)
            layers[id] = layer
        }

        mutating func removeLinetype(id: ID) throws {
            guard linetypes[id] != nil else {
                throw ModelError(.unknownLinetype, "linetype #\(id) does not exist", object: id)
            }
            linetypes[id] = nil
        }

        mutating func removeLayer(id: ID) throws {
            guard id != layerZeroID else {
                throw ModelError(.cannotRemoveLayerZero, "layer 0 cannot be removed", object: id)
            }
            guard layers[id] != nil else {
                throw ModelError(.unknownLayer, "layer #\(id) does not exist", object: id)
            }
            layers[id] = nil
        }

        private static func checkName(_ name: String) throws {
            if name.allSatisfy({ $0.isWhitespace }) {
                throw ModelError(.invalidName, "name must not be empty")
            }
        }
    }
}
