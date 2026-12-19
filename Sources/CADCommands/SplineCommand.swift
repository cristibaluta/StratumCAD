import Foundation
import CADModel

/// `SPLINE` (`SPL`): a smooth curve through a list of fit points, like the fit point spline of Fusion 360.
///
/// ```text
/// SPL 0,0 20,30 50,10 80,40        an open spline through four points
/// SPL 0,0 30,30 60,0 30,-30 C     a closed spline: the last point joins back to the first with no corner
/// SPL 0,0 @20,20 @20,-20 @20,20   relative points are measured from the point before them
/// SPL #4.end @30,10 @30,-10        starts on an existing point: the spline shares it
/// ```
///
/// The curve passes through every fit point, in the order they are typed. It is one entity that lists its
/// fit points by ID, so dragging a fit point (or a point it shares with a line) reshapes the curve. Unlike
/// `PLINE`, a spline makes no path record, and unlike `LINE` it is one object however many points it has.
/// A point given as a reference with a point (`#12.end`) is reused instead of copied.
///
/// An open spline needs two points (then it is a straight line) and a closed one three. Two points in a
/// row must not coincide, and `C` must not follow a last point that is on the first. IDs are handed out in
/// a fixed order: the new fit points in the order they were typed, then the spline. `createdIDs` lists
/// the spline.
struct SplineCommand: CADCommand {
    var spec: CommandSpec {
        CommandSpec(
            name: "SPLINE", aliases: ["SPL"], summary: "Draw a smooth curve through points",
            arguments: [
                .init(name: "first", prompt: "Specify first point:", kind: .point),
                .init(name: "next",
                      prompt: "Specify next point or [Close]:",
                      kind: .point,
                      isRequired: true,
                      repeats: true,
                      options: [.init(keyword: "C", label: "Close")])
            ])
    }

    func run(_ invocation: Invocation, in tx: inout CAD.Transaction) throws -> CommandOutput {
        let input = try read(invocation, document: tx.document)

        var pointIDs: [CAD.ID] = []
        for p in input.points {
            if let existing = p.pointID {
                pointIDs.append(existing)
            } else {
                let id = tx.allocateID()
                try tx.apply(.addPoint(id: id, CAD.Point(p.position)))
                pointIDs.append(id)
            }
        }

        let layer = tx.document.tables.layerZeroID
        let id = tx.allocateID()
        let curve = CAD.Curve.spline(fit: pointIDs, isClosed: input.closes)
        try tx.apply(.addEntity(id: id, CAD.Entity(curve: curve, layer: layer)))

        let spline = CAD.Spline(fitPoints: input.points.map { $0.position }, isClosed: input.closes)
        let kind = input.closes ? "closed" : "open"
        let message = "Spline #\(id): \(input.points.count) fit points, \(kind), "
            + "length \(NumberText.format(spline.length))"
        return CommandOutput(messages: [message], createdIDs: [id])
    }

    // MARK: reading the command text

    private struct Input {
        var points: [ResolvedPoint]
        var closes: Bool
    }

    private func read(_ invocation: Invocation, document: CAD.Document) throws -> Input {
        var cursor = invocation.cursor()
        let tolerances = document.header.tolerances
        var points: [ResolvedPoint] = []
        var closes = false
        var closeToken: CommandToken?

        while !cursor.isAtEnd {
            let token = cursor.peek()?.token
            if cursor.takeWord(["C", "Close"]) != nil {
                closes = true
                closeToken = token
                break
            }
            let p = try cursor.point(points.isEmpty ? "first point" : "next point",
                                     base: points.last?.position,
                                     in: document)
            if let last = points.last,
               tolerances.coincide(last.position, p.position) || (p.pointID != nil && p.pointID == last.pointID) {
                throw cursor.error("this point is the same as the one before it, so the spline would have a piece of zero length",
                                   at: token)
            }
            points.append(p)
        }
        try cursor.expectEnd()

        guard points.count >= 2 else {
            throw cursor.error("SPLINE needs a first point and at least one next point")
        }
        if closes {
            guard points.count >= 3 else {
                throw cursor.error("Close needs at least three points", at: closeToken)
            }
            if tolerances.coincide(points[points.count - 1].position, points[0].position) {
                throw cursor.error("the last point is on the first point, so closing would make a piece of zero length",
                                   at: closeToken)
            }
        }
        return Input(points: points, closes: closes)
    }
}
