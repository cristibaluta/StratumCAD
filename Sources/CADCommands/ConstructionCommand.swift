import CADModel

/// `CONSTRUCTION`: flags objects as construction geometry, or back to normal geometry.
///
/// ```text
/// CONSTRUCTION #4 #6        toggles: all become construction, or all normal when all already were
/// CONSTRUCTION ON #4 #6     construction geometry
/// CONSTRUCTION OFF #4       normal geometry again
/// ```
///
/// Construction geometry helps to draw and, from phase 9, to constrain, but it is not part of the part:
/// the app draws it in its own style (the render batch marks its runs) and it is never sent to CAM. It can
/// still be picked, selected, snapped to and used as an edge by TRIM and EXTEND. A polyline or slot is
/// taken whole when any one of its segments is named. Objects on a locked layer are refused. One command
/// is one undo step.
struct ConstructionCommand: CADCommand {
    var spec: CommandSpec {
        CommandSpec(
            name: "CONSTRUCTION", summary: "Flag objects as construction geometry",
            arguments: [
                .init(name: "mode",
                      prompt: "Enter an option [ON/OFF] <toggle>:",
                      kind: .keyword,
                      isRequired: false,
                      options: [.init(keyword: "ON", label: "ON"), .init(keyword: "OFF", label: "OFF")]),
                .init(name: "object", prompt: "Select objects:", kind: .reference, repeats: true)
            ])
    }

    func run(_ invocation: Invocation, in tx: inout CAD.Transaction) throws -> CommandOutput {
        let document = tx.document
        var cursor = invocation.cursor()
        let mode = cursor.takeWord(["ON", "OFF"])
        guard !cursor.isAtEnd else {
            throw cursor.error("CONSTRUCTION needs at least one object, such as CONSTRUCTION #12")
        }
        let objects = try ObjectSet.read(count: cursor.remaining,
                                         from: &cursor,
                                         command: "CONSTRUCTION",
                                         document: document)
        try objects.rejectLocked(in: document)

        let ids = objects.entities.sorted()
        let flag: Bool
        switch mode {
        case "ON": flag = true
        case "OFF": flag = false
        default:
            flag = !ids.allSatisfy { document.modelSpace.entities[$0]?.isConstruction == true }
        }

        var changed = 0
        for id in ids {
            guard var entity = document.modelSpace.entities[id], entity.isConstruction != flag else {
                continue
            }
            entity.isConstruction = flag
            try tx.apply(.setEntity(id: id, entity))
            changed += 1
        }
        let kind = flag ? "construction geometry" : "normal geometry"
        guard changed > 0 else {
            return CommandOutput(messages: ["Nothing to change: the objects are already \(kind)"])
        }
        return CommandOutput(messages: ["\(changed) object\(changed == 1 ? " is" : "s are") now \(kind)"])
    }
}
