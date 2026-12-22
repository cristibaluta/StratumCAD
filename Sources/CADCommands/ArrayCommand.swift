import Foundation
import CADModel

/// `ARRAY` (`AR`): makes copies of objects in a rectangular grid or around a center.
///
/// ```text
/// ARRAY #4 #6 RECT 3 4 10 20       3 rows and 4 columns, 10 between the rows and 20 between the columns
/// AR #11 POLAR 0,0 6               6 objects in all, spread over a full circle about 0,0
/// AR #11 POLAR #4.center 5 90      5 objects in all, spread over a quarter turn, counter-clockwise
/// AR #11 POLAR 0,0 8 360 N         8 objects around 0,0 that are moved round but not turned
/// ```
///
/// The objects are the leading `#12` references. The original stays where it is and is the first item of the
/// array, so a grid of 3 rows and 4 columns adds 11 copies, and a polar array of 6 adds 5.
///
/// **RECT** takes the number of rows, the number of columns, the distance between rows and the distance between
/// columns. Rows are stacked along Y and columns run along X. A negative distance runs the other way (down, or
/// to the left). The copies come row by row, from the bottom row up and from the left to the right.
///
/// **POLAR** takes the center (any point input), the number of items in all (the original counts) and, if wanted,
/// the angle to fill in degrees (default 360, positive is counter-clockwise, negative clockwise). A full circle
/// is divided into as many steps as there are items; a smaller angle puts the last item at the end of the
/// angle. A trailing `N` (or `NOROTATE`) moves the items round the center without turning them; they are turned
/// with their position by default. Where an item stands is measured from the middle of the box around all the
/// objects, which is the point that goes round the center when they are not turned.
///
/// The copies are made as COPY makes them: points of their own, the same layer, color, linetype and lineweight,
/// a path record for each copied polyline, and `createdIDs` lists the new entities and paths. Locked layers
/// cannot be arrayed.
///
/// Constraints (step 9.6): each copy gets copies of the constraints inside the selection that hold on it,
/// read the other way round where needed (a quarter turn makes a horizontal copy vertical); FIXED is not
/// copied, so the copies can be placed.
struct ArrayCommand: CADCommand {
    private static let rectWords = ["RECT", "RECTANGULAR"]
    private static let polarWords = ["POLAR", "CIRCULAR"]
    private static let fixedWords = ["N", "NOROTATE"]
    /// Far more than a drawing needs, so a typing mistake does not run for minutes or fill the memory.
    static let maxCopies = 10_000

    var spec: CommandSpec {
        CommandSpec(
            name: "ARRAY", aliases: ["AR"], summary: "Copy objects in a grid or around a center",
            arguments: [
                .init(name: "object", prompt: "Select objects:", kind: .reference, repeats: true),
                .init(name: "type", prompt: "Enter array type [Rect/Polar]:", kind: .keyword,
                      options: [.init(keyword: "RECT", label: "Rows and columns"),
                                .init(keyword: "POLAR", label: "Around a center")]),
                // RECT takes rows, columns, row spacing and column spacing; POLAR takes a center, a count, an
                // optional angle and an optional N. The values differ by type, so they are listed as text.
                .init(name: "values", prompt: "RECT rows columns row-spacing column-spacing, or POLAR center count [angle] [N]:",
                      kind: .text, repeats: true)
            ])
    }

    func run(_ invocation: Invocation, in tx: inout CAD.Transaction) throws -> CommandOutput {
        let document = tx.document

        var cursor = invocation.cursor()
        let usage = "ARRAY needs objects and a type, such as ARRAY #4 RECT 3 4 10 20 or ARRAY #4 POLAR 0,0 6"
        let count = ObjectSet.leadingCount(in: cursor, reserving: 1)
        guard count > 0 else {
            throw cursor.error(usage)
        }
        let objects = try ObjectSet.read(count: count, from: &cursor, command: "ARRAY", document: document)

        let made: (transforms: [PlaneTransform], summary: String)
        if cursor.takeWord(Self.rectWords) != nil {
            made = try Self.rectangular(&cursor)
        } else if cursor.takeWord(Self.polarWords) != nil {
            made = try Self.polar(&cursor, objects: objects, in: document)
        } else {
            throw cursor.error(usage, at: cursor.peek()?.token)
        }
        try cursor.expectEnd()
        try objects.rejectLocked(in: document)
        try objects.rejectRaw(command: "ARRAY", in: document)

        var created: [CAD.ID] = []
        for transform in made.transforms {
            created += try objects.copied(transform, in: &tx)
        }

        let n = objects.entities.count
        let what = "\(n) object\(n == 1 ? "" : "s")"
        return CommandOutput(messages: ["Arrayed \(what): \(made.summary)"], createdIDs: created)
    }

    /// `RECT rows columns rowSpacing columnSpacing`: one translation for every cell of the grid but the first.
    private static func rectangular(_ cursor: inout ArgumentCursor) throws -> ([PlaneTransform], String) {
        let rowsToken = cursor.peek()?.token
        let rows = try cursor.integer("number of rows")
        let columnsToken = cursor.peek()?.token
        let columns = try cursor.integer("number of columns")
        guard rows >= 1 else {
            throw cursor.error("the number of rows must be 1 or more", at: rowsToken)
        }
        guard columns >= 1 else {
            throw cursor.error("the number of columns must be 1 or more", at: columnsToken)
        }
        guard rows * columns > 1 else {
            throw cursor.error("1 row and 1 column would change nothing", at: rowsToken)
        }
        guard rows * columns <= maxCopies else {
            throw cursor.error("\(rows * columns) items is too many; the most is \(maxCopies)", at: rowsToken)
        }
        let rowSpacing = try cursor.length("distance between rows")
        let columnSpacing = try cursor.length("distance between columns")
        guard rows == 1 || abs(rowSpacing) > 1e-9 else {
            throw cursor.error("the distance between rows is zero, so the rows would lie on each other")
        }
        guard columns == 1 || abs(columnSpacing) > 1e-9 else {
            throw cursor.error("the distance between columns is zero, so the columns would lie on each other")
        }

        var transforms: [PlaneTransform] = []
        for row in 0..<rows {
            for column in 0..<columns where row > 0 || column > 0 {
                let delta = SIMD2<Double>(Double(column) * columnSpacing, Double(row) * rowSpacing)
                transforms.append(.translation(delta))
            }
        }
        let summary = "\(rows) row\(rows == 1 ? "" : "s") by \(columns) column\(columns == 1 ? "" : "s"), "
            + "\(transforms.count) cop\(transforms.count == 1 ? "y" : "ies")"
        return (transforms, summary)
    }

    /// `POLAR center count [angle] [N]`: one turn (or one move round the center) for every item but the first.
    private static func polar(_ cursor: inout ArgumentCursor,
                              objects: ObjectSet,
                              in document: CAD.Document) throws -> ([PlaneTransform], String) {
        let center = try cursor.point("center", base: nil, in: document).position
        let countToken = cursor.peek()?.token
        let items = try cursor.integer("number of items")
        guard items >= 2 else {
            throw cursor.error("a polar array needs 2 items or more, the original included", at: countToken)
        }
        guard items <= maxCopies else {
            throw cursor.error("\(items) items is too many; the most is \(maxCopies)", at: countToken)
        }
        var angle = 360.0
        var angleToken: CommandToken?
        if cursor.nextIsNumeric {
            angleToken = cursor.peek()?.token
            angle = try cursor.angleDegrees("angle to fill")
        }
        let keepsFacing = cursor.takeWord(Self.fixedWords) != nil

        guard angle.isFinite, abs(angle) > 1e-9 else {
            throw cursor.error("an angle of 0 would put every item on the original", at: angleToken)
        }
        guard abs(angle) <= 360 + 1e-9 else {
            throw cursor.error("the angle to fill can be at most 360 degrees, either way", at: angleToken)
        }
        // A full circle ends where it started, so its last step is not an item
        let isFull = abs(abs(angle) - 360) < 1e-9
        let step = isFull ? angle / Double(items) : angle / Double(items - 1)

        let anchor = objects.boxCenter(in: document)
        var transforms: [PlaneTransform] = []
        for i in 1..<items {
            let turn = PlaneTransform.rotation(about: center, degrees: Double(i) * step)
            if keepsFacing {
                // The middle of the objects goes where the turn takes it, and the objects keep their direction
                transforms.append(.translation(turn.point(anchor) - anchor))
            } else {
                transforms.append(turn)
            }
        }
        let summary = "\(items) items over \(NumberText.format(abs(angle))) degrees"
            + "\(angle < 0 ? " clockwise" : "") about \(CommandText.point(center))"
            + (keepsFacing ? ", not turned" : "")
        return (transforms, summary)
    }
}

extension ObjectSet {
    /// The middle of the box around the objects: their points, and the full extent of a circle. An arc counts by
    /// its start, end and center only, which is enough to keep an item's place in a ring.
    func boxCenter(in document: CAD.Document) -> SIMD2<Double> {
        let space = document.modelSpace
        var low = SIMD2<Double>(Double.infinity, Double.infinity)
        var high = SIMD2<Double>(-Double.infinity, -Double.infinity)
        func include(_ p: SIMD2<Double>, reach: Double = 0) {
            low = SIMD2(Swift.min(low.x, p.x - reach), Swift.min(low.y, p.y - reach))
            high = SIMD2(Swift.max(high.x, p.x + reach), Swift.max(high.y, p.y + reach))
        }
        for id in entities {
            guard let entity = space.entities[id] else {
                continue
            }
            var reach = 0.0
            if case let .circle(_, radius) = entity.curve {
                reach = radius
            }
            for pointID in entity.curve.pointIDs {
                if let point = space.points[pointID] {
                    include(point.position, reach: reach)
                }
            }
        }
        guard low.x.isFinite, high.x.isFinite else {
            return SIMD2(0, 0)
        }
        return (low + high) / 2
    }
}
