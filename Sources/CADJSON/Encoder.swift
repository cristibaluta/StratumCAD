import CADModel

/// Builds the ordered JSON tree for a document. Order is fixed: sections in a set order,
/// records sorted by ID, keys in a set order, unknown keys sorted last.
enum DocumentEncoder {
    typealias Member = JSONNode.Member

    /// Collects members in order and refuses to write the same key twice.
    struct Builder {
        var members: [Member] = []
        var keys = Set<String>()

        mutating func add(_ key: String, _ value: JSONNode) {
            guard keys.insert(key).inserted else {
                return
            }
            members.append(Member(key: key, value: value))
        }

        /// Appends preserved unknown keys (sorted), skipping any key already written.
        mutating func addExtras(_ extra: [String: JSONValue]?, _ context: String) throws {
            guard let extra else {
                return
            }
            for key in extra.keys.sorted() where !keys.contains(key) {
                add(key, try valueNode(extra[key]!, context + "." + key))
            }
        }

        var node: JSONNode {
            .object(members)
        }
    }

    // MARK: scalars

    static func formatDouble(_ d: Double, _ context: String) throws -> String {
        guard d.isFinite else {
            throw CAD.JSONError(.nonFiniteNumber, "\(context) is not a finite number")
        }
        if d == 0 {
            return d.sign == .minus ? "-0.0" : "0"
        }
        if d == d.rounded(), abs(d) < 1e15 {
            return String(Int64(d))
        }
        return "\(d)"                       // shortest text that reads back as the same Double
    }

    static func num(_ d: Double, _ context: String) throws -> JSONNode {
        .number(try formatDouble(d, context))
    }
    static func id(_ v: CAD.ID) -> JSONNode {
        .number(String(v))
    }
    static func ids(_ v: [CAD.ID]) -> JSONNode {
        .array(v.map { id($0) })
    }
    static func point(_ p: SIMD2<Double>, _ context: String) throws -> JSONNode {
        .array([try num(p.x, context + "[0]"), try num(p.y, context + "[1]")])
    }

    static func valueNode(_ v: JSONValue, _ context: String) throws -> JSONNode {
        switch v {
        case .null: return .null
        case .bool(let b): return .bool(b)
        case .number(let d): return try num(d, context)
        case .string(let s): return .string(s)
        case .array(let items):
            var out: [JSONNode] = []
            for (i, item) in items.enumerated() {
                out.append(try valueNode(item, context + "[\(i)]"))
            }
            return .array(out)
        case .object(let dict):
            var out: [Member] = []
            for key in dict.keys.sorted() {
                out.append(Member(key: key, value: try valueNode(dict[key]!, context + "." + key)))
            }
            return .object(out)
        }
    }

    static func hex2(_ v: UInt8) -> String {
        let h = String(v, radix: 16, uppercase: true)
        return h.count == 1 ? "0" + h : h
    }

    static func colorNode(_ c: CAD.Color) -> JSONNode {
        switch c {
        case .byLayer: return .string("byLayer")
        case .byBlock: return .string("byBlock")
        case .index(let i): return .number(String(i))
        case let .trueColor(r, g, b): return .string("#" + hex2(r) + hex2(g) + hex2(b))
        }
    }

    // MARK: document

    static func encode(_ doc: CAD.Document) throws -> JSONNode {
        var root = Builder()
        root.add("format", .string("StratumCAD"))
        root.add("schemaVersion", .number(String(doc.header.schemaVersion)))
        root.add("units", .string(doc.header.units.rawValue))

        var tol = Builder()
        tol.add("join", try num(doc.header.tolerances.join, "tolerances.join"))
        tol.add("curve", try num(doc.header.tolerances.curve, "tolerances.curve"))
        tol.add("angle", try num(doc.header.tolerances.angle, "tolerances.angle"))
        try tol.addExtras(doc.unknown.sections["tolerances"], "tolerances")
        root.add("tolerances", tol.node)

        root.add("libraryVersion", .string(doc.header.libraryVersion))
        if let app = doc.header.appVersion {
            root.add("appVersion", .string(app))
        }
        if let current = doc.header.currentLayer {
            root.add("currentLayer", id(current))
        }
        if let current = doc.header.currentTextStyle {
            root.add("currentTextStyle", id(current))
        }

        var tables = Builder()
        tables.add("layers", .array(try doc.tables.layers.keys.sorted().map { key in
            try layerNode(key, doc.tables.layers[key]!, doc.unknown)
        }))
        tables.add("linetypes", .array(try doc.tables.linetypes.keys.sorted().map { key in
            try linetypeNode(key, doc.tables.linetypes[key]!, doc.unknown)
        }))
        if !doc.tables.textStyles.isEmpty {
            tables.add("textStyles", .array(try doc.tables.textStyles.keys.sorted().map { key in
                try textStyleNode(key, doc.tables.textStyles[key]!, doc.unknown)
            }))
        }
        try tables.addExtras(doc.unknown.sections["tables"], "tables")
        root.add("tables", tables.node)

        root.add("parameters", .array(try doc.parameters.all.map { try parameterNode($0, doc.unknown) }))

        var space = Builder()
        space.add("nextID", id(doc.ids.nextID))
        let ms = doc.modelSpace
        space.add("points", .array(try ms.points.keys.sorted().map { key in
            try pointNode(key, ms.points[key]!, doc.unknown)
        }))
        space.add("entities", .array(try ms.entities.keys.sorted().map { key in
            try entityNode(key, ms.entities[key]!, doc.unknown)
        }))
        space.add("paths", .array(try ms.paths.keys.sorted().map { key in
            try pathNode(key, ms.paths[key]!, doc.unknown)
        }))
        space.add("constraints", .array(try constraintNodes(doc)))
        try space.addExtras(doc.unknown.sections["modelSpace"], "modelSpace")
        root.add("modelSpace", space.node)

        var ext: [Member] = []
        for name in doc.extensions.keys.sorted() {
            ext.append(Member(key: name, value: try valueNode(.object(doc.extensions[name]!), "extensions." + name)))
        }
        root.add("extensions", .object(ext))

        try root.addExtras(doc.unknown.sections["root"], "")
        return root.node
    }

    // MARK: records

    static func layerNode(_ key: CAD.ID, _ l: CAD.Layer, _ unknown: CAD.UnknownData) throws -> JSONNode {
        var b = Builder()
        b.add("id", id(key))
        b.add("name", .string(l.name))
        b.add("color", colorNode(l.color))
        if let lt = l.linetype {
            b.add("linetype", id(lt))
        }
        if let w = l.lineweight {
            b.add("lineweight", try num(w, "layer #\(key) lineweight"))
        }
        b.add("hidden", .bool(l.isHidden))
        b.add("frozen", .bool(l.isFrozen))
        b.add("locked", .bool(l.isLocked))
        try b.addExtras(unknown.records["layers/\(key)"], "layer #\(key)")
        return b.node
    }

    static func linetypeNode(_ key: CAD.ID, _ l: CAD.Linetype, _ unknown: CAD.UnknownData) throws -> JSONNode {
        var b = Builder()
        b.add("id", id(key))
        b.add("name", .string(l.name))
        b.add("pattern", .array(try l.pattern.enumerated().map { try num($1, "linetype #\(key) pattern[\($0)]") }))
        if !l.details.isEmpty {
            b.add("details", .string(l.details))
        }
        try b.addExtras(unknown.records["linetypes/\(key)"], "linetype #\(key)")
        return b.node
    }

    static func textStyleNode(_ key: CAD.ID, _ t: CAD.TextStyle, _ unknown: CAD.UnknownData) throws -> JSONNode {
        let ctx = "text style #\(key)"
        var b = Builder()
        b.add("id", id(key))
        b.add("name", .string(t.name))
        b.add("font", .string(t.font))
        b.add("height", try num(t.height, ctx + " height"))
        b.add("widthFactor", try num(t.widthFactor, ctx + " widthFactor"))
        b.add("oblique", try num(t.obliqueAngle, ctx + " oblique"))
        try b.addExtras(unknown.records["textStyles/\(key)"], ctx)
        return b.node
    }

    static func parameterNode(_ p: CAD.Parameter, _ unknown: CAD.UnknownData) throws -> JSONNode {
        var b = Builder()
        b.add("name", .string(p.name))
        b.add("unit", .string(p.unit.rawValue))
        b.add("expression", .string(p.expression))
        try b.addExtras(unknown.records["parameters/" + p.name.lowercased()], "parameter " + p.name)
        return b.node
    }

    static func pointNode(_ key: CAD.ID, _ p: CAD.Point, _ unknown: CAD.UnknownData) throws -> JSONNode {
        var b = Builder()
        b.add("id", id(key))
        b.add("p", try point(p.position, "point #\(key)"))
        try b.addExtras(unknown.records["points/\(key)"], "point #\(key)")
        return b.node
    }

    static func pathNode(_ key: CAD.ID, _ p: CAD.Path, _ unknown: CAD.UnknownData) throws -> JSONNode {
        var b = Builder()
        b.add("id", id(key))
        b.add("segments", ids(p.segments))
        b.add("closed", .bool(p.isClosed))
        try b.addExtras(unknown.records["paths/\(key)"], "path #\(key)")
        return b.node
    }

    static func entityNode(_ key: CAD.ID, _ e: CAD.Entity, _ unknown: CAD.UnknownData) throws -> JSONNode {
        let ctx = "entity #\(key)"
        var b = Builder()
        b.add("id", id(key))
        var rawData: [String: JSONValue]? = nil
        switch e.curve {
        case .point(let p):
            b.add("type", .string("point"))
            b.add("point", id(p))
        case let .line(s, en):
            b.add("type", .string("line"))
            b.add("start", id(s))
            b.add("end", id(en))
        case let .circle(c, r):
            b.add("type", .string("circle"))
            b.add("center", id(c))
            b.add("radius", try num(r, ctx + " radius"))
        case let .arc(c, s, en, ccw):
            b.add("type", .string("arc"))
            b.add("center", id(c))
            b.add("start", id(s))
            b.add("end", id(en))
            b.add("ccw", .bool(ccw))
        case let .spline(fit, isClosed):
            b.add("type", .string("spline"))
            b.add("fit", ids(fit))
            b.add("closed", .bool(isClosed))
        case .text(let t):
            b.add("type", .string(t.isMultiline ? "mtext" : "text"))
            b.add("position", id(t.position))
            b.add("content", .string(t.content))
            b.add("height", try num(t.height, ctx + " height"))
            b.add("rotation", try num(t.rotation, ctx + " rotation"))
            b.add("justify", .string(t.justification.rawValue))
            if let style = t.style {
                b.add("style", id(style))
            }
            if t.isMultiline {
                b.add("width", try num(t.boxWidth, ctx + " width"))
                if t.lineSpacing != 1 {
                    b.add("lineSpacing", try num(t.lineSpacing, ctx + " lineSpacing"))
                }
            }
        case .raw(let r):
            b.add("type", .string(r.type))
            rawData = r.data
        }
        b.add("layer", id(e.layer))
        if e.color != .byLayer {
            b.add("color", colorNode(e.color))
        }
        if let lt = e.linetype {
            b.add("linetype", id(lt))
        }
        if let w = e.lineweight {
            b.add("lineweight", try num(w, ctx + " lineweight"))
        }
        if !e.isVisible {
            b.add("visible", .bool(false))
        }
        if e.isConstruction {
            b.add("construction", .bool(true))
        }
        if !e.xdata.isEmpty {
            b.add("xdata", try valueNode(.object(e.xdata), ctx + ".xdata"))
        }
        try b.addExtras(rawData, ctx)
        try b.addExtras(unknown.records["entities/\(key)"], ctx)
        return b.node
    }

    /// Known constraints and preserved raw ones, merged in ID order.
    static func constraintNodes(_ doc: CAD.Document) throws -> [JSONNode] {
        var items: [(CAD.ID, JSONNode)] = []
        for key in doc.modelSpace.constraints.keys.sorted() {
            let c = doc.modelSpace.constraints[key]!
            let ctx = "constraint #\(key)"
            var b = Builder()
            b.add("id", id(key))
            b.add("type", .string(c.kind.rawValue))
            b.add("refs", ids(c.refs))
            if let d = c.dimension {
                b.add("value", try num(d.value, ctx + " value"))
                if let x = d.expression {
                    b.add("expression", .string(x))
                }
                b.add("driving", .bool(d.isDriving))
                b.add("label", try point(d.labelPosition, ctx + " label"))
            }
            try b.addExtras(doc.unknown.records["constraints/\(key)"], ctx)
            items.append((key, b.node))
        }
        for (name, value) in doc.unknown.rawRecords where name.hasPrefix("constraints/") {
            guard let key = CAD.ID(name.dropFirst("constraints/".count)) else {
                continue
            }
            items.append((key, try valueNode(value, name)))
        }
        return items.sorted { $0.0 < $1.0 }.map { $0.1 }
    }
}
