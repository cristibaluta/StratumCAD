import CADModel

/// `LAYER` (`LA`): creates layers, sets the current one and changes their properties.
///
/// ```text
/// LAYER NEW walls holes         two new layers, with colour 7, continuous, default lineweight
/// LAYER MAKE walls              makes walls current, creating it when it does not exist
/// LAYER SET walls               makes walls current: new objects are drawn on it
/// LAYER RENAME walls outline
/// LAYER COLOR 1 walls holes     1 to 255, red ... white, or a true colour in quotes: "#FF8000"
/// LAYER LTYPE dashed walls      a linetype made with LINETYPE, or CONTINUOUS
/// LAYER LWEIGHT 0.35 walls      in mm, or DEFAULT
/// LAYER OFF walls               hidden: not drawn, picked, selected or snapped to (ON shows it again)
/// LAYER FREEZE walls            the same as OFF for drawing (THAW undoes it); the current layer cannot be frozen
/// LAYER LOCK walls              its objects cannot be changed or erased (UNLOCK undoes it)
/// LAYER DELETE walls            refused for layer 0, the current layer and a layer that objects are on
/// ```
///
/// Each command does one thing, and is one undo step. Names are not case sensitive; a name with spaces
/// goes in quotes (`"Outer walls"`). The actions that take several names change each of them, and a
/// failure on any one of them changes nothing.
struct LayerCommand: CADCommand {
    private enum Action: String, CaseIterable {
        case new = "NEW"
        case make = "MAKE"
        case set = "SET"
        case rename = "RENAME"
        case color = "COLOR"
        case ltype = "LTYPE"
        case lweight = "LWEIGHT"
        case on = "ON"
        case off = "OFF"
        case freeze = "FREEZE"
        case thaw = "THAW"
        case lock = "LOCK"
        case unlock = "UNLOCK"
        case delete = "DELETE"
    }

    var spec: CommandSpec {
        CommandSpec(
            name: "LAYER", aliases: ["LA"], summary: "Create layers, set the current layer and change layer properties",
            arguments: [
                .init(name: "action",
                      prompt: "Enter an option [New/Make/Set/Rename/Color/Ltype/LWeight/ON/OFF/Freeze/Thaw/LOck/Unlock/Delete]:",
                      kind: .keyword,
                      options: [
                        .init(keyword: "NEW", label: "New"),
                        .init(keyword: "MAKE", label: "Make"),
                        .init(keyword: "SET", label: "Set"),
                        .init(keyword: "RENAME", label: "Rename"),
                        .init(keyword: "COLOR", label: "Color"),
                        .init(keyword: "LTYPE", label: "Ltype"),
                        .init(keyword: "LWEIGHT", label: "LWeight"),
                        .init(keyword: "ON", label: "ON"),
                        .init(keyword: "OFF", label: "OFF"),
                        .init(keyword: "FREEZE", label: "Freeze"),
                        .init(keyword: "THAW", label: "Thaw"),
                        .init(keyword: "LOCK", label: "Lock"),
                        .init(keyword: "UNLOCK", label: "Unlock"),
                        .init(keyword: "DELETE", label: "Delete")
                      ]),
                .init(name: "value",
                      prompt: "New name, colour, linetype or lineweight (Rename, Color, Ltype and LWeight only):",
                      kind: .text,
                      isRequired: false),
                .init(name: "layer", prompt: "Layer name:", kind: .text, repeats: true)
            ])
    }

    func run(_ invocation: Invocation, in tx: inout CAD.Transaction) throws -> CommandOutput {
        var cursor = invocation.cursor()
        let actionToken = cursor.peek()?.token
        guard let word = cursor.takeWord(Action.allCases.map { $0.rawValue }),
              let action = Action(rawValue: word) else {
            if let actionToken {
                throw cursor.error("expected an option: NEW, MAKE, SET, RENAME, COLOR, LTYPE, LWEIGHT, ON, OFF, FREEZE, THAW, LOCK, UNLOCK or DELETE",
                                   at: actionToken)
            }
            throw cursor.error("LAYER needs an option, such as LAYER NEW walls or LAYER SET walls")
        }

        switch action {
        case .new: return try create(&cursor, in: &tx)
        case .make: return try make(&cursor, in: &tx)
        case .set: return try setCurrent(&cursor, in: &tx)
        case .rename: return try rename(&cursor, in: &tx)
        case .color:
            let color = try cursor.color("the layer colour", allowLogical: false)
            return try change(&cursor, in: &tx, what: color.text) { layer in
                layer.color = color
            }
        case .ltype:
            let (name, token) = try cursor.name("the linetype")
            let found = tx.document.tables.linetypeForLayer(named: name)
            guard found.found else {
                throw cursor.error("there is no linetype \"\(name)\"; make it with LINETYPE NEW, or use CONTINUOUS",
                                   at: token)
            }
            let linetype = found.id
            let label = linetype.flatMap { tx.document.tables.linetypes[$0]?.name } ?? "Continuous"
            return try change(&cursor, in: &tx, what: "linetype \(label)") { layer in
                layer.linetype = linetype
            }
        case .lweight:
            let weight = try cursor.lineweight("the lineweight", logical: "DEFAULT")
            let label = weight.map { "lineweight \(NumberText.format($0)) mm" } ?? "the default lineweight"
            return try change(&cursor, in: &tx, what: label) { layer in
                layer.lineweight = weight
            }
        case .on:
            return try change(&cursor, in: &tx, what: "on") { layer in
                layer.isHidden = false
            }
        case .off:
            return try change(&cursor, in: &tx, what: "off") { layer in
                layer.isHidden = true
            }
        case .freeze:
            return try change(&cursor, in: &tx, what: "frozen", refuseCurrent: "the current layer cannot be frozen; set another layer current first") { layer in
                layer.isFrozen = true
            }
        case .thaw:
            return try change(&cursor, in: &tx, what: "thawed") { layer in
                layer.isFrozen = false
            }
        case .lock:
            return try change(&cursor, in: &tx, what: "locked") { layer in
                layer.isLocked = true
            }
        case .unlock:
            return try change(&cursor, in: &tx, what: "unlocked") { layer in
                layer.isLocked = false
            }
        case .delete: return try delete(&cursor, in: &tx)
        }
    }

    // MARK: actions

    private func create(_ cursor: inout ArgumentCursor, in tx: inout CAD.Transaction) throws -> CommandOutput {
        guard !cursor.isAtEnd else {
            throw cursor.error("LAYER NEW needs a name, such as LAYER NEW walls")
        }
        var names: [String] = []
        while !cursor.isAtEnd {
            let (name, token) = try cursor.name("the layer name")
            if tx.document.tables.layerID(named: name) != nil {
                throw cursor.error("the layer \"\(name)\" already exists", at: token)
            }
            if names.contains(where: { $0.lowercased() == name.lowercased() }) {
                throw cursor.error("\"\(name)\" is listed twice", at: token)
            }
            names.append(name)
        }
        var created: [CAD.ID] = []
        for name in names {
            let id = tx.allocateID()
            try tx.apply(.addLayer(id: id, CAD.Layer(name: name)))
            created.append(id)
        }
        let list = names.map { "\"\($0)\"" }.joined(separator: ", ")
        return CommandOutput(messages: ["Created layer\(names.count == 1 ? "" : "s") \(list)"], createdIDs: created)
    }

    private func make(_ cursor: inout ArgumentCursor, in tx: inout CAD.Transaction) throws -> CommandOutput {
        let (name, token) = try cursor.name("the layer name")
        try cursor.expectEnd()
        if let id = tx.document.tables.layerID(named: name) {
            return try makeCurrent(id, token: token, cursor: cursor, in: &tx)
        }
        let id = tx.allocateID()
        try tx.apply(.addLayer(id: id, CAD.Layer(name: name)))
        try setHeaderCurrent(id, in: &tx)
        return CommandOutput(messages: ["Created layer \"\(name)\"; it is the current layer"], createdIDs: [id])
    }

    private func setCurrent(_ cursor: inout ArgumentCursor, in tx: inout CAD.Transaction) throws -> CommandOutput {
        let (id, token) = try existingLayer(&cursor, in: tx.document)
        try cursor.expectEnd()
        return try makeCurrent(id, token: token, cursor: cursor, in: &tx)
    }

    private func makeCurrent(_ id: CAD.ID,
                             token: CommandToken,
                             cursor: ArgumentCursor,
                             in tx: inout CAD.Transaction) throws -> CommandOutput {
        let layer = tx.document.tables.layers[id]!
        guard !layer.isFrozen else {
            throw cursor.error("the layer \"\(layer.name)\" is frozen; thaw it before making it current", at: token)
        }
        guard tx.document.currentLayerID != id else {
            return CommandOutput(messages: ["\"\(layer.name)\" is already the current layer"])
        }
        try setHeaderCurrent(id, in: &tx)
        var message = "The current layer is \"\(layer.name)\""
        if layer.isHidden {
            message += "; it is off, so new objects will not be seen until it is turned on"
        }
        return CommandOutput(messages: [message])
    }

    /// Layer 0 is written as no current layer, so a document that never changed it keeps the same file.
    private func setHeaderCurrent(_ id: CAD.ID, in tx: inout CAD.Transaction) throws {
        var header = tx.document.header
        header.currentLayer = id == tx.document.tables.layerZeroID ? nil : id
        try tx.apply(.setHeader(header))
    }

    private func rename(_ cursor: inout ArgumentCursor, in tx: inout CAD.Transaction) throws -> CommandOutput {
        let (id, token) = try existingLayer(&cursor, in: tx.document)
        let (newName, newToken) = try cursor.name("the new name")
        try cursor.expectEnd()
        let tables = tx.document.tables
        guard id != tables.layerZeroID else {
            throw cursor.error("layer 0 cannot be renamed", at: token)
        }
        if let other = tables.layerID(named: newName), other != id {
            throw cursor.error("the layer \"\(tables.layers[other]!.name)\" already exists", at: newToken)
        }
        var layer = tables.layers[id]!
        let oldName = layer.name
        guard oldName != newName else {
            return CommandOutput(messages: ["The layer is already called \"\(newName)\""])
        }
        layer.name = newName
        try tx.apply(.setLayer(id: id, layer))
        return CommandOutput(messages: ["Renamed layer \"\(oldName)\" to \"\(newName)\""])
    }

    /// Changes each named layer with `update`. `refuseCurrent` is the message when the current layer
    /// is named and may not be changed this way.
    private func change(_ cursor: inout ArgumentCursor,
                        in tx: inout CAD.Transaction,
                        what: String,
                        refuseCurrent: String? = nil,
                        update: (inout CAD.Layer) -> Void) throws -> CommandOutput {
        let ids = try layerList(&cursor, in: tx.document)
        if let refuseCurrent, let current = ids.first(where: { $0.id == tx.document.currentLayerID }) {
            throw cursor.error(refuseCurrent, at: current.token)
        }
        var changed: [String] = []
        for (id, _) in ids {
            var layer = tx.document.tables.layers[id]!
            update(&layer)
            guard layer != tx.document.tables.layers[id]! else {
                continue
            }
            try tx.apply(.setLayer(id: id, layer))
            changed.append(layer.name)
        }
        guard !changed.isEmpty else {
            let s = ids.count == 1 ? "The layer is" : "The layers are"
            return CommandOutput(messages: ["\(s) already \(what)"])
        }
        let list = changed.map { "\"\($0)\"" }.joined(separator: ", ")
        return CommandOutput(messages: ["Layer\(changed.count == 1 ? "" : "s") \(list): \(what)"])
    }

    private func delete(_ cursor: inout ArgumentCursor, in tx: inout CAD.Transaction) throws -> CommandOutput {
        let ids = try layerList(&cursor, in: tx.document)
        let document = tx.document
        for (id, token) in ids {
            let name = document.tables.layers[id]!.name
            if id == document.tables.layerZeroID {
                throw cursor.error("layer 0 cannot be deleted", at: token)
            }
            if id == document.currentLayerID {
                throw cursor.error("\"\(name)\" is the current layer; set another layer current first", at: token)
            }
            let users = document.modelSpace.entities.filter { $0.value.layer == id }.keys.sorted()
            if let first = users.first {
                let count = users.count == 1 ? "object #\(first) is" : "\(users.count) objects are (the first is #\(first))"
                throw cursor.error("\"\(name)\" cannot be deleted: \(count) on it", at: token)
            }
        }
        for (id, _) in ids {
            try tx.apply(.removeLayer(id: id))
        }
        let list = ids.map { "\"\(document.tables.layers[$0.id]!.name)\"" }.joined(separator: ", ")
        return CommandOutput(messages: ["Deleted layer\(ids.count == 1 ? "" : "s") \(list)"])
    }

    // MARK: reading names

    private func existingLayer(_ cursor: inout ArgumentCursor,
                               in document: CAD.Document) throws -> (id: CAD.ID, token: CommandToken) {
        let (name, token) = try cursor.name("the layer name")
        guard let id = document.tables.layerID(named: name) else {
            throw cursor.error("there is no layer \"\(name)\"", at: token)
        }
        return (id, token)
    }

    /// One or more existing layers, each once, in the order typed.
    private func layerList(_ cursor: inout ArgumentCursor,
                           in document: CAD.Document) throws -> [(id: CAD.ID, token: CommandToken)] {
        guard !cursor.isAtEnd else {
            throw cursor.error("missing the layer name")
        }
        var out: [(id: CAD.ID, token: CommandToken)] = []
        while !cursor.isAtEnd {
            let found = try existingLayer(&cursor, in: document)
            if !out.contains(where: { $0.id == found.id }) {
                out.append(found)
            }
        }
        return out
    }
}
