import CADModel

/// `CHPROP`: changes the layer, colour, linetype and lineweight of objects.
///
/// ```text
/// CHPROP #4 #6 LAYER walls              moves two objects to the layer walls
/// CHPROP #4 COLOR 1 LWEIGHT 0.5         red, half a millimetre wide
/// CHPROP #4 C "#FF8000" LT dashed       a true colour in quotes, and a linetype
/// CHPROP #4 #6 C BYLAYER LT BYLAYER LW BYLAYER   back to the properties of the layer
/// ```
///
/// The objects come first, as leading `#12` references (a polyline or slot is taken whole when any one
/// of its segments is named, as in ERASE). Then come one or more properties, each a keyword and its value:
/// `LAYER` (`LA`) and a layer name; `COLOR` (`C`) and 1 to 255, a colour name, `"#RRGGBB"`, BYLAYER or
/// BYBLOCK; `LTYPE` (`LT`) and a linetype name or BYLAYER; `LWEIGHT` (`LW`) and a width in mm or BYLAYER.
/// Each property may be given once.
///
/// Objects on a locked layer are refused; objects may be moved onto a locked, hidden or frozen layer.
/// Only the objects whose properties really change are changed. One command is one undo step.
struct ChpropCommand: CADCommand {
    var spec: CommandSpec {
        CommandSpec(
            name: "CHPROP", summary: "Change the layer, colour, linetype and lineweight of objects",
            arguments: [
                .init(name: "object", prompt: "Select objects:", kind: .reference, repeats: true),
                .init(name: "property",
                      prompt: "Enter property to change [LAyer/Color/LType/LWeight]:",
                      kind: .keyword,
                      repeats: true,
                      options: [
                        .init(keyword: "LA", label: "LAyer"),
                        .init(keyword: "C", label: "Color"),
                        .init(keyword: "LT", label: "LType"),
                        .init(keyword: "LW", label: "LWeight")
                      ])
            ])
    }

    private enum Property: Hashable {
        case layer, color, linetype, lineweight
    }

    func run(_ invocation: Invocation, in tx: inout CAD.Transaction) throws -> CommandOutput {
        let document = tx.document
        var cursor = invocation.cursor()
        let count = ObjectSet.leadingCount(in: cursor, reserving: 0)
        guard count > 0 else {
            throw cursor.error("CHPROP starts with the objects, such as CHPROP #12 LAYER walls", at: cursor.peek()?.token)
        }
        let objects = try ObjectSet.read(count: count, from: &cursor, command: "CHPROP", document: document)
        try objects.rejectLocked(in: document)

        var layer: CAD.ID?
        var color: CAD.Color?
        var linetype: CAD.ID??
        var lineweight: Double??
        var seen = Set<Property>()
        var parts: [String] = []

        guard !cursor.isAtEnd else {
            throw cursor.error("CHPROP needs a property to change: LAYER, COLOR, LTYPE or LWEIGHT")
        }
        while !cursor.isAtEnd {
            let token = cursor.peek()?.token
            guard let word = cursor.takeWord(["LAYER", "LA", "COLOR", "C", "LTYPE", "LT", "LWEIGHT", "LW"]) else {
                throw cursor.error("expected a property: LAYER, COLOR, LTYPE or LWEIGHT", at: token)
            }
            let property: Property
            switch word {
            case "LAYER", "LA": property = .layer
            case "COLOR", "C": property = .color
            case "LTYPE", "LT": property = .linetype
            default: property = .lineweight
            }
            guard seen.insert(property).inserted else {
                throw cursor.error("\(word) is given twice", at: token)
            }
            switch property {
            case .layer:
                let (name, nameToken) = try cursor.name("the layer name")
                guard let id = document.tables.layerID(named: name) else {
                    throw cursor.error("there is no layer \"\(name)\"; make it with LAYER NEW \(name)", at: nameToken)
                }
                layer = id
                parts.append("layer \"\(document.tables.layers[id]!.name)\"")
            case .color:
                let c = try cursor.color("the colour", allowLogical: true)
                color = c
                parts.append(c.text)
            case .linetype:
                if cursor.takeWord(["BYLAYER"]) != nil {
                    linetype = .some(nil)
                    parts.append("linetype ByLayer")
                } else {
                    let (name, nameToken) = try cursor.name("the linetype")
                    guard let id = document.tables.linetypeID(named: name) else {
                        throw cursor.error("there is no linetype \"\(name)\"; make it with LINETYPE NEW, or use BYLAYER",
                                           at: nameToken)
                    }
                    linetype = .some(id)
                    parts.append("linetype \(document.tables.linetypes[id]!.name)")
                }
            case .lineweight:
                let w = try cursor.lineweight("the lineweight", logical: "BYLAYER")
                lineweight = .some(w)
                parts.append(w.map { "lineweight \(NumberText.format($0)) mm" } ?? "lineweight ByLayer")
            }
        }

        var changed = 0
        for id in objects.entities.sorted() {
            guard var entity = document.modelSpace.entities[id] else {
                continue
            }
            let old = entity
            if let layer {
                entity.layer = layer
            }
            if let color {
                entity.color = color
            }
            if let linetype {
                entity.linetype = linetype
            }
            if let lineweight {
                entity.lineweight = lineweight
            }
            guard entity != old else {
                continue
            }
            try tx.apply(.setEntity(id: id, entity))
            changed += 1
        }

        let what = parts.joined(separator: ", ")
        guard changed > 0 else {
            return CommandOutput(messages: ["Nothing to change: the objects already have \(what)"])
        }
        return CommandOutput(messages: ["Changed \(changed) object\(changed == 1 ? "" : "s"): \(what)"])
    }
}
