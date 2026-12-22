import CADModel

/// `SCALE` (`SC`): changes the size of objects about a base point.
///
/// ```text
/// SCALE #4 #6 0,0 2         twice the size, about 0,0
/// SC #11 #11.center 0.5     a circle half as large, around its own center
/// ```
///
/// The objects are the leading `#12` references; then come the base point (which stays where it is) and the
/// scale factor, a number above zero. A factor of 1 is refused, since nothing would change. Circles change
/// their radius; lines, arcs, splines and points change through their points. A polyline or slot scales whole
/// when any one of its segments is named.
///
/// Objects that share a point stay together when they are scaled together. A point that an object that is not
/// scaled also uses is not dragged along: the scaled objects get a copy of it. Locked layers cannot be scaled.
///
/// Constraints (step 9.6): constraints inside the selection go along, and their lengths are scaled with the
/// objects. A length that follows parameters would become a plain number, so it is named and nothing is
/// changed unless the command ends with `RELEASE`. Constraints that hold the objects where they were are
/// handled as in MOVE.
struct ScaleCommand: CADCommand {
    var spec: CommandSpec {
        CommandSpec(
            name: "SCALE", aliases: ["SC"], summary: "Scale objects",
            arguments: [
                .init(name: "object", prompt: "Select objects:", kind: .reference, repeats: true),
                .init(name: "base point", prompt: "Specify base point:", kind: .point),
                .init(name: "factor", prompt: "Specify scale factor:", kind: .number),
                .init(name: "release", prompt: "Remove constraints that block the change [RELEASE]?", kind: .keyword,
                      isRequired: false, options: [.init(keyword: "RELEASE", label: "Remove the constraints that block it")])
            ])
    }

    func run(_ invocation: Invocation, in tx: inout CAD.Transaction) throws -> CommandOutput {
        let document = tx.document

        var cursor = invocation.cursor()
        let release = ConstraintPolicy.endsWithRelease(cursor)
        let count = ObjectSet.leadingCount(in: cursor, reserving: release ? 3 : 2)
        guard count > 0 else {
            throw cursor.error("SCALE needs objects, a base point and a factor, such as SCALE #4 0,0 2")
        }
        let objects = try ObjectSet.read(count: count, from: &cursor, command: "SCALE", document: document)
        let base = try cursor.point("base point", base: nil, in: document)
        let factorToken = cursor.peek()?.token
        let factor = try cursor.number("scale factor")
        _ = cursor.takeWord(ConstraintPolicy.releaseWords)
        try cursor.expectEnd()
        try objects.rejectLocked(in: document)
        try objects.rejectRaw(command: "SCALE", in: document)

        guard factor.isFinite, factor > 0 else {
            throw cursor.error("the scale factor must be above zero, got \(NumberText.format(factor))", at: factorToken)
        }
        guard abs(factor - 1) > 1e-12 else {
            throw cursor.error("a scale factor of 1 would change nothing", at: factorToken)
        }

        let notes = try objects.apply(.scaling(about: base.position, by: factor),
                                      keepingConstraintsWith: invocation.solver,
                                      release: release,
                                      verb: "scaled",
                                      in: &tx)

        let n = objects.entities.count
        let message = "Scaled \(n) object\(n == 1 ? "" : "s") by \(NumberText.format(factor)) about "
            + CommandText.point(base.position)
        return CommandOutput(messages: [([message] + notes).joined(separator: "; ")])
    }
}
