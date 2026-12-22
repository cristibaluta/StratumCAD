import CADModel

/// `MIRROR` (`MI`): reflects objects across a line.
///
/// ```text
/// MIRROR #4 #6 0,0 0,50              mirror images across the line from 0,0 to 0,50; the originals stay
/// MI #11 #4.start #4.end E           across the line of #4, and the originals are erased
/// MIRROR #4 #6 #9.start #9.end S     mirror images held symmetric to the originals about the line #9
/// ```
///
/// The objects are the leading `#12` references; then come the two points of the mirror line (the second may be
/// relative to the first) and, optionally, the words `E` to erase the originals, `S` (`SYMMETRIC`) to hold the
/// images symmetric to the originals, and `RELEASE`, in any order. The two points must be apart. A polyline
/// or slot is mirrored whole when any one of its segments is named.
///
/// Without `E` the mirror images are new objects with points of their own, on the same layer and with the same
/// color, linetype and lineweight, and a copied polyline gets its own path record. `createdIDs` lists the new
/// entities and paths. With `E` the objects themselves are reflected where they are, as MOVE does, and a point
/// that an object that is not mirrored also uses is copied instead of dragged. An arc keeps its start and end
/// points but turns the other way round, as a reflection turns every arc. Locked layers cannot be mirrored.
///
/// Constraints (step 9.6): the images get copies of the constraints inside the selection that hold on them
/// (a signed distance or angle takes the mirrored sign; a horizontal constraint that the mirror tilts is
/// dropped). With `S` they get none of those: each point of an image is instead held SYMMETRIC to the point it
/// copies about a line drawn along the mirror line (the first such line by ID; there must be one), and each
/// copied circle EQUAL to its original, so the images follow the originals. Those the solver refuses (already
/// implied) are left out. With `E` the policy of MOVE applies: constraints that block the reflection are named
/// and nothing is changed, unless `RELEASE` removes them. `S` and `E` cannot go together.
struct MirrorCommand: CADCommand {
    private static let eraseWords = ["E", "ERASE"]
    private static let symmetricWords = ["S", "SYMMETRIC"]

    var spec: CommandSpec {
        CommandSpec(
            name: "MIRROR", aliases: ["MI"], summary: "Mirror objects",
            arguments: [
                .init(name: "object", prompt: "Select objects:", kind: .reference, repeats: true),
                .init(name: "first point", prompt: "Specify first point of mirror line:", kind: .point),
                .init(name: "second point", prompt: "Specify second point of mirror line:", kind: .point),
                .init(name: "erase", prompt: "Erase source objects [Erase/Symmetric/RELEASE]?", kind: .keyword,
                      isRequired: false,
                      options: [.init(keyword: "E", label: "Erase the originals"),
                                .init(keyword: "S", label: "Hold the images symmetric to the originals"),
                                .init(keyword: "RELEASE", label: "Remove the constraints that block it")])
            ])
    }

    func run(_ invocation: Invocation, in tx: inout CAD.Transaction) throws -> CommandOutput {
        let document = tx.document

        var cursor = invocation.cursor()
        let words = Self.eraseWords + Self.symmetricWords + ConstraintPolicy.releaseWords
        var trailing = 0
        for argument in cursor.upcoming.reversed() {
            guard case .word(let word) = argument.value, words.contains(word.uppercased()) else {
                break
            }
            trailing += 1
        }
        let count = ObjectSet.leadingCount(in: cursor, reserving: 2 + trailing)
        guard count > 0 else {
            throw cursor.error("MIRROR needs objects and the two points of a mirror line, such as MIRROR #4 0,0 0,50")
        }
        let objects = try ObjectSet.read(count: count, from: &cursor, command: "MIRROR", document: document)
        let first = try cursor.point("first point of the mirror line", base: nil, in: document)
        let secondToken = cursor.peek()?.token
        let second = try cursor.point("second point of the mirror line", base: first.position, in: document)
        var erase = false
        var symmetric = false
        var release = false
        var symmetricToken: CommandToken?
        while let token = cursor.peek()?.token, let word = cursor.takeWord(words)?.uppercased() {
            if Self.eraseWords.contains(word) {
                erase = true
            } else if Self.symmetricWords.contains(word) {
                symmetric = true
                symmetricToken = token
            } else {
                release = true
            }
        }
        try cursor.expectEnd()
        try objects.rejectLocked(in: document)
        try objects.rejectRaw(command: "MIRROR", in: document)

        guard first.position.distance(to: second.position) > 1e-9 else {
            throw cursor.error("the two points of the mirror line are the same point, so there is no line", at: secondToken)
        }
        if symmetric && erase {
            throw cursor.error("S holds the images symmetric to the originals, and E erases the originals; "
                               + "use one of them", at: symmetricToken)
        }

        let transform = PlaneTransform.reflection(across: first.position, second.position)
        let n = objects.entities.count
        let what = "\(n) object\(n == 1 ? "" : "s")"
        if erase {
            let notes = try objects.apply(transform,
                                          keepingConstraintsWith: invocation.solver,
                                          release: release,
                                          verb: "mirrored",
                                          in: &tx)
            return CommandOutput(messages: [(["Mirrored \(what), originals erased"] + notes).joined(separator: "; ")])
        }
        guard symmetric else {
            let created = try objects.copied(transform, in: &tx)
            return CommandOutput(messages: ["Mirrored \(what), originals kept"], createdIDs: created)
        }

        guard let axis = Self.axisLine(first.position, second.position, excluding: objects.entities, in: document) else {
            throw cursor.error("S needs a line drawn along the mirror line to hold the images symmetric about; "
                               + "draw one, or leave S out", at: symmetricToken)
        }
        let copies = try objects.copying(transform, constraints: false, in: &tx)
        var wanted: [CAD.Constraint] = []
        for old in copies.points.keys.sorted() {
            wanted.append(CAD.Constraint(.symmetric, refs: [old, copies.points[old]!, axis]))
        }
        for old in copies.entities.keys.sorted() {
            if case .circle? = document.modelSpace.entities[old]?.curve {
                wanted.append(CAD.Constraint(.equal, refs: [old, copies.entities[old]!]))
            }
        }
        let added = ConstraintPolicy.addSkippingRefused(wanted, solver: invocation.solver, before: document, in: &tx)
            .compactMap { $0 }
        let held = "\(added.count) constraint\(added.count == 1 ? "" : "s")"
        return CommandOutput(messages: ["Mirrored \(what), originals kept, held symmetric about #\(axis) with \(held)"],
                             createdIDs: copies.created)
    }

    /// The first line, by ID, that lies along the mirror line through `a` and `b`, other than the mirrored objects.
    private static func axisLine(_ a: SIMD2<Double>,
                                 _ b: SIMD2<Double>,
                                 excluding: Set<CAD.ID>,
                                 in document: CAD.Document) -> CAD.ID? {
        let join = document.header.tolerances.join
        let direction = (b - a) / (b - a).length
        func onAxis(_ p: SIMD2<Double>) -> Bool {
            abs(direction.cross(p - a)) <= join
        }
        let space = document.modelSpace
        for id in space.entities.keys.sorted() where !excluding.contains(id) {
            guard case let .line(s, e) = space.entities[id]!.curve,
                  let p = document.position(of: s),
                  let q = document.position(of: e),
                  onAxis(p), onAxis(q) else {
                continue
            }
            return id
        }
        return nil
    }
}
