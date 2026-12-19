import Foundation
import CADModel

/// `POLYGON` (`POL`): a regular polygon from its number of sides, its center and a radius, either
/// inscribed in a circle (the corners are on it) or circumscribed about it (the sides touch it).
///
/// ```text
/// POL 6 0,0 I 30            hexagon with its corners on a circle of radius 30
/// POLYGON 6 0,0 C 30        hexagon whose sides touch a circle of radius 30
/// POL 5 0,0 I 0,40          the radius is a point: it is the first corner (I) ...
/// POL 5 0,0 C 40,0          ... or the middle of the first side (C), which also sets the rotation
/// POL 6 0,0 I #4.end        a corner given as a reference is shared, not copied
/// ```
///
/// There are 3 to 1024 sides. The result is that many lines sharing that many points, like a closed
/// `LINE`; it makes no path record (PLINE does, step 5.5). The center is only used to place the
/// polygon and is not stored. A radius point can be relative to the center (`@30<45`). With a typed
/// radius there is no point to set the rotation, so the polygon is drawn with one side horizontal at
/// the bottom. Corners run counter-clockwise, starting with the one at the bottom left of that side, or
/// with the radius point when it is an inscribed corner. Lengths take a unit (`1in`, `25mm`).
struct PolygonCommand: CADCommand {
    static let maxSides = 1024

    var spec: CommandSpec {
        CommandSpec(
            name: "POLYGON", aliases: ["POL"], summary: "Draw a regular polygon",
            arguments: [
                .init(name: "sides", prompt: "Enter number of sides:", kind: .integer),
                .init(name: "center", prompt: "Specify center of polygon:", kind: .point),
                .init(name: "mode",
                      prompt: "Enter an option [Inscribed/Circumscribed]:",
                      kind: .keyword,
                      options: [.init(keyword: "I", label: "Inscribed in a circle"),
                                .init(keyword: "C", label: "Circumscribed about a circle")]),
                .init(name: "radius", prompt: "Specify radius of circle:", kind: .length)
            ])
    }

    func run(_ invocation: Invocation, in tx: inout CAD.Transaction) throws -> CommandOutput {
        let input = try read(invocation, document: tx.document)

        // Points first, then the lines, so IDs come out in a fixed order.
        var pointIDs: [CAD.ID] = []
        for corner in input.corners {
            if let existing = corner.pointID {
                pointIDs.append(existing)
            } else {
                let id = tx.allocateID()
                try tx.apply(.addPoint(id: id, CAD.Point(corner.position)))
                pointIDs.append(id)
            }
        }

        let layer = tx.document.tables.layerZeroID
        var created: [CAD.ID] = []
        for i in 0..<pointIDs.count {
            let id = tx.allocateID()
            let curve = CAD.Curve.line(start: pointIDs[i], end: pointIDs[(i + 1) % pointIDs.count])
            try tx.apply(.addEntity(id: id, CAD.Entity(curve: curve, layer: layer)))
            created.append(id)
        }

        let half = Double.pi / Double(input.corners.count)
        let message = "Polygon: \(input.corners.count) sides, "
            + "corner radius \(NumberText.format(input.circumradius)), "
            + "side radius \(NumberText.format(input.circumradius * cos(half)))"
        return CommandOutput(messages: [message], createdIDs: created)
    }

    // MARK: reading the command text

    private struct Input {
        var corners: [ResolvedPoint]
        /// Distance from the center to a corner.
        var circumradius: Double
    }

    private func read(_ invocation: Invocation, document: CAD.Document) throws -> Input {
        var cursor = invocation.cursor()
        let join = document.header.tolerances.join

        let sidesToken = cursor.peek()?.token
        let sides = try cursor.integer("number of sides")
        guard sides >= 3, sides <= Self.maxSides else {
            throw cursor.error("a polygon has 3 to \(Self.maxSides) sides", at: sidesToken)
        }
        let center = try cursor.point("center point", base: nil, in: document)

        guard let word = cursor.takeWord(["I", "Inscribed", "C", "Circumscribed"]) else {
            throw cursor.error("after the center, give I (inscribed) or C (circumscribed)",
                               at: cursor.peek()?.token)
        }
        let isInscribed = word == "I" || word == "Inscribed"

        let half = Double.pi / Double(sides)
        let sideDegrees = 360 / Double(sides)
        let circumradius: Double
        let firstCornerDegrees: Double
        var givenCorner: ResolvedPoint? = nil

        let radiusToken = cursor.peek()?.token
        if let next = cursor.peek(), case .number = next.value {
            // A typed radius sets no rotation: one side is horizontal at the bottom.
            let radius = try cursor.length("radius")
            guard radius > join else {
                throw cursor.error("the radius must be greater than zero", at: radiusToken)
            }
            circumradius = isInscribed ? radius : radius / cos(half)
            firstCornerDegrees = -90 - sideDegrees / 2
        } else {
            let p = try cursor.point("radius point", base: center.position, in: document)
            let v = p.position - center.position
            let distance = v.length
            guard distance > join else {
                throw cursor.error("the radius point is on the center, so the polygon would have no size",
                                   at: radiusToken)
            }
            let degrees = v.angle * 180 / Double.pi
            if isInscribed {
                circumradius = distance
                firstCornerDegrees = degrees
                givenCorner = p
            } else {
                circumradius = distance / cos(half)
                firstCornerDegrees = degrees - sideDegrees / 2
            }
        }
        try cursor.expectEnd()

        guard 2 * circumradius * sin(half) > join else {
            throw cursor.error("the polygon is too small: its sides would be shorter than \(join)",
                               at: radiusToken)
        }
        guard circumradius.isFinite else {
            throw cursor.error("the polygon is too large", at: radiusToken)
        }

        var corners: [ResolvedPoint] = []
        for k in 0..<sides {
            if k == 0, let given = givenCorner {
                corners.append(given)
                continue
            }
            let degrees = firstCornerDegrees + sideDegrees * Double(k)
            let offset = PointInput.polarVector(distance: circumradius, degrees: degrees)
            corners.append(ResolvedPoint(position: center.position + offset))
        }
        return Input(corners: corners, circumradius: circumradius)
    }
}
