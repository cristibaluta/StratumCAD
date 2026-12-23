import CADModel

// MARK: - Reading helpers

/// Reads the members of one JSON object, remembering which keys were used so the rest can be preserved.
struct ObjectReader {
    private(set) var members: [JSONNode.Member]
    let path: String
    private var used = Set<String>()

    init(_ node: JSONNode, path: String) throws {
        guard case .object(let m) = node else {
            throw CAD.JSONError(.wrongType, "expected an object", path: path)
        }
        members = m
        self.path = path
    }

    func child(_ key: String) -> String {
        path.isEmpty ? key : path + "." + key
    }

    mutating func take(_ key: String) -> JSONNode? {
        guard let m = members.first(where: { $0.key == key }) else {
            return nil
        }
        used.insert(key)
        return m.value
    }

    mutating func required<T>(_ key: String, _ parse: (JSONNode, String) throws -> T) throws -> T {
        guard let n = take(key) else {
            throw CAD.JSONError(.missingField, "missing \"\(key)\"", path: path)
        }
        return try parse(n, child(key))
    }

    mutating func optional<T>(_ key: String, _ parse: (JSONNode, String) throws -> T) throws -> T? {
        guard let n = take(key) else {
            return nil
        }
        return try parse(n, child(key))
    }

    /// An optional list member; a missing key reads as an empty list.
    mutating func array(_ key: String) throws -> [JSONNode] {
        let found: [JSONNode]? = try optional(key, readArray)
        return found ?? []
    }

    /// Keys nobody asked for, as values to keep.
    func remaining() throws -> [String: JSONValue] {
        var out: [String: JSONValue] = [:]
        for m in members where !used.contains(m.key) {
            out[m.key] = try toValue(m.value, child(m.key))
        }
        return out
    }
}

func wrongType(_ expected: String, _ path: String) -> CAD.JSONError {
    CAD.JSONError(.wrongType, "expected \(expected)", path: path)
}

func readID(_ n: JSONNode, _ path: String) throws -> CAD.ID {
    guard case .number(let s) = n, let v = CAD.ID(s) else {
        throw wrongType("a whole number", path)
    }
    return v
}

func readInt(_ n: JSONNode, _ path: String) throws -> Int {
    guard case .number(let s) = n, let v = Int(s) else {
        throw wrongType("a whole number", path)
    }
    return v
}

func readDouble(_ n: JSONNode, _ path: String) throws -> Double {
    guard case .number(let s) = n, let v = Double(s), v.isFinite else {
        throw wrongType("a number", path)
    }
    return v
}

func readBool(_ n: JSONNode, _ path: String) throws -> Bool {
    guard case .bool(let b) = n else {
        throw wrongType("true or false", path)
    }
    return b
}

func readString(_ n: JSONNode, _ path: String) throws -> String {
    guard case .string(let s) = n else {
        throw wrongType("a string", path)
    }
    return s
}

func readArray(_ n: JSONNode, _ path: String) throws -> [JSONNode] {
    guard case .array(let a) = n else {
        throw wrongType("a list", path)
    }
    return a
}

func readIDList(_ n: JSONNode, _ path: String) throws -> [CAD.ID] {
    try readArray(n, path).enumerated().map { try readID($1, path + "[\($0)]") }
}

func readPoint(_ n: JSONNode, _ path: String) throws -> SIMD2<Double> {
    let a = try readArray(n, path)
    guard a.count == 2 else {
        throw wrongType("a pair [x, y]", path)
    }
    return SIMD2(try readDouble(a[0], path + "[0]"), try readDouble(a[1], path + "[1]"))
}

func toValue(_ n: JSONNode, _ path: String) throws -> JSONValue {
    switch n {
    case .null: return .null
    case .bool(let b): return .bool(b)
    case .number(let s):
        guard let d = Double(s), d.isFinite else {
            throw wrongType("a finite number", path)
        }
        return .number(d)
    case .string(let s): return .string(s)
    case .array(let items):
        return .array(try items.enumerated().map { try toValue($1, path + "[\($0)]") })
    case .object(let members):
        var dict: [String: JSONValue] = [:]
        for m in members {
            dict[m.key] = try toValue(m.value, path + "." + m.key)
        }
        return .object(dict)
    }
}

func readValueObject(_ n: JSONNode, _ path: String) throws -> [String: JSONValue] {
    guard case .object = n else {
        throw wrongType("an object", path)
    }
    guard case .object(let dict) = try toValue(n, path) else {
        throw wrongType("an object", path)
    }
    return dict
}

func readColor(_ n: JSONNode, _ path: String) throws -> CAD.Color {
    switch n {
    case .number(let s):
        guard let i = Int(s), (1...255).contains(i) else {
            throw CAD.JSONError(.invalidValue, "colour index must be a whole number from 1 to 255", path: path)
        }
        return .index(i)
    case .string(let s):
        if s == "byLayer" {
            return .byLayer
        }
        if s == "byBlock" {
            return .byBlock
        }
        let digits = Array(s.utf8)
        if digits.count == 7, digits[0] == UInt8(ascii: "#"),
           let r = UInt8(String(s.dropFirst().prefix(2)), radix: 16),
           let g = UInt8(String(s.dropFirst(3).prefix(2)), radix: 16),
           let b = UInt8(String(s.dropFirst(5).prefix(2)), radix: 16) {
            return .trueColor(red: r, green: g, blue: b)
        }
        throw CAD.JSONError(.invalidValue,
                            "colour must be \"byLayer\", \"byBlock\", an index or \"#RRGGBB\"",
                            path: path)
    default:
        throw wrongType("a colour", path)
    }
}

// MARK: - Schema versions

enum Migrations {
    /// Steps that bring a file from schema N to N+1. None exist yet because version 1 is the first schema;
    /// add `1: { root in ... }` here when version 2 appears.
    static let steps: [Int: (JSONNode) throws -> JSONNode] = [:]

    static func migrate(_ root: JSONNode, from version: Int) throws -> JSONNode {
        var node = root
        var v = version
        while v < CAD.currentSchemaVersion {
            guard let step = steps[v] else {
                throw CAD.JSONError(.unsupportedSchema, "no migration from schema version \(v)", fileSchemaVersion: version)
            }
            node = try step(node)
            v += 1
        }
        return node
    }
}

// MARK: - Document

enum DocumentDecoder {
    static func decode(_ text: String) throws -> CAD.Document {
        var tree = try JSONParser.parse(text)
        guard case .object(let top) = tree else {
            throw CAD.JSONError(.notStratumCAD, "the file is not a StratumCAD document")
        }
        guard case .string("StratumCAD")? = top.first(where: { $0.key == "format" })?.value else {
            throw CAD.JSONError(.notStratumCAD, "the file is not a StratumCAD document (missing \"format\": \"StratumCAD\")")
        }

        // The version is checked before anything else is read.
        guard let versionNode = top.first(where: { $0.key == "schemaVersion" })?.value,
              case .number(let vs) = versionNode, let version = Int(vs) else {
            throw CAD.JSONError(.missingField, "missing or invalid \"schemaVersion\"", path: "schemaVersion")
        }
        if version > CAD.currentSchemaVersion {
            throw CAD.JSONError(
                .newerSchema,
                "this file uses schema version \(version), but this version of StratumCAD reads up to \(CAD.currentSchemaVersion). Open it with a newer version; nothing was loaded.",
                path: "schemaVersion", fileSchemaVersion: version)
        }
        if version < 1 {
            throw CAD.JSONError(.unsupportedSchema,
                                "schema version \(version) is not supported",
                                path: "schemaVersion",
                                fileSchemaVersion: version)
        }
        if version < CAD.currentSchemaVersion {
            tree = try Migrations.migrate(tree, from: version)
        }

        var root = try ObjectReader(tree, path: "")
        _ = root.take("format")
        _ = root.take("schemaVersion")
        var unknown = CAD.UnknownData()
        var maxID: CAD.ID = 0

        // header
        let unitsText: String = try root.required("units", readString)
        guard let units = CAD.LengthUnit(rawValue: unitsText) else {
            throw CAD.JSONError(.invalidValue, "units must be \"mm\" or \"in\"", path: "units")
        }
        var tolerances = CAD.Tolerances.standard
        if var t = try root.optional("tolerances", { try ObjectReader($0, path: $1) }) {
            let join: Double = try t.optional("join", readDouble) ?? tolerances.join
            let curve: Double = try t.optional("curve", readDouble) ?? tolerances.curve
            let angle: Double = try t.optional("angle", readDouble) ?? tolerances.angle
            guard join > 0, curve > 0, angle > 0 else {
                throw CAD.JSONError(.invalidValue, "tolerances must be positive", path: "tolerances")
            }
            tolerances = CAD.Tolerances(join: join, curve: curve, angle: angle)
            let extra = try t.remaining()
            if !extra.isEmpty {
                unknown.sections["tolerances"] = extra
            }
        }
        let libraryVersion: String = try root.optional("libraryVersion", readString) ?? "unknown"
        let appVersion: String? = try root.optional("appVersion", readString)
        let currentLayer: CAD.ID? = try root.optional("currentLayer", readID)
        let currentTextStyle: CAD.ID? = try root.optional("currentTextStyle", readID)
        let header = CAD.Header(schemaVersion: version,
                                units: units,
                                tolerances: tolerances,
                                appVersion: appVersion,
                                libraryVersion: libraryVersion,
                                currentLayer: currentLayer,
                                currentTextStyle: currentTextStyle)

        // tables
        var layers: [CAD.ID: CAD.Layer] = [:]
        var linetypes: [CAD.ID: CAD.Linetype] = [:]
        var tables = try root.required("tables") { try ObjectReader($0, path: $1) }
        for (i, node) in try tables.array("layers").enumerated() {
            var o = try ObjectReader(node, path: "tables.layers[\(i)]")
            let id: CAD.ID = try o.required("id", readID)
            maxID = Swift.max(maxID, id)
            guard layers[id] == nil else {
                throw CAD.JSONError(.invalidValue, "duplicate ID \(id)", path: o.path)
            }
            let name: String = try o.required("name", readString)
            let color: CAD.Color = try o.optional("color", readColor) ?? .index(7)
            let linetype: CAD.ID? = try o.optional("linetype", readID)
            let lineweight: Double? = try o.optional("lineweight", readDouble)
            let hidden: Bool = try o.optional("hidden", readBool) ?? false
            let frozen: Bool = try o.optional("frozen", readBool) ?? false
            let locked: Bool = try o.optional("locked", readBool) ?? false
            layers[id] = CAD.Layer(name: name,
                                   color: color,
                                   linetype: linetype,
                                   lineweight: lineweight,
                                   isHidden: hidden,
                                   isFrozen: frozen,
                                   isLocked: locked)
            let extra = try o.remaining()
            if !extra.isEmpty {
                unknown.records["layers/\(id)"] = extra
            }
        }
        for (i, node) in try tables.array("linetypes").enumerated() {
            var o = try ObjectReader(node, path: "tables.linetypes[\(i)]")
            let id: CAD.ID = try o.required("id", readID)
            maxID = Swift.max(maxID, id)
            guard linetypes[id] == nil else {
                throw CAD.JSONError(.invalidValue, "duplicate ID \(id)", path: o.path)
            }
            let name: String = try o.required("name", readString)
            let pattern: [Double] = try o.array("pattern").enumerated().map {
                try readDouble($1, o.child("pattern") + "[\($0)]")
            }
            let details: String = try o.optional("details", readString) ?? ""
            linetypes[id] = CAD.Linetype(name: name, pattern: pattern, details: details)
            let extra = try o.remaining()
            if !extra.isEmpty {
                unknown.records["linetypes/\(id)"] = extra
            }
        }
        var textStyles: [CAD.ID: CAD.TextStyle] = [:]
        for (i, node) in try tables.array("textStyles").enumerated() {
            var o = try ObjectReader(node, path: "tables.textStyles[\(i)]")
            let id: CAD.ID = try o.required("id", readID)
            maxID = Swift.max(maxID, id)
            guard textStyles[id] == nil, layers[id] == nil, linetypes[id] == nil else {
                throw CAD.JSONError(.invalidValue, "duplicate ID \(id)", path: o.path)
            }
            let name: String = try o.required("name", readString)
            textStyles[id] = CAD.TextStyle(name: name,
                                           font: try o.optional("font", readString) ?? CAD.StrokeFont.simplex.name,
                                           height: try o.optional("height", readDouble) ?? 0,
                                           widthFactor: try o.optional("widthFactor", readDouble) ?? 1,
                                           obliqueAngle: try o.optional("oblique", readDouble) ?? 0)
            let extra = try o.remaining()
            if !extra.isEmpty {
                unknown.records["textStyles/\(id)"] = extra
            }
        }
        let tablesExtra = try tables.remaining()
        if !tablesExtra.isEmpty {
            unknown.sections["tables"] = tablesExtra
        }
        guard let zero = layers.first(where: { $0.value.name == "0" })?.key else {
            throw CAD.JSONError(.invalidDocument, "layer 0 is missing", path: "tables.layers")
        }

        // parameters
        var parameterList: [CAD.Parameter] = []
        for (i, node) in try root.array("parameters").enumerated() {
            var o = try ObjectReader(node, path: "parameters[\(i)]")
            let name: String = try o.required("name", readString)
            let unitText: String = try o.optional("unit", readString) ?? CAD.ParameterUnit.millimetre.rawValue
            guard let unit = CAD.ParameterUnit(rawValue: unitText) else {
                throw CAD.JSONError(.invalidValue, "unknown unit \"\(unitText)\"", path: o.child("unit"))
            }
            let expression: String = try o.required("expression", readString)
            parameterList.append(CAD.Parameter(name: name, unit: unit, expression: expression))
            let extra = try o.remaining()
            if !extra.isEmpty {
                unknown.records["parameters/" + name.lowercased()] = extra
            }
        }

        // model space
        var points: [CAD.ID: CAD.Point] = [:]
        var entities: [CAD.ID: CAD.Entity] = [:]
        var paths: [CAD.ID: CAD.Path] = [:]
        var constraints: [CAD.ID: CAD.Constraint] = [:]
        var space = try root.required("modelSpace") { try ObjectReader($0, path: $1) }
        let fileNextID: CAD.ID = try space.required("nextID", readID)

        for (i, node) in try space.array("points").enumerated() {
            var o = try ObjectReader(node, path: "modelSpace.points[\(i)]")
            let id: CAD.ID = try o.required("id", readID)
            maxID = Swift.max(maxID, id)
            guard points[id] == nil else {
                throw CAD.JSONError(.invalidValue, "duplicate ID \(id)", path: o.path)
            }
            points[id] = CAD.Point(try o.required("p", readPoint))
            let extra = try o.remaining()
            if !extra.isEmpty {
                unknown.records["points/\(id)"] = extra
            }
        }

        for (i, node) in try space.array("entities").enumerated() {
            var o = try ObjectReader(node, path: "modelSpace.entities[\(i)]")
            let id: CAD.ID = try o.required("id", readID)
            maxID = Swift.max(maxID, id)
            guard entities[id] == nil else {
                throw CAD.JSONError(.invalidValue, "duplicate ID \(id)", path: o.path)
            }
            let type: String = try o.required("type", readString)
            var isRaw = false
            let curve: CAD.Curve
            switch type {
            case "point":
                curve = .point(try o.required("point", readID))
            case "line":
                curve = .line(start: try o.required("start", readID), end: try o.required("end", readID))
            case "circle":
                curve = .circle(center: try o.required("center", readID), radius: try o.required("radius", readDouble))
            case "arc":
                curve = .arc(center: try o.required("center", readID),
                             start: try o.required("start", readID),
                             end: try o.required("end", readID),
                             ccw: try o.required("ccw", readBool))
            case "spline" where o.members.contains(where: { $0.key == "fit" }):
                // A spline record from another program has no "fit" list: it falls through to a raw record.
                curve = .spline(fit: try o.required("fit", readIDList),
                                isClosed: try o.optional("closed", readBool) ?? false)
            case "text" where o.members.contains(where: { $0.key == "position" }),
                 "mtext" where o.members.contains(where: { $0.key == "position" }):
                // Text from another program, without our "position", falls through to a raw record.
                let multiline = type == "mtext"
                let justifyText: String? = try o.optional("justify", readString)
                var justification: CAD.TextJustification? = nil
                if let justifyText {
                    guard let j = CAD.TextJustification(rawValue: justifyText) else {
                        throw CAD.JSONError(.invalidValue,
                                            "justify must be one of TL, TC, TR, ML, MC, MR, BL, BC, BR",
                                            path: o.child("justify"))
                    }
                    justification = j
                }
                curve = .text(CAD.Text(position: try o.required("position", readID),
                                       content: try o.required("content", readString),
                                       height: try o.required("height", readDouble),
                                       rotation: try o.optional("rotation", readDouble) ?? 0,
                                       style: try o.optional("style", readID),
                                       justification: justification,
                                       isMultiline: multiline,
                                       boxWidth: multiline ? (try o.optional("width", readDouble) ?? 0) : 0,
                                       lineSpacing: multiline ? (try o.optional("lineSpacing", readDouble) ?? 1) : 1))
            default:
                isRaw = true
                curve = .raw(CAD.RawRecord(type: type))      // data is filled in below, after the common keys
            }
            let layer: CAD.ID = try o.required("layer", readID)
            let color: CAD.Color = try o.optional("color", readColor) ?? .byLayer
            let linetype: CAD.ID? = try o.optional("linetype", readID)
            let lineweight: Double? = try o.optional("lineweight", readDouble)
            let visible: Bool = try o.optional("visible", readBool) ?? true
            let construction: Bool = try o.optional("construction", readBool) ?? false
            let xdata: [String: JSONValue] = try o.optional("xdata", readValueObject) ?? [:]
            var finalCurve = curve
            let extra = try o.remaining()
            if isRaw {
                finalCurve = .raw(CAD.RawRecord(type: type, data: extra))
            } else if !extra.isEmpty {
                unknown.records["entities/\(id)"] = extra
            }
            entities[id] = CAD.Entity(curve: finalCurve,
                                      layer: layer,
                                      color: color,
                                      linetype: linetype,
                                      lineweight: lineweight,
                                      isVisible: visible,
                                      isConstruction: construction,
                                      xdata: xdata)
        }

        for (i, node) in try space.array("paths").enumerated() {
            var o = try ObjectReader(node, path: "modelSpace.paths[\(i)]")
            let id: CAD.ID = try o.required("id", readID)
            maxID = Swift.max(maxID, id)
            guard paths[id] == nil else {
                throw CAD.JSONError(.invalidValue, "duplicate ID \(id)", path: o.path)
            }
            let segments: [CAD.ID] = try o.required("segments", readIDList)
            let closed: Bool = try o.required("closed", readBool)
            paths[id] = CAD.Path(segments: segments, isClosed: closed)
            let extra = try o.remaining()
            if !extra.isEmpty {
                unknown.records["paths/\(id)"] = extra
            }
        }

        for (i, node) in try space.array("constraints").enumerated() {
            var o = try ObjectReader(node, path: "modelSpace.constraints[\(i)]")
            let id: CAD.ID = try o.required("id", readID)
            maxID = Swift.max(maxID, id)
            guard constraints[id] == nil, unknown.rawRecords["constraints/\(id)"] == nil else {
                throw CAD.JSONError(.invalidValue, "duplicate ID \(id)", path: o.path)
            }
            let type: String = try o.required("type", readString)
            guard let kind = CAD.Constraint.Kind(rawValue: type) else {
                // A constraint type this version does not know: keep the whole record untouched.
                unknown.rawRecords["constraints/\(id)"] = try toValue(node, o.path)
                continue
            }
            let refs: [CAD.ID] = try o.required("refs", readIDList)
            var dimension: CAD.Constraint.Dimension? = nil
            if kind.isDimension {
                let value: Double = try o.required("value", readDouble)
                let expression: String? = try o.optional("expression", readString)
                let driving: Bool = try o.optional("driving", readBool) ?? true
                let label: SIMD2<Double> = try o.optional("label", readPoint) ?? .zero
                dimension = CAD.Constraint.Dimension(value: value,
                                                     expression: expression,
                                                     isDriving: driving,
                                                     labelPosition: label)
            }
            constraints[id] = CAD.Constraint(kind, refs: refs, dimension: dimension)
            let extra = try o.remaining()
            if !extra.isEmpty {
                unknown.records["constraints/\(id)"] = extra
            }
        }
        let spaceExtra = try space.remaining()
        if !spaceExtra.isEmpty {
            unknown.sections["modelSpace"] = spaceExtra
        }

        // extensions
        var extensions: [String: [String: JSONValue]] = [:]
        if let node = root.take("extensions") {
            guard case .object(let members) = node else {
                throw wrongType("an object", "extensions")
            }
            for m in members {
                extensions[m.key] = try readValueObject(m.value, "extensions." + m.key)
            }
        }

        let rootExtra = try root.remaining()
        if !rootExtra.isEmpty {
            unknown.sections["root"] = rootExtra
        }

        let parameters: CAD.ParameterTable
        do {
            parameters = try CAD.ParameterTable(parameterList)
        } catch let e as CAD.ModelError {
            throw CAD.JSONError(.invalidDocument, e.description, path: "parameters")
        }

        let document = CAD.Document(
            header: header,
            tables: CAD.Tables(layerZeroID: zero, layers: layers, linetypes: linetypes, textStyles: textStyles),
            parameters: parameters,
            modelSpace: CAD.ModelSpace(points: points, entities: entities, paths: paths, constraints: constraints),
            extensions: extensions,
            nextID: Swift.max(fileNextID, maxID + 1),
            unknown: unknown)

        if let problem = document.validate().first {
            throw CAD.JSONError(.invalidDocument, problem.description)
        }
        return document
    }
}
