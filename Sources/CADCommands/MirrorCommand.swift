import CADModel

/// `MIRROR` (`MI`): reflects objects across a line.
///
/// ```text
/// MIRROR #4 #6 0,0 0,50         mirror images across the line from 0,0 to 0,50; the originals stay
/// MI #11 #4.start #4.end E      across the line of #4, and the originals are erased
/// ```
///
/// The objects are the leading `#12` references; then come the two points of the mirror line (the second may be
/// relative to the first) and, optionally, `E` to erase the originals. The two points must be apart. A polyline
/// or slot is mirrored whole when any one of its segments is named.
///
/// Without `E` the mirror images are new objects with points of their own, on the same layer and with the same
/// color, linetype and lineweight, and a copied polyline gets its own path record. `createdIDs` lists the new
/// entities and paths. With `E` the objects themselves are reflected where they are, as MOVE does, and a point
/// that an object that is not mirrored also uses is copied instead of dragged. An arc keeps its start and end
/// points but turns the other way round, as a reflection turns every arc. Locked layers cannot be mirrored.
struct MirrorCommand: CADCommand {
    private static let eraseWords = ["E", "ERASE"]

    var spec: CommandSpec {
        CommandSpec(
            name: "MIRROR", aliases: ["MI"], summary: "Mirror objects",
            arguments: [
                .init(name: "object", prompt: "Select objects:", kind: .reference, repeats: true),
                .init(name: "first point", prompt: "Specify first point of mirror line:", kind: .point),
                .init(name: "second point", prompt: "Specify second point of mirror line:", kind: .point),
                .init(name: "erase", prompt: "Erase source objects [Erase]?", kind: .keyword, isRequired: false,
                      options: [.init(keyword: "E", label: "Erase the originals")])
            ])
    }

    func run(_ invocation: Invocation, in tx: inout CAD.Transaction) throws -> CommandOutput {
        let document = tx.document

        var cursor = invocation.cursor()
        var reserved = 2
        if let last = cursor.upcoming.last, case .word(let word) = last.value,
           Self.eraseWords.contains(word.uppercased()) {
            reserved = 3
        }
        let count = ObjectSet.leadingCount(in: cursor, reserving: reserved)
        guard count > 0 else {
            throw cursor.error("MIRROR needs objects and the two points of a mirror line, such as MIRROR #4 0,0 0,50")
        }
        let objects = try ObjectSet.read(count: count, from: &cursor, command: "MIRROR", document: document)
        let first = try cursor.point("first point of the mirror line", base: nil, in: document)
        let secondToken = cursor.peek()?.token
        let second = try cursor.point("second point of the mirror line", base: first.position, in: document)
        let erase = cursor.takeWord(Self.eraseWords) != nil
        try cursor.expectEnd()
        try objects.rejectLocked(in: document)
        try objects.rejectRaw(command: "MIRROR", in: document)

        guard first.position.distance(to: second.position) > 1e-9 else {
            throw cursor.error("the two points of the mirror line are the same point, so there is no line", at: secondToken)
        }

        let transform = PlaneTransform.reflection(across: first.position, second.position)
        let n = objects.entities.count
        let what = "\(n) object\(n == 1 ? "" : "s")"
        if erase {
            try objects.apply(transform, in: &tx)
            return CommandOutput(messages: ["Mirrored \(what), originals erased"])
        }
        let created = try objects.copied(transform, in: &tx)
        return CommandOutput(messages: ["Mirrored \(what), originals kept"], createdIDs: created)
    }
}
