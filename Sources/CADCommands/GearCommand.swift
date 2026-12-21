import Foundation
import CADModel

/// `GEAR` (`SPUR`): an external spur gear with involute teeth, from its module and number of teeth.
///
/// ```text
/// GEAR 2 20 0,0                          module 2, 20 teeth, centered on 0,0
/// GEAR 2 20 0,0 PA 25                    pressure angle 25 degrees (the default is 20)
/// GEAR 2 12 0,0 X 0.3                    profile shift coefficient 0.3 (the default is 0)
/// GEAR 2 20 0,0 BACKLASH 0.05 BORE 8     teeth cut 0.05 thinner, with a bore of diameter 8
/// SPUR 1.5mm 32 #4.center                a center given as a reference is shared, not copied
/// ```
///
/// The dimensions are those of a standard gear (ISO 53, a rack with a full depth tooth: addendum 1 module,
/// dedendum 1.25 modules), with `z` the number of teeth, `m` the module and `x` the profile shift:
///
/// ```text
/// pitch diameter     d   = m z
/// outside diameter   da  = m (z + 2 + 2x)
/// root diameter      df  = m (z - 2.5 + 2x)
/// base diameter      db  = d cos(alpha)
/// circular pitch     p   = pi m
/// tooth thickness    s   = m (pi / 2 + 2 x tan(alpha)) - backlash     on the pitch circle
/// ```
///
/// Two gears mesh when they have the same module and pressure angle. Their centers are then
/// `m (z1 + z2) / 2` apart when their profile shifts add up to zero (the most common case, two gears with
/// no shift). Other pairs need a different center distance, which this command does not compute. To mesh
/// two gears, put the second one on the +X side of the first and turn it with `ROTATE` by `180 + 180 / z2`
/// degrees about its own center, so that a tooth of one is in a gap of the other.
///
/// The module is a length (`2`, `1.5mm`), the number of teeth a whole number from 6 to 300. The options come
/// after the center, in any order, each at most once: `PA` is the pressure angle in degrees (5 to 40),
/// `X` the profile shift coefficient (-2 to 2; a positive one moves the cutter out, which makes the teeth
/// wider at the root and avoids undercut on gears with few teeth), `BACKLASH` how much thinner the teeth
/// are made, measured along the pitch circle (a pair of gears has the backlash of both, and it is also
/// how to leave room for a cutter's kerf), and `BORE` the diameter of a hole in the middle, drawn as a
/// circle.
///
/// Each flank of a tooth is an involute of the base circle, drawn as a fit point spline through
/// `fitPointsPerFlank` points that are on the true curve (the spline is within about 0.2 % of the module
/// of it). The tip and the bottom of the gaps are arcs of the outside and root circles. When the root
/// circle is smaller than the base circle (fewer than about 42 teeth at 20 degrees) a radial line goes
/// from the root circle to the start of the involute. The root has no fillet, and for few teeth the root
/// is not undercut as a hobbed gear would be; the command says so in a message.
///
/// Tooth 0 is centered on the +X direction from the center, and the teeth run counter-clockwise. A gear is
/// a closed outline of lines, arcs and splines that share their end points, with no path record (a path
/// can't hold a spline), like `POLYGON`. The center is a point of its own (the typed one when it is a
/// reference, shared). IDs are handed out in a fixed order: the center, then for each tooth in turn the
/// fit points of its first flank, those of its second flank and, with a radial line, the two points on the
/// root circle (first flank, then second); then the segments of each tooth in turn (radial line, first
/// flank, tip arc, second flank, radial line, root arc to the next tooth), then the bore. `createdIDs`
/// lists the segments and the bore.
struct GearCommand: CADCommand {
    static let minTeeth = 6
    static let maxTeeth = 300
    /// Fit points of the spline of one flank, the first on the start of the involute and the last on the tip.
    static let fitPointsPerFlank = 12

    var spec: CommandSpec {
        CommandSpec(
            name: "GEAR", aliases: ["SPUR"], summary: "Draw a spur gear",
            arguments: [
                .init(name: "module", prompt: "Specify module (pitch diameter / number of teeth):", kind: .length),
                .init(name: "teeth", prompt: "Enter number of teeth:", kind: .integer),
                .init(name: "center", prompt: "Specify center of gear:", kind: .point),
                .init(name: "option",
                      prompt: "Enter an option [Pressure angle/profile shift X/Backlash/Bore]:",
                      kind: .keyword,
                      isRequired: false,
                      repeats: true,
                      options: [.init(keyword: "PA", label: "Pressure angle in degrees (20)"),
                                .init(keyword: "X", label: "Profile shift coefficient (0)"),
                                .init(keyword: "BACKLASH", label: "How much thinner the teeth are cut (0)"),
                                .init(keyword: "BORE", label: "Diameter of a hole in the middle")])
            ])
    }

    func run(_ invocation: Invocation, in tx: inout CAD.Transaction) throws -> CommandOutput {
        let input = try read(invocation, document: tx.document)
        let gear = input.gear
        let center = input.center.position
        let count = gear.teeth
        let join = tx.document.header.tolerances.join
        let flank = gear.flank(join: join)

        let centerID: CAD.ID
        if let existing = input.center.pointID {
            centerID = existing
        } else {
            centerID = tx.allocateID()
            try tx.apply(.addPoint(id: centerID, CAD.Point(center)))
        }

        // Points first, tooth by tooth, so IDs come out in a fixed order.
        var teethPoints: [ToothPoints] = []
        for k in 0..<count {
            let theta = 2 * Double.pi * Double(k) / Double(count)
            var tooth = ToothPoints()
            for i in 0..<flank.radii.count {
                let id = tx.allocateID()
                let position = Self.position(radius: flank.radii[i], angle: theta - flank.halfAngles[i], around: center)
                try tx.apply(.addPoint(id: id, CAD.Point(position)))
                tooth.first.append(id)
            }
            for i in 0..<flank.radii.count {
                let id = tx.allocateID()
                let position = Self.position(radius: flank.radii[i], angle: theta + flank.halfAngles[i], around: center)
                try tx.apply(.addPoint(id: id, CAD.Point(position)))
                tooth.second.append(id)
            }
            if flank.hasRadialLine {
                let firstRoot = tx.allocateID()
                let firstPosition = Self.position(radius: gear.rootRadius,
                                                  angle: theta - flank.halfAngles[0],
                                                  around: center)
                try tx.apply(.addPoint(id: firstRoot, CAD.Point(firstPosition)))
                tooth.firstRoot = firstRoot

                let secondRoot = tx.allocateID()
                let secondPosition = Self.position(radius: gear.rootRadius,
                                                   angle: theta + flank.halfAngles[0],
                                                   around: center)
                try tx.apply(.addPoint(id: secondRoot, CAD.Point(secondPosition)))
                tooth.secondRoot = secondRoot
            }
            teethPoints.append(tooth)
        }

        // The outline goes counter-clockwise: up the first flank, along the tip, down the second flank and
        // along the bottom of the gap to the next tooth.
        var curves: [CAD.Curve] = []
        for k in 0..<count {
            let tooth = teethPoints[k]
            let next = teethPoints[(k + 1) % count]
            if let root = tooth.firstRoot {
                curves.append(.line(start: root, end: tooth.first[0]))
            }
            curves.append(.spline(fit: tooth.first, isClosed: false))
            curves.append(.arc(center: centerID, start: tooth.first[tooth.first.count - 1],
                               end: tooth.second[tooth.second.count - 1], ccw: true))
            curves.append(.spline(fit: tooth.second, isClosed: false))
            if let root = tooth.secondRoot {
                curves.append(.line(start: root, end: tooth.second[0]))
            }
            let gapStart = tooth.secondRoot ?? tooth.second[0]
            let gapEnd = next.firstRoot ?? next.first[0]
            curves.append(.arc(center: centerID, start: gapStart, end: gapEnd, ccw: true))
        }
        if let bore = input.bore {
            curves.append(.circle(center: centerID, radius: bore / 2))
        }

        let layer = tx.document.tables.layerZeroID
        var created: [CAD.ID] = []
        for curve in curves {
            let id = tx.allocateID()
            try tx.apply(.addEntity(id: id, CAD.Entity(curve: curve, layer: layer)))
            created.append(id)
        }

        return CommandOutput(messages: gear.messages(), createdIDs: created)
    }

    private static func position(radius: Double, angle: Double, around center: SIMD2<Double>) -> SIMD2<Double> {
        center + SIMD2<Double>(radius * cos(angle), radius * sin(angle))
    }

    /// The points of one tooth: the fit points of its two flanks (from the start of the involute to the tip)
    /// and, when a radial line is needed, the two points of it on the root circle.
    private struct ToothPoints {
        var first: [CAD.ID] = []
        var second: [CAD.ID] = []
        var firstRoot: CAD.ID?
        var secondRoot: CAD.ID?
    }

    // MARK: reading the command text

    private struct Input {
        var gear: SpurGear
        var center: ResolvedPoint
        /// Diameter of the hole in the middle.
        var bore: Double?
    }

    private func read(_ invocation: Invocation, document: CAD.Document) throws -> Input {
        var cursor = invocation.cursor()
        let join = document.header.tolerances.join

        let moduleToken = cursor.peek()?.token
        let module = try cursor.length("module")
        guard module.isFinite, module > join else {
            throw cursor.error("the module must be greater than zero", at: moduleToken)
        }

        let teethToken = cursor.peek()?.token
        let teeth = try cursor.integer("number of teeth")
        guard teeth >= Self.minTeeth, teeth <= Self.maxTeeth else {
            throw cursor.error("a gear has \(Self.minTeeth) to \(Self.maxTeeth) teeth", at: teethToken)
        }

        let center = try cursor.point("center point", base: nil, in: document)

        var pressureAngle = 20.0
        var shift = 0.0
        var backlash = 0.0
        var bore: Double?
        var given: Set<String> = []
        while !cursor.isAtEnd {
            let wordToken = cursor.peek()?.token
            guard let word = cursor.takeWord(["PA", "X", "BACKLASH", "BORE"]) else {
                let found = wordToken?.text ?? ""
                throw cursor.error("expected PA, X, BACKLASH or BORE, found \"\(found)\"", at: wordToken)
            }
            guard given.insert(word).inserted else {
                throw cursor.error("\(word) is given twice", at: wordToken)
            }
            let valueToken = cursor.peek()?.token
            switch word {
            case "PA":
                pressureAngle = try cursor.angleDegrees("pressure angle")
                guard pressureAngle >= 5, pressureAngle <= 40 else {
                    throw cursor.error("the pressure angle must be between 5 and 40 degrees", at: valueToken)
                }
            case "X":
                shift = try cursor.number("profile shift coefficient")
                guard abs(shift) <= 2 else {
                    throw cursor.error("the profile shift coefficient must be between -2 and 2", at: valueToken)
                }
            case "BACKLASH":
                backlash = try cursor.length("backlash")
                guard backlash >= 0, backlash.isFinite else {
                    throw cursor.error("the backlash can't be negative", at: valueToken)
                }
            default:
                let diameter = try cursor.length("bore diameter")
                guard diameter > join, diameter.isFinite else {
                    throw cursor.error("the bore diameter must be greater than zero", at: valueToken)
                }
                bore = diameter
            }
        }

        let gear = SpurGear(module: module,
                            teeth: teeth,
                            pressureAngle: pressureAngle * Double.pi / 180,
                            shift: shift,
                            backlash: backlash)
        if let problem = gear.problem(join: join) {
            throw cursor.error(problem)
        }
        if let bore {
            guard bore / 2 < gear.rootRadius - join else {
                let limit = NumberText.format(2 * gear.rootRadius)
                throw cursor.error("the bore must be smaller than the root circle (diameter \(limit))")
            }
        }
        return Input(gear: gear, center: center, bore: bore)
    }
}

/// The dimensions and the profile of an external spur gear with a full depth involute tooth (addendum one
/// module, dedendum 1.25 modules), as `GearCommand` draws it. Lengths are in millimetres, angles in radians.
struct SpurGear {
    let module: Double
    let teeth: Int
    let pressureAngle: Double
    /// Profile shift coefficient `x`.
    let shift: Double
    /// How much thinner the tooth is than the standard one, along the pitch circle.
    let backlash: Double

    var pitchRadius: Double {
        module * Double(teeth) / 2
    }

    var tipRadius: Double {
        module * (Double(teeth) / 2 + 1 + shift)
    }

    var rootRadius: Double {
        module * (Double(teeth) / 2 - 1.25 + shift)
    }

    var baseRadius: Double {
        pitchRadius * cos(pressureAngle)
    }

    var circularPitch: Double {
        Double.pi * module
    }

    /// The thickness of a tooth on the pitch circle, measured along it.
    var pitchThickness: Double {
        module * (Double.pi / 2 + 2 * shift * tan(pressureAngle)) - backlash
    }

    /// The thickness of the tooth at its tip, measured along the outside circle.
    var tipThickness: Double {
        2 * halfAngle(at: tipRadius) * tipRadius
    }

    /// The fewest teeth for which a rack cutter makes no undercut at this pressure angle and profile shift
    /// (the number is not a whole one).
    var undercutLimit: Double {
        2 * (1 - shift) / (sin(pressureAngle) * sin(pressureAngle))
    }

    private static func involute(_ angle: Double) -> Double {
        tan(angle) - angle
    }

    /// Half of the angle that the tooth takes up at `radius`: where its flank is, measured from the middle
    /// of the tooth. It is the half angle on the pitch circle plus what the involute has unrolled between
    /// the pitch circle and that radius.
    func halfAngle(at radius: Double) -> Double {
        let pitchHalf = pitchThickness / (2 * pitchRadius)
        let rolled = acos(Swift.min(1, baseRadius / radius))
        return pitchHalf + Self.involute(pressureAngle) - Self.involute(rolled)
    }

    /// One flank of a tooth, from where its involute starts to the tip.
    struct Flank {
        /// The radii of the fit points, the first at the start of the involute and the last at the tip.
        var radii: [Double]
        /// Half the angle of the tooth at each of those radii.
        var halfAngles: [Double]
        /// True when the root circle is inside the base circle: a radial line goes from the root circle to
        /// the base circle, where the involute starts. Otherwise the involute starts on the root circle.
        var hasRadialLine: Bool
    }

    /// The fit points of a flank, spaced evenly along the involute.
    func flank(join: Double) -> Flank {
        let base = baseRadius
        let hasRadialLine = rootRadius < base - join
        let start = Swift.max(rootRadius, base)
        let tip = tipRadius
        // Distance along the involute from the base circle to a radius r: (r^2 - base^2) / (2 base).
        let startLength = (start * start - base * base) / (2 * base)
        let tipLength = (tip * tip - base * base) / (2 * base)

        let count = GearCommand.fitPointsPerFlank
        var radii: [Double] = []
        for i in 0..<count {
            let length = startLength + (tipLength - startLength) * Double(i) / Double(count - 1)
            radii.append((base * base + 2 * base * length).squareRoot())
        }
        radii[0] = start
        radii[count - 1] = tip
        return Flank(radii: radii, halfAngles: radii.map { halfAngle(at: $0) }, hasRadialLine: hasRadialLine)
    }

    /// Why this gear can't be drawn, or nil when it can.
    func problem(join: Double) -> String? {
        guard pitchRadius.isFinite, tipRadius.isFinite else {
            return "the gear is too large"
        }
        guard rootRadius > join else {
            return "the root circle would have no size: use more teeth or a smaller profile shift"
        }
        let base = baseRadius
        let start = Swift.max(rootRadius, base)
        let spacing = (tipRadius * tipRadius - start * start) / (2 * base) / Double(GearCommand.fitPointsPerFlank - 1)
        guard spacing > 2 * join else {
            return "the gear is too small: the flanks of its teeth would be shorter than the tolerance allows"
        }
        guard tipThickness > join else {
            return "the teeth would be pointed (or the backlash is as large as the teeth): "
                + "use a smaller profile shift or backlash, or a smaller pressure angle"
        }
        let rootHalf = halfAngle(at: start)
        let gap = 2 * Double.pi / Double(teeth) - 2 * rootHalf
        guard gap * rootRadius > join else {
            return "the teeth are too wide at the root and leave no gap: use a smaller profile shift"
        }
        return nil
    }

    /// The dimensions of the gear, as the messages of the command, and notes where the gear needs care.
    func messages() -> [String] {
        let angle = NumberText.format(pressureAngle * 180 / Double.pi)
        var header = "Gear: module \(NumberText.format(module)), \(teeth) teeth, pressure angle \(angle) degrees"
        if shift != 0 {
            header += ", profile shift \(NumberText.format(shift))"
        }
        if backlash != 0 {
            header += ", backlash \(NumberText.format(backlash))"
        }

        var sizes = "Pitch diameter \(NumberText.format(2 * pitchRadius))"
        sizes += ", outside diameter \(NumberText.format(2 * tipRadius))"
        sizes += ", root diameter \(NumberText.format(2 * rootRadius))"
        sizes += ", base diameter \(NumberText.format(2 * baseRadius))"
        sizes += ", circular pitch \(NumberText.format(circularPitch))"
        sizes += ", tooth thickness \(NumberText.format(pitchThickness))"
        var messages = [header, sizes]

        if Double(teeth) < undercutLimit {
            let sine = sin(pressureAngle)
            let needed = ((1 - Double(teeth) * sine * sine / 2) * 10000).rounded(.up) / 10000
            var note = "Note: a cutter needs at least \(NumberText.format(undercutLimit.rounded(.up))) teeth "
            note += "at this pressure angle and profile shift to cut without undercut, and this gear has \(teeth). "
            note += "The root drawn is not undercut; a profile shift of \(NumberText.format(needed)) or more avoids it"
            messages.append(note)
        }
        if tipThickness < 0.2 * module {
            var note = "Note: the tip of the teeth is only \(NumberText.format(tipThickness)) thick "
            note += "(less than 0.2 module), which makes them fragile"
            messages.append(note)
        }
        return messages
    }
}
