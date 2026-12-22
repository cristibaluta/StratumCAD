import CADModel

/// `LINETYPE` (`LT`): adds and removes linetypes, so layers and objects can use them.
///
/// ```text
/// LINETYPE NEW dashed 10 -5            a dash of 10 and a gap of 5
/// LT NEW center 30 -5 5 -5             a long dash, a gap, a short dash, a gap
/// LT NEW dots 0 -3                     0 is a dot
/// LINETYPE DELETE dashed               refused while a layer or an object uses it
/// ```
///
/// The pattern repeats along the curve: a positive length is a dash, a negative one a gap and 0 a dot
/// (the DXF convention). Lengths take the drawing unit, or a unit (`0.25in`), and are kept in mm. A layer
/// with no linetype is continuous, so there is no need to make one called CONTINUOUS. Each command is one
/// undo step.
struct LinetypeCommand: CADCommand {
    var spec: CommandSpec {
        CommandSpec(
            name: "LINETYPE", aliases: ["LT"], summary: "Add or remove a linetype",
            arguments: [
                .init(name: "action",
                      prompt: "Enter an option [New/Delete]:",
                      kind: .keyword,
                      options: [.init(keyword: "NEW", label: "New"), .init(keyword: "DELETE", label: "Delete")]),
                .init(name: "name", prompt: "Linetype name:", kind: .text),
                .init(name: "pattern",
                      prompt: "Dash, gap and dot lengths (positive dash, negative gap, 0 dot):",
                      kind: .length,
                      isRequired: false,
                      repeats: true)
            ])
    }

    func run(_ invocation: Invocation, in tx: inout CAD.Transaction) throws -> CommandOutput {
        var cursor = invocation.cursor()
        let actionToken = cursor.peek()?.token
        guard let action = cursor.takeWord(["NEW", "DELETE"]) else {
            if let actionToken {
                throw cursor.error("expected NEW or DELETE", at: actionToken)
            }
            throw cursor.error("LINETYPE needs an option, such as LINETYPE NEW dashed 10 -5")
        }
        let (name, token) = try cursor.name("the linetype name")
        let tables = tx.document.tables

        if action == "DELETE" {
            try cursor.expectEnd()
            guard let id = tables.linetypeID(named: name) else {
                throw cursor.error("there is no linetype \"\(name)\"", at: token)
            }
            if let layer = tables.layers.keys.sorted().first(where: { tables.layers[$0]!.linetype == id }) {
                throw cursor.error("\"\(name)\" cannot be deleted: the layer \"\(tables.layers[layer]!.name)\" uses it",
                                   at: token)
            }
            let users = tx.document.modelSpace.entities.filter { $0.value.linetype == id }.keys.sorted()
            if let first = users.first {
                throw cursor.error("\"\(name)\" cannot be deleted: object #\(first) uses it", at: token)
            }
            let old = tables.linetypes[id]!.name
            try tx.apply(.removeLinetype(id: id))
            return CommandOutput(messages: ["Deleted linetype \"\(old)\""])
        }

        if tables.linetypeID(named: name) != nil {
            throw cursor.error("the linetype \"\(name)\" already exists", at: token)
        }
        if name.uppercased() == "CONTINUOUS" || name.uppercased() == "BYLAYER" || name.uppercased() == "BYBLOCK" {
            throw cursor.error("\"\(name)\" is a reserved linetype name", at: token)
        }
        var pattern: [Double] = []
        while !cursor.isAtEnd {
            pattern.append(try cursor.length("a dash or gap length"))
        }
        if !pattern.isEmpty {
            guard pattern.contains(where: { $0 >= 0 }), pattern.contains(where: { $0 < 0 }) else {
                throw cursor.error("a pattern needs at least one dash or dot and one gap (a negative length)")
            }
        }
        let id = tx.allocateID()
        try tx.apply(.addLinetype(id: id, CAD.Linetype(name: name, pattern: pattern)))
        return CommandOutput(messages: ["Created linetype \"\(name)\""], createdIDs: [id])
    }
}
