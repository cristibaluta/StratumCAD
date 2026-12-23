//
//  DimensionLayout.swift
//  StratumCAD
//
//  Dimension annotations (step 10.3): the extension lines, dimension line, arrows and text of a dimension,
//  laid out from the geometry it measures and the position of its label. The same layout draws the
//  dimensions stored in the drawing (driving and driven) and the live dimensions of a preview, so what the
//  user sees while drawing is what the drawing then shows.
//

import Foundation
import CADGeometry

extension CAD {
    /// How dimensions look. It belongs to the app (it is not stored in the drawing): sizes can be fixed on
    /// screen, as in Fusion 360 sketches, or in model units, as on a drafting sheet.
    public struct DimensionStyle: Sendable, Equatable {
        /// A size in screen pixels (the same at every zoom) or in model units (mm).
        public enum Size: Sendable, Equatable {
            case screen(Double)
            case model(Double)

            /// The size in model units, for a view where one pixel is `pixelSize` model units.
            public func inModel(pixelSize: Double) -> Double {
                switch self {
                case .screen(let pixels):
                    let p = (pixelSize > 0 && pixelSize.isFinite) ? pixelSize : 1
                    return pixels * p
                case .model(let mm):
                    return mm
                }
            }
        }

        /// Height of the text.
        public var textHeight: Size
        /// Length of an arrowhead.
        public var arrowSize: Size
        /// Space between the geometry and the start of an extension line, and between the text and the
        /// dimension line.
        public var gap: Size
        /// How far extension lines go past the dimension line.
        public var extensionBeyond: Size
        /// Decimals shown at most; trailing zeros are dropped.
        public var decimals: Int

        public init(textHeight: Size = .screen(11),
                    arrowSize: Size = .screen(9),
                    gap: Size = .screen(4),
                    extensionBeyond: Size = .screen(5),
                    decimals: Int = 2) {
            self.textHeight = textHeight
            self.arrowSize = arrowSize
            self.gap = gap
            self.extensionBeyond = extensionBeyond
            self.decimals = decimals
        }

        /// Sizes fixed on screen, as Fusion 360 shows sketch dimensions.
        public static let standard = DimensionStyle()

        /// ISO drafting sizes in mm: text 2.5, arrows 2.5.
        public static let drafting = DimensionStyle(textHeight: .model(2.5),
                                                    arrowSize: .model(2.5),
                                                    gap: .model(0.625),
                                                    extensionBeyond: .model(1.25))

        /// The text of a value: a length in the drawing unit, an angle in degrees; R before a radius and Ø
        /// before a diameter. `value` is in mm, or radians for an angle; its sign is dropped.
        public func text(_ kind: Constraint.Kind, _ value: Double, units: LengthUnit = .millimetre) -> String {
            switch kind {
            case .angle:
                return Self.number(abs(value) * 180 / Double.pi, decimals: decimals) + "°"
            case .radius:
                return "R" + Self.number(abs(value) / units.millimetresPerUnit, decimals: decimals)
            case .diameter:
                return "Ø" + Self.number(abs(value) / units.millimetresPerUnit, decimals: decimals)
            default:
                return Self.number(abs(value) / units.millimetresPerUnit, decimals: decimals)
            }
        }

        static func number(_ v: Double, decimals: Int) -> String {
            var s = String(format: "%.\(Swift.max(0, Swift.min(decimals, 8)))f", v)
            if s.contains(".") {
                while s.hasSuffix("0") {
                    s.removeLast()
                }
                if s.hasSuffix(".") {
                    s.removeLast()
                }
            }
            return (s == "-0" || s.isEmpty) ? "0" : s
        }
    }

    /// The geometry a dimension measures, in model coordinates.
    public enum DimensionMeasurement: Sendable, Equatable {
        /// The distance from `a` to `b`, along the line through them.
        case aligned(SIMD2<Double>, SIMD2<Double>)
        /// The distance from `a` to `b` along X.
        case horizontal(SIMD2<Double>, SIMD2<Double>)
        /// The distance from `a` to `b` along Y.
        case vertical(SIMD2<Double>, SIMD2<Double>)
        case radius(center: SIMD2<Double>, radius: Double)
        case diameter(center: SIMD2<Double>, radius: Double)
        /// The angle between two lines, each given by two points. Where they cross is the vertex.
        case angle(first: (SIMD2<Double>, SIMD2<Double>), second: (SIMD2<Double>, SIMD2<Double>))
        /// The direction of a line from `start` towards `end`, measured from +X (the angle of a line being drawn).
        case direction(start: SIMD2<Double>, end: SIMD2<Double>)

        public static func == (lhs: DimensionMeasurement, rhs: DimensionMeasurement) -> Bool {
            switch (lhs, rhs) {
            case let (.aligned(a, b), .aligned(c, d)): return a == c && b == d
            case let (.horizontal(a, b), .horizontal(c, d)): return a == c && b == d
            case let (.vertical(a, b), .vertical(c, d)): return a == c && b == d
            case let (.radius(a, r), .radius(c, s)): return a == c && r == s
            case let (.diameter(a, r), .diameter(c, s)): return a == c && r == s
            case let (.angle(f, s), .angle(g, t)): return f.0 == g.0 && f.1 == g.1 && s.0 == t.0 && s.1 == t.1
            case let (.direction(a, b), .direction(c, d)): return a == c && b == d
            default: return false
            }
        }
    }

    /// A dimension laid out for drawing: lines, filled arrowheads and the strokes of its text, in model
    /// coordinates.
    public struct DimensionGraphic: Sendable, Equatable {
        public struct Segment: Sendable, Equatable {
            public var start: SIMD2<Double>
            public var end: SIMD2<Double>
        }

        /// The dimension constraint it draws; nil for a live dimension of a preview.
        public var constraint: ID?
        public var kind: Constraint.Kind
        /// Driving dimensions set the geometry; driven (reference) ones report it and are shown in parentheses.
        public var isDriving: Bool
        /// mm, or radians for an angle.
        public var value: Double
        /// The expression the value follows (`pocket_w / 2`), when it follows the drawing's parameters.
        public var expression: String?
        /// The text as drawn, such as `120`, `R10`, `Ø20`, `30°` or `(120)`.
        public var text: String
        /// Extension lines, the dimension line, and the arc of an angle (as short segments).
        public var segments: [Segment]
        /// Filled arrowheads, three points each: the tip and the two corners of the base.
        public var arrows: [[SIMD2<Double>]]
        /// The strokes of the text and the box around it, which the app can use to pick the label.
        public var label: TextLayout
        /// Where the label is: the text's middle.
        public var labelPosition: SIMD2<Double>

        /// Whether `p` is on the label or within `tolerance` of a line of the dimension.
        public func contains(_ p: SIMD2<Double>, tolerance: Double) -> Bool {
            if label.boxContains(p, tolerance: tolerance) {
                return true
            }
            for s in segments where Primitive.line(start: s.start, end: s.end).nearest(to: p).distance <= tolerance {
                return true
            }
            return false
        }
    }

    /// Lays out dimensions. Labels closer to the geometry than about two text heights are moved out to that
    /// distance, so a dimension whose label sits on what it measures (the default of DIMCONSTRAINT) still reads.
    public enum DimensionLayout {
        /// The graphic of a measurement. `label` is where the user put the label (`Dimension.labelPosition`).
        public static func graphic(_ measurement: DimensionMeasurement,
                                   kind: Constraint.Kind,
                                   value: Double,
                                   label: SIMD2<Double>,
                                   isDriving: Bool = true,
                                   expression: String? = nil,
                                   constraint: ID? = nil,
                                   units: LengthUnit = .millimetre,
                                   style: DimensionStyle = .standard,
                                   pixelSize: Double = 1) -> DimensionGraphic {
            var text = style.text(kind, value, units: units)
            if !isDriving {
                text = "(" + text + ")"
            }
            let sizes = Sizes(style: style, pixelSize: pixelSize)
            var builder = Builder(sizes: sizes, text: text)
            switch measurement {
            case let .aligned(a, b):
                let u = (b - a).normalized ?? SIMD2(1, 0)
                builder.linear(a, b, along: u, label: label)
            case let .horizontal(a, b):
                builder.linear(a, b, along: SIMD2(1, 0), label: label)
            case let .vertical(a, b):
                builder.linear(a, b, along: SIMD2(0, 1), label: label)
            case let .radius(center, radius):
                builder.round(center, radius, label: label, across: false)
            case let .diameter(center, radius):
                builder.round(center, radius, label: label, across: true)
            case let .angle(first, second):
                builder.angle(first, second, label: label)
            case let .direction(start, end):
                builder.direction(start, end, label: label)
            }
            return DimensionGraphic(constraint: constraint,
                                    kind: kind,
                                    isDriving: isDriving,
                                    value: value,
                                    expression: expression,
                                    text: text,
                                    segments: builder.segments,
                                    arrows: builder.arrows,
                                    label: builder.label ?? Builder.textLayout(text, at: label, sizes: sizes, angle: 0,
                                                                               justification: .middleCenter),
                                    labelPosition: builder.labelCenter ?? label)
        }

        // MARK: building

        struct Sizes {
            var text: Double
            var arrow: Double
            var gap: Double
            var beyond: Double

            init(style: DimensionStyle, pixelSize: Double) {
                text = style.textHeight.inModel(pixelSize: pixelSize)
                arrow = style.arrowSize.inModel(pixelSize: pixelSize)
                gap = style.gap.inModel(pixelSize: pixelSize)
                beyond = style.extensionBeyond.inModel(pixelSize: pixelSize)
            }
        }

        struct Builder {
            let sizes: Sizes
            let text: String
            var segments: [DimensionGraphic.Segment] = []
            var arrows: [[SIMD2<Double>]] = []
            var label: TextLayout?
            var labelCenter: SIMD2<Double>?

            init(sizes: Sizes, text: String) {
                self.sizes = sizes
                self.text = text
            }

            mutating func line(_ a: SIMD2<Double>, _ b: SIMD2<Double>) {
                if a != b {
                    segments.append(DimensionGraphic.Segment(start: a, end: b))
                }
            }

            /// An arrowhead with its tip at `tip`, pointing along `direction`.
            mutating func arrow(at tip: SIMD2<Double>, pointing direction: SIMD2<Double>) {
                guard let d = direction.normalized else {
                    return
                }
                let back = tip - d * sizes.arrow
                let side = d.perpendicular * (sizes.arrow / 6)
                arrows.append([tip, back + side, back - side])
            }

            static func textLayout(_ text: String,
                                   at point: SIMD2<Double>,
                                   sizes: Sizes,
                                   angle: Double,
                                   justification: TextJustification) -> TextLayout {
                let t = Text(position: 0, content: text, height: sizes.text, rotation: angle, justification: justification)
                return TextLayout(t, style: .standard, insertion: point)
            }

            /// Width of the text, in model units.
            var textWidth: Double {
                let font = StrokeFont.simplex
                return font.width(of: text) * sizes.text / font.capHeight
            }

            mutating func place(_ at: SIMD2<Double>, angle: Double, justification: TextJustification) {
                let layout = Self.textLayout(text, at: at, sizes: sizes, angle: angle, justification: justification)
                label = layout
                labelCenter = (layout.corners[0] + layout.corners[2]) / 2
            }

            /// A distance from `a` to `b` measured along `u`: extension lines across `u`, a dimension line along it.
            mutating func linear(_ a: SIMD2<Double>, _ b: SIMD2<Double>, along u: SIMD2<Double>, label: SIMD2<Double>) {
                let n = u.perpendicular
                var at = label
                // Keep the dimension line clear of what it measures.
                let lowest = Swift.min((a - at).dot(n), (b - at).dot(n))
                let highest = Swift.max((a - at).dot(n), (b - at).dot(n))
                let clearance = 2 * sizes.text
                if lowest > -clearance && highest < clearance {
                    // The label is between the points (across u), or too close: move it out to the nearer side.
                    let mid = ((a + b) / 2 - at).dot(n)
                    let side: Double = mid > 1e-12 ? -1 : (mid < -1e-12 ? 1 : -1)
                    let outermost = side < 0 ? Swift.min(a.dot(n), b.dot(n)) : Swift.max(a.dot(n), b.dot(n))
                    at += n * ((outermost + side * clearance) - at.dot(n))
                }
                let level = at.dot(n)
                let footA = a + n * (level - a.dot(n))
                let footB = b + n * (level - b.dot(n))
                for (p, foot) in [(a, footA), (b, footB)] {
                    let span = foot - p
                    guard let dir = span.normalized else {
                        continue
                    }
                    if span.length > sizes.gap {
                        line(p + dir * sizes.gap, foot + dir * sizes.beyond)
                    } else {
                        line(foot, foot + dir * sizes.beyond)
                    }
                }

                // Where the text goes along the line: the label's place, or the middle.
                let length = (footB - footA).dot(u)
                let sign: Double = length < 0 ? -1 : 1
                let dir = u * sign
                let span = abs(length)
                var t = (at - footA).dot(dir)
                let half = textWidth / 2 + sizes.gap
                let inside = span >= 2 * sizes.arrow + 2 * half
                var lineStart = footA
                var lineEnd = footB
                if t < -half || t > span + half {
                    // The text is out beyond an end: the dimension line runs on to it.
                    if t < 0 {
                        lineStart = footA + dir * (t - half)
                    } else {
                        lineEnd = footA + dir * (t + half)
                    }
                } else if !inside {
                    // No room inside: the text goes past the second end.
                    t = span + sizes.arrow * 2 + half
                    lineEnd = footA + dir * (t + half)
                } else {
                    t = Swift.min(Swift.max(t, half), span - half)
                }
                if span > 1e-12 {
                    if inside || t < 0 || t > span {
                        if inside {
                            arrow(at: footA, pointing: -dir)
                            arrow(at: footB, pointing: dir)
                        } else {
                            arrow(at: footA, pointing: dir)
                            arrow(at: footB, pointing: -dir)
                            lineStart = footA - dir * (sizes.arrow * 2)
                        }
                    }
                }
                line(lineStart, lineEnd)

                // Text above the line, reading from left to right (or upwards).
                var reading = dir
                if reading.x < -1e-9 || (abs(reading.x) <= 1e-9 && reading.y < 0) {
                    reading = -reading
                }
                let up = reading.perpendicular
                place(footA + dir * t + up * sizes.gap, angle: reading.angle, justification: .bottomCenter)
            }

            /// A radius (a line from the center) or a diameter (a line across the circle).
            mutating func round(_ center: SIMD2<Double>, _ radius: Double, label: SIMD2<Double>, across: Bool) {
                let toLabel = label - center
                let v = toLabel.normalized ?? SIMD2(1, 1) / 2.squareRoot()
                var at = label
                if toLabel.length < 1e-12 {
                    at = center + v * (radius + 2 * sizes.text)
                }
                let rim = center + v * radius
                let reach = (at - center).length
                let far = reach > radius ? at : rim
                if across {
                    let other = center - v * radius
                    line(other, far)
                    arrow(at: other, pointing: -v)
                    arrow(at: rim, pointing: v)
                } else {
                    line(center, far)
                    arrow(at: rim, pointing: v)
                }
                let justification: TextJustification = v.x >= 0 ? .middleLeft : .middleRight
                let offset = reach > radius ? v * sizes.gap : SIMD2<Double>(0, 0)
                place(at + offset, angle: 0, justification: justification)
            }

            /// An angle between two lines: an arc between them about where they cross, in the quarter the label is in.
            mutating func angle(_ first: (SIMD2<Double>, SIMD2<Double>),
                                _ second: (SIMD2<Double>, SIMD2<Double>),
                                label: SIMD2<Double>) {
                let d1 = first.1 - first.0
                let d2 = second.1 - second.0
                let cross = d1.cross(d2)
                guard abs(cross) > 1e-12 * d1.length * d2.length, let u1 = d1.normalized, let u2 = d2.normalized else {
                    place(label, angle: 0, justification: .middleCenter)
                    return
                }
                let s = (second.0 - first.0).cross(d2) / cross
                let vertex = first.0 + d1 * s

                // Each line runs from the vertex towards its far end; the four directions make four sectors.
                func outward(_ p: (SIMD2<Double>, SIMD2<Double>), _ u: SIMD2<Double>) -> SIMD2<Double> {
                    let t0 = (p.0 - vertex).dot(u)
                    let t1 = (p.1 - vertex).dot(u)
                    return abs(t1) >= abs(t0) ? (t1 >= 0 ? u : -u) : (t0 >= 0 ? u : -u)
                }
                let r1 = outward(first, u1)
                let r2 = outward(second, u2)
                var from = r1
                var to = r2
                if (label - vertex).length > 1e-12 {
                    let l = label - vertex
                    // The sector of the label: between which of ±r1 and ±r2 it lies.
                    for a in [r1, -r1] {
                        for b in [r2, -r2] {
                            let sweep = CAD.ccwSweep(from: a.angle, to: b.angle)
                            let other = CAD.ccwSweep(from: b.angle, to: a.angle)
                            let (start, end) = sweep <= other ? (a, b) : (b, a)
                            let span = Swift.min(sweep, other)
                            if CAD.ccwSweep(from: start.angle, to: l.angle) <= span {
                                from = start
                                to = end
                            }
                        }
                    }
                } else if CAD.ccwSweep(from: r1.angle, to: r2.angle) > Double.pi {
                    swap(&from, &to)
                }
                if CAD.ccwSweep(from: from.angle, to: to.angle) > Double.pi {
                    swap(&from, &to)
                }
                let reachLines = Swift.max((first.0 - vertex).length, (first.1 - vertex).length,
                                           (second.0 - vertex).length, (second.1 - vertex).length)
                var radius = (label - vertex).length
                if radius < 3 * sizes.text {
                    radius = Swift.max(3 * sizes.text, reachLines * 0.6)
                }
                arcDimension(vertex, from: from, to: to, radius: radius, reaches: [
                    (from, reach(of: from, first, second, vertex)),
                    (to, reach(of: to, first, second, vertex))
                ])
            }

            /// How far along `direction` from the vertex the lines go: the extension lines start beyond that.
            private func reach(of direction: SIMD2<Double>,
                               _ first: (SIMD2<Double>, SIMD2<Double>),
                               _ second: (SIMD2<Double>, SIMD2<Double>),
                               _ vertex: SIMD2<Double>) -> Double {
                var best = 0.0
                for p in [first.0, first.1, second.0, second.1] {
                    let d = p - vertex
                    if abs(d.cross(direction)) <= 1e-9 * Swift.max(1, d.length) {
                        best = Swift.max(best, d.dot(direction))
                    }
                }
                return best
            }

            /// The arc of an angle from `from` to `to` (counter-clockwise), with arrows at both ends, extension
            /// lines along the directions where the lines do not reach the arc, and the text outside its middle.
            mutating func arcDimension(_ vertex: SIMD2<Double>,
                                       from: SIMD2<Double>,
                                       to: SIMD2<Double>,
                                       radius: Double,
                                       reaches: [(SIMD2<Double>, Double)]) {
                let a0 = from.angle
                let sweep = CAD.ccwSweep(from: a0, to: to.angle)
                let steps = Swift.max(4, Int((sweep / (Double.pi / 36)).rounded(.up)))
                var previous = vertex + SIMD2<Double>.polar(radius: radius, angle: a0)
                for i in 1...steps {
                    let p = vertex + SIMD2<Double>.polar(radius: radius, angle: a0 + sweep * Double(i) / Double(steps))
                    line(previous, p)
                    previous = p
                }
                for (direction, reach) in reaches where reach < radius {
                    let start = vertex + direction * (reach > 0 ? reach + sizes.gap : sizes.gap)
                    line(start, vertex + direction * (radius + sizes.beyond))
                }
                if radius * sweep > 2.5 * sizes.arrow {
                    let p0 = vertex + SIMD2<Double>.polar(radius: radius, angle: a0)
                    let p1 = vertex + SIMD2<Double>.polar(radius: radius, angle: a0 + sweep)
                    arrow(at: p0, pointing: -SIMD2<Double>.polar(radius: 1, angle: a0).perpendicular)
                    arrow(at: p1, pointing: SIMD2<Double>.polar(radius: 1, angle: a0 + sweep).perpendicular)
                }
                let middle = SIMD2<Double>.polar(radius: 1, angle: a0 + sweep / 2)
                let at = vertex + middle * (radius + sizes.gap + sizes.text * 0.75)
                let justification: TextJustification
                if abs(middle.x) < 0.3 {
                    justification = middle.y > 0 ? .bottomCenter : .topCenter
                } else {
                    justification = middle.x > 0 ? .middleLeft : .middleRight
                }
                place(at - middle * (sizes.text * 0.75), angle: 0, justification: justification)
            }

            /// The direction of a line being drawn: the angle from +X at its start, with a short horizontal
            /// reference line.
            mutating func direction(_ start: SIMD2<Double>, _ end: SIMD2<Double>, label: SIMD2<Double>) {
                guard let u = (end - start).normalized else {
                    place(label, angle: 0, justification: .middleCenter)
                    return
                }
                let length = (end - start).length
                var radius = (label - start).length
                if radius < 3 * sizes.text {
                    radius = Swift.max(3 * sizes.text, length * 0.3)
                }
                let x = SIMD2<Double>(1, 0)
                let ccw = u.y >= 0
                let from = ccw ? x : u
                let to = ccw ? u : x
                arcDimension(start, from: from, to: to, radius: radius, reaches: [(x, 0), (u, length)])
            }
        }
    }
}

extension CAD.Document {
    /// What a dimension constraint measures, or nil when it is not a dimension or its geometry is missing.
    public func dimensionMeasurement(of constraint: CAD.Constraint) -> CAD.DimensionMeasurement? {
        let refs = constraint.refs
        func point(_ id: CAD.ID) -> SIMD2<Double>? {
            if let p = position(of: id) {
                return p
            }
            if case .point(let p)? = modelSpace.entities[id]?.curve {
                return position(of: p)
            }
            return nil
        }
        func line(_ id: CAD.ID) -> (SIMD2<Double>, SIMD2<Double>)? {
            guard case let .line(s, e)? = modelSpace.entities[id]?.curve,
                  let a = position(of: s), let b = position(of: e) else {
                return nil
            }
            return (a, b)
        }
        func round(_ id: CAD.ID) -> (SIMD2<Double>, Double)? {
            switch modelSpace.entities[id]?.curve {
            case let .circle(c, r)?:
                return position(of: c).map { ($0, r) }
            case let .arc(c, s, _, _)?:
                guard let center = position(of: c), let start = position(of: s) else {
                    return nil
                }
                return (center, center.distance(to: start))
            default:
                return nil
            }
        }
        /// Two points: the ends of one line, two points, or a point and its foot on a line.
        func pair() -> (SIMD2<Double>, SIMD2<Double>)? {
            if refs.count == 1 {
                return line(refs[0])
            }
            guard refs.count == 2 else {
                return nil
            }
            if let a = point(refs[0]), let b = point(refs[1]) {
                return (a, b)
            }
            if let p = point(refs[0]), let l = line(refs[1]) {
                return (p, Self.foot(of: p, on: l))
            }
            if let l = line(refs[0]), let p = point(refs[1]) {
                return (Self.foot(of: p, on: l), p)
            }
            return nil
        }
        switch constraint.kind {
        case .distance:
            return pair().map { .aligned($0.0, $0.1) }
        case .horizontalDistance:
            return pair().map { .horizontal($0.0, $0.1) }
        case .verticalDistance:
            return pair().map { .vertical($0.0, $0.1) }
        case .radius:
            return refs.first.flatMap(round).map { .radius(center: $0.0, radius: $0.1) }
        case .diameter:
            return refs.first.flatMap(round).map { .diameter(center: $0.0, radius: $0.1) }
        case .angle:
            guard refs.count == 2, let a = line(refs[0]), let b = line(refs[1]) else {
                return nil
            }
            return .angle(first: a, second: b)
        default:
            return nil
        }
    }

    private static func foot(of p: SIMD2<Double>, on l: (SIMD2<Double>, SIMD2<Double>)) -> SIMD2<Double> {
        let d = l.1 - l.0
        let lengthSquared = d.dot(d)
        guard lengthSquared > 0 else {
            return l.0
        }
        return l.0 + d * ((p - l.0).dot(d) / lengthSquared)
    }

    /// Whether everything a constraint refers to is drawn (not hidden, not on a hidden or frozen layer).
    func isShown(_ constraint: CAD.Constraint) -> Bool {
        for r in constraint.refs {
            if let entity = modelSpace.entities[r] {
                guard entity.isVisible, let layer = tables.layers[entity.layer], !layer.isHidden, !layer.isFrozen else {
                    return false
                }
            } else if modelSpace.points[r] != nil {
                // A point is shown when an object that is drawn uses it, or when no object uses it.
                let users = modelSpace.entities.values.filter { $0.curve.pointIDs.contains(r) }
                if !users.isEmpty && !users.contains(where: { e in
                    e.isVisible && (tables.layers[e.layer].map { !$0.isHidden && !$0.isFrozen } ?? false)
                }) {
                    return false
                }
            }
        }
        return true
    }

    /// The dimension annotations of the drawing: one graphic for every dimension constraint whose geometry is
    /// drawn, in ascending ID order. Driving dimensions and driven (reference) ones are both included.
    public func dimensionGraphics(style: CAD.DimensionStyle = .standard,
                                  pixelSize: Double = 1,
                                  only: Set<CAD.ID>? = nil) -> [CAD.DimensionGraphic] {
        var out: [CAD.DimensionGraphic] = []
        let ids = (only.map { Array($0) } ?? Array(modelSpace.constraints.keys)).sorted()
        for id in ids {
            guard let c = modelSpace.constraints[id], c.kind.isDimension, let d = c.dimension,
                  isShown(c), let measurement = dimensionMeasurement(of: c) else {
                continue
            }
            out.append(CAD.DimensionLayout.graphic(measurement,
                                                   kind: c.kind,
                                                   value: d.value,
                                                   label: d.labelPosition,
                                                   isDriving: d.isDriving,
                                                   expression: d.expression,
                                                   constraint: id,
                                                   units: header.units,
                                                   style: style,
                                                   pixelSize: pixelSize))
        }
        return out
    }

    /// The dimension whose label or lines are within `aperture` model units of `point`; labels win over lines,
    /// and of several, the one made last. Nil when there is none.
    public func pickDimension(at point: SIMD2<Double>,
                              aperture: Double,
                              style: CAD.DimensionStyle = .standard,
                              pixelSize: Double = 1) -> CAD.ID? {
        let graphics = dimensionGraphics(style: style, pixelSize: pixelSize)
        if let onLabel = graphics.last(where: { $0.label.boxContains(point, tolerance: aperture) }) {
            return onLabel.constraint
        }
        return graphics.last(where: { $0.contains(point, tolerance: aperture) })?.constraint
    }
}

extension CAD.Snapshot {
    /// The dimension annotations of the drawing (see `CAD.Document.dimensionGraphics`).
    public func dimensionGraphics(style: CAD.DimensionStyle = .standard,
                                  pixelSize: Double = 1) -> [CAD.DimensionGraphic] {
        document.dimensionGraphics(style: style, pixelSize: pixelSize)
    }

    /// The dimensions as a render batch: `dimensions` runs of lines (extension and dimension lines, arrow
    /// outlines and text) and `triangles` that fill the arrowheads. Entity runs are empty.
    public func dimensionBatch(style: CAD.DimensionStyle = .standard,
                               pixelSize: Double = 1,
                               origin: SIMD2<Double> = .zero) -> CAD.RenderBatch {
        var batch = CAD.RenderBatch(origin: origin, pixelSize: pixelSize)
        for graphic in document.dimensionGraphics(style: style, pixelSize: pixelSize) {
            batch.append(graphic)
        }
        return batch
    }

    /// The dimension at a point, within `aperture` screen pixels: its label, or one of its lines.
    public func pickDimension(at point: SIMD2<Double>,
                              aperture: Double = CAD.defaultPickAperture,
                              pixelSize: Double = 1,
                              style: CAD.DimensionStyle = .standard) -> CAD.ID? {
        guard pixelSize > 0, pixelSize.isFinite, aperture >= 0, aperture.isFinite else {
            return nil
        }
        return document.pickDimension(at: point, aperture: aperture * pixelSize, style: style, pixelSize: pixelSize)
    }
}
