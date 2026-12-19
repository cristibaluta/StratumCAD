import CADModel

/// `ROTATE` (`RO`): turns objects about a base point.
///
/// ```text
/// ROTATE #4 #6 0,0 30       two objects, 30 degrees counter-clockwise about 0,0
/// RO #11 #11.center -90     a clockwise quarter turn about a point of the object
/// ```
///
/// The objects are the leading `#12` references; then come the base point (any point input) and the angle in
/// degrees, positive counter-clockwise. A polyline or slot turns whole when any one of its segments is named.
/// A turn by a whole number of full turns is refused, since nothing would change.
///
/// Objects that share a point stay together when they are turned together. A point that an object that is not
/// turned also uses is not dragged along: the turned objects get a copy of it, so they come away from the
/// others instead of stretching them. Locked layers cannot be turned.
struct RotateCommand: CADCommand {
    var spec: CommandSpec {
        CommandSpec(
            name: "ROTATE", aliases: ["RO"], summary: "Rotate objects",
            arguments: [
                .init(name: "object", prompt: "Select objects:", kind: .reference, repeats: true),
                .init(name: "base point", prompt: "Specify base point:", kind: .point),
                .init(name: "angle", prompt: "Specify rotation angle:", kind: .angle)
            ])
    }

    func run(_ invocation: Invocation, in tx: inout CAD.Transaction) throws -> CommandOutput {
        let document = tx.document

        var cursor = invocation.cursor()
        let count = ObjectSet.leadingCount(in: cursor, reserving: 2)
        guard count > 0 else {
            throw cursor.error("ROTATE needs objects, a base point and an angle, such as ROTATE #4 0,0 45")
        }
        let objects = try ObjectSet.read(count: count, from: &cursor, command: "ROTATE", document: document)
        let base = try cursor.point("base point", base: nil, in: document)
        let angleToken = cursor.peek()?.token
        let angle = try cursor.angleDegrees("angle")
        try cursor.expectEnd()
        try objects.rejectLocked(in: document)
        try objects.rejectRaw(command: "ROTATE", in: document)

        guard angle.isFinite, abs(angle.truncatingRemainder(dividingBy: 360)) > 1e-9 else {
            throw cursor.error("a turn of \(NumberText.format(angle)) degrees would change nothing", at: angleToken)
        }

        try objects.apply(.rotation(about: base.position, degrees: angle), in: &tx)

        let n = objects.entities.count
        return CommandOutput(messages: [
            "Rotated \(n) object\(n == 1 ? "" : "s") by \(NumberText.format(angle)) degrees about \(CommandText.point(base.position))"
        ])
    }
}
