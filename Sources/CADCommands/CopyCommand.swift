import CADModel

/// `COPY` (`CO`): copies objects from a base point to one or more second points.
///
/// ```text
/// COPY #4 #6 0,0 @30,10         one copy of two objects
/// CO #11 0,0 @50,0 @100,0      two copies of a circle, 50 and 100 to the right
/// ```
///
/// The objects are the leading `#12` references; then come the base point and the second points. Each
/// second point makes one copy, and a relative second point is measured from the base point (not from the
/// previous copy). A polyline or slot is copied whole when any one of its segments is named.
///
/// A copy has points of its own, even where the originals share points with objects that are not copied.
/// Objects that are copied together keep sharing their points, and a copied polyline keeps its path
/// record. The copies are on the same layer, with the same color, linetype and lineweight. Locked layers
/// cannot be copied.
///
/// Constraints (step 9.6): each copy gets copies of the constraints inside the selection that hold on it,
/// read the other way round where needed (a quarter turn makes a horizontal copy vertical); FIXED is not
/// copied, so the copies can be placed.
struct CopyCommand: CADCommand {
    var spec: CommandSpec {
        CommandSpec(
            name: "COPY", aliases: ["CO"], summary: "Copy objects",
            arguments: [
                .init(name: "object", prompt: "Select objects:", kind: .reference, repeats: true),
                .init(name: "base point", prompt: "Specify base point:", kind: .point),
                .init(name: "second point", prompt: "Specify second point:", kind: .point, repeats: true)
            ])
    }

    func run(_ invocation: Invocation, in tx: inout CAD.Transaction) throws -> CommandOutput {
        let document = tx.document

        var cursor = invocation.cursor()
        let count = ObjectSet.leadingCount(in: cursor, reserving: 2)
        guard count > 0 else {
            throw cursor.error("COPY needs objects, a base point and a second point, such as COPY #4 0,0 @10,0")
        }
        let objects = try ObjectSet.read(count: count, from: &cursor, command: "COPY", document: document)
        let base = try cursor.point("base point", base: nil, in: document)
        var offsets: [SIMD2<Double>] = []
        while !cursor.isAtEnd {
            let second = try cursor.point("second point", base: base.position, in: document)
            offsets.append(second.position - base.position)
        }
        guard !offsets.isEmpty else {
            throw cursor.error("missing second point")
        }
        try objects.rejectLocked(in: document)
        try objects.rejectRaw(command: "COPY", in: document)

        var created: [CAD.ID] = []
        for delta in offsets {
            created += try objects.copied(.translation(delta), in: &tx)
        }

        let n = objects.entities.count
        let k = offsets.count
        let what = "\(n) object\(n == 1 ? "" : "s")"
        return CommandOutput(messages: ["Copied \(what)" + (k == 1 ? "" : " \(k) times")], createdIDs: created)
    }
}
