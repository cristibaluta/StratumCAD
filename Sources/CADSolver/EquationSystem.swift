import CADGeometry
import CADModel
import Foundation

/// One unknown of the system: a coordinate of a point, or the radius of a circle entity.
enum SolverVariable: Hashable {
    case x(CAD.ID)
    case y(CAD.ID)
    case radius(CAD.ID)
}

/// One equation `f(x) = 0`. Lengths are in mm and angles in radians, so residuals are comparable.
struct SolverEquation {
    enum Owner: Hashable {
        case constraint(CAD.ID)
        /// The ends of an arc are equally far from its center. Part of the geometry, never blamed.
        case arc(CAD.ID)
        /// Keeps something the command just placed where it is (see `ConstraintSolver.solve`).
        case hold
    }

    var owner: Owner
    /// Indices of the variables `f` reads.
    var variables: [Int]
    var f: ([Double]) -> Double
}

/// A driven dimension's measurement.
struct SolverMeasure {
    var variables: [Int]
    var f: ([Double]) -> Double
}

/// The whole document as unknowns and equations: one equation set per driving constraint, one equation
/// per arc, and a measurement per driven dimension. Constraints it cannot use are listed in `problems`.
struct EquationSystem {
    private(set) var variables: [SolverVariable] = []
    private(set) var index: [SolverVariable: Int] = [:]
    /// The current value of each variable.
    private(set) var start: [Double] = []
    private(set) var equations: [SolverEquation] = []
    private(set) var measures: [CAD.ID: SolverMeasure] = [:]
    private(set) var problems: [CAD.ID: String] = [:]

    private let document: CAD.Document
    /// The document before the command: FIXED holds things where they were there.
    private let previous: CAD.Document?

    /// An empty system over `document`, for `measurement(of:)`.
    init(measuring document: CAD.Document) {
        self.document = document
        self.previous = nil
    }

    /// What the dimension `c` measures on the geometry as it is now.
    mutating func measurement(of c: CAD.Constraint) throws -> Double {
        let refs = c.refs.map { ref($0) }
        for r in refs {
            if case .other(let message) = r {
                throw CAD.ModelError(.invalidConstraint, message)
            }
        }
        do {
            return try measure(c, refs).f(start)
        } catch let error as BuildError {
            throw CAD.ModelError(.invalidConstraint, error.message)
        }
    }

    /// An empty system over `document`, for `residual(of:)`. FIXED is judged against `previous`.
    init(checking document: CAD.Document, previous: CAD.Document?) {
        self.document = document
        self.previous = previous
    }

    /// The largest residual of the equations of `c` on the geometry as it is now: 0 when it holds. Driven
    /// dimensions make no equations, so they always hold.
    mutating func residual(of c: CAD.Constraint) throws -> Double {
        let first = equations.count
        do {
            try add(0, c)
        } catch let error as BuildError {
            throw CAD.ModelError(.invalidConstraint, error.message)
        }
        var worst = 0.0
        for e in equations[first...] {
            worst = Swift.max(worst, abs(e.f(start)))
        }
        return worst
    }

    init(_ document: CAD.Document, previous: CAD.Document? = nil) {
        self.document = document
        self.previous = previous
        let space = document.modelSpace
        for id in space.entities.keys.sorted() {
            if case let .arc(c, s, e, _) = space.entities[id]!.curve {
                let arc = roundOfArc(id, center: c, start: s, end: e)
                let end = arc.end!
                let center = arc.center
                equations.append(SolverEquation(owner: .arc(id), variables: arc.variables + end.variables) { x in
                    arc.radius(x) - center.at(x).distance(to: end.at(x))
                })
            }
        }
        for id in space.constraints.keys.sorted() {
            do {
                try add(id, space.constraints[id]!)
            } catch let error as BuildError {
                problems[id] = error.message
            } catch {
                problems[id] = "\(error)"
            }
        }
    }

    // MARK: terms

    struct PointTerm {
        let ix: Int
        let iy: Int
        let id: CAD.ID

        var variables: [Int] {
            [ix, iy]
        }

        func at(_ x: [Double]) -> SIMD2<Double> {
            SIMD2(x[ix], x[iy])
        }
    }

    struct LineTerm {
        let a: PointTerm
        let b: PointTerm

        var variables: [Int] {
            a.variables + b.variables
        }

        func direction(_ x: [Double]) -> SIMD2<Double> {
            b.at(x) - a.at(x)
        }

        /// Signed distance of `p` from the infinite line, positive on the left.
        func signedDistance(_ p: SIMD2<Double>, _ x: [Double]) -> Double {
            let d = direction(x)
            let length = d.length
            guard length > 0 else {
                return p.distance(to: a.at(x))
            }
            return d.cross(p - a.at(x)) / length
        }
    }

    /// A circle or an arc: a center and a radius, which is a variable for a circle and the distance to
    /// the start point for an arc.
    struct RoundTerm {
        let center: PointTerm
        let radiusIndex: Int?
        let start: PointTerm?
        /// The entity, and for an arc its end point.
        let entity: CAD.ID
        let end: PointTerm?

        var variables: [Int] {
            var out = center.variables
            if let radiusIndex {
                out.append(radiusIndex)
            }
            if let start {
                out += start.variables
            }
            return out
        }

        func radius(_ x: [Double]) -> Double {
            if let radiusIndex {
                return x[radiusIndex]
            }
            return center.at(x).distance(to: start!.at(x))
        }
    }

    private struct BuildError: Error {
        let message: String
    }

    private mutating func variable(_ v: SolverVariable, _ value: Double) -> Int {
        if let i = index[v] {
            return i
        }
        let i = variables.count
        variables.append(v)
        index[v] = i
        start.append(value)
        return i
    }

    private mutating func point(_ id: CAD.ID) -> PointTerm {
        let p = document.position(of: id) ?? .zero
        return PointTerm(ix: variable(.x(id), p.x), iy: variable(.y(id), p.y), id: id)
    }

    private mutating func roundOfArc(_ entity: CAD.ID, center: CAD.ID, start: CAD.ID, end: CAD.ID) -> RoundTerm {
        RoundTerm(center: point(center), radiusIndex: nil, start: point(start), entity: entity, end: point(end))
    }

    // MARK: references

    private enum Ref {
        case point(PointTerm, CAD.ID)
        case line(LineTerm, CAD.ID)
        case round(RoundTerm)
        case other(String)
    }

    private mutating func ref(_ id: CAD.ID) -> Ref {
        let space = document.modelSpace
        if space.points[id] != nil {
            return .point(point(id), id)
        }
        if space.paths[id] != nil {
            return .other("#\(id) is a polyline path; name one of its segments")
        }
        guard let entity = space.entities[id] else {
            return .other("#\(id) does not exist")
        }
        switch entity.curve {
        case .point(let p):
            return .point(point(p), p)
        case let .line(s, e):
            return .line(LineTerm(a: point(s), b: point(e)), id)
        case let .circle(c, r):
            return .round(RoundTerm(center: point(c),
                                    radiusIndex: variable(.radius(id), r),
                                    start: nil,
                                    entity: id,
                                    end: nil))
        case let .arc(c, s, e, _):
            return .round(roundOfArc(id, center: c, start: s, end: e))
        case .spline:
            return .other("#\(id) is a spline, which constraints cannot use yet (only its fit points)")
        case .text:
            return .other("#\(id) is text, which constraints cannot use (only its insertion point)")
        case .raw:
            return .other("#\(id) is a record the library does not understand")
        }
    }

    private func fail(_ c: CAD.Constraint, _ what: String) -> BuildError {
        BuildError(message: "\(c.kind.rawValue) needs \(what)")
    }

    // MARK: equations

    private mutating func eq(_ id: CAD.ID, _ variables: [Int], _ f: @escaping ([Double]) -> Double) {
        equations.append(SolverEquation(owner: .constraint(id), variables: variables, f: f))
    }

    private mutating func add(_ id: CAD.ID, _ c: CAD.Constraint) throws {
        let refs = c.refs.map { ref($0) }
        for r in refs {
            if case .other(let message) = r {
                throw BuildError(message: message)
            }
        }

        if c.kind.isDimension {
            let measure = try self.measure(c, refs)
            guard let d = c.dimension else {
                throw fail(c, "a value")
            }
            if d.isDriving {
                let value = d.value
                if c.kind == .angle {
                    eq(id, measure.variables) { x in
                        CAD.signedAngle(measure.f(x) - value)
                    }
                } else {
                    eq(id, measure.variables) { x in
                        measure.f(x) - value
                    }
                }
            } else {
                measures[id] = measure
            }
            return
        }

        switch (c.kind, refs.count) {
        case (.coincident, 2):
            switch (refs[0], refs[1]) {
            case let (.point(p, _), .point(q, _)):
                eq(id, p.variables + q.variables) { x in p.at(x).x - q.at(x).x }
                eq(id, p.variables + q.variables) { x in p.at(x).y - q.at(x).y }
            case let (.point(p, _), .line(l, _)), let (.line(l, _), .point(p, _)):
                eq(id, p.variables + l.variables) { x in l.signedDistance(p.at(x), x) }
            case let (.point(p, _), .round(r)), let (.round(r), .point(p, _)):
                eq(id, p.variables + r.variables) { x in p.at(x).distance(to: r.center.at(x)) - r.radius(x) }
            default:
                throw fail(c, "two points, or a point and a line, circle or arc")
            }

        case (.horizontal, 1), (.vertical, 1):
            // A line: its angle, so the line keeps its length and cannot satisfy the constraint by shrinking
            // to nothing. It turns to the nearer of the two directions.
            guard case let .line(l, _) = refs[0] else {
                throw fail(c, "a line or two points")
            }
            let axis: SIMD2<Double> = c.kind == .horizontal ? SIMD2(1, 0) : SIMD2(0, 1)
            let target = Self.nearest(Self.angle(from: axis, to: l.direction(start)), [0, Double.pi])
            eq(id, l.variables) { x in
                CAD.signedAngle(Self.angle(from: axis, to: l.direction(x)) - target)
            }

        case (.horizontal, _), (.vertical, _):
            let horizontal = c.kind == .horizontal
            let (p, q) = try pair(c, refs)
            eq(id, p.variables + q.variables) { x in
                horizontal ? q.at(x).y - p.at(x).y : q.at(x).x - p.at(x).x
            }

        case (.parallel, 2), (.perpendicular, 2):
            // The angle between the lines, which has a slope everywhere (a sine or cosine would be flat at
            // the start when two parallel lines are made perpendicular). The nearer target is kept.
            guard case let .line(l1, _) = refs[0], case let .line(l2, _) = refs[1] else {
                throw fail(c, "two lines")
            }
            let targets = c.kind == .parallel ? [0, Double.pi] : [Double.pi / 2, -Double.pi / 2]
            let target = Self.nearest(Self.angle(from: l1.direction(start), to: l2.direction(start)), targets)
            eq(id, l1.variables + l2.variables) { x in
                CAD.signedAngle(Self.angle(from: l1.direction(x), to: l2.direction(x)) - target)
            }

        case (.tangent, 2):
            switch (refs[0], refs[1]) {
            case let (.line(l, _), .round(r)), let (.round(r), .line(l, _)):
                // An arc that ends on a point of the line (a fillet): its center lies on the normal through
                // that point. (The distance form below has no slope there: the distance from the center to
                // the line can never exceed the radius when the arc's end is on the line.)
                let lineEnds = [l.a.id, l.b.id]
                if let shared = [r.start, r.end].compactMap({ $0 }).first(where: { lineEnds.contains($0.id) }) {
                    eq(id, l.variables + r.center.variables + shared.variables) { x in
                        let d = l.direction(x)
                        return d.dot(r.center.at(x) - shared.at(x)) / Swift.max(d.length, 1e-300)
                    }
                    break
                }
                // Stay on the side of the line the circle is on now.
                let side: Double = l.signedDistance(r.center.at(start), start) < 0 ? -1 : 1
                eq(id, l.variables + r.variables) { x in
                    l.signedDistance(r.center.at(x), x) - side * r.radius(x)
                }
            case let (.round(r1), .round(r2)):
                // Touching from outside or inside, whichever is nearer now.
                let d0 = r1.center.at(start).distance(to: r2.center.at(start))
                let a0 = r1.radius(start), b0 = r2.radius(start)
                let outside = abs(d0 - (a0 + b0)) <= abs(d0 - abs(a0 - b0))
                let sign: Double = a0 >= b0 ? 1 : -1
                eq(id, r1.variables + r2.variables) { x in
                    let d = r1.center.at(x).distance(to: r2.center.at(x))
                    return outside ? d - (r1.radius(x) + r2.radius(x)) : d - sign * (r1.radius(x) - r2.radius(x))
                }
            default:
                throw fail(c, "a line and a circle or arc, or two circles or arcs")
            }

        case (.concentric, 2):
            guard case let .round(r1) = refs[0], case let .round(r2) = refs[1] else {
                throw fail(c, "two circles or arcs")
            }
            let p = r1.center, q = r2.center
            eq(id, p.variables + q.variables) { x in p.at(x).x - q.at(x).x }
            eq(id, p.variables + q.variables) { x in p.at(x).y - q.at(x).y }

        case (.equal, 2):
            switch (refs[0], refs[1]) {
            case let (.line(l1, _), .line(l2, _)):
                eq(id, l1.variables + l2.variables) { x in l1.direction(x).length - l2.direction(x).length }
            case let (.round(r1), .round(r2)):
                eq(id, r1.variables + r2.variables) { x in r1.radius(x) - r2.radius(x) }
            default:
                throw fail(c, "two lines, or two circles or arcs")
            }

        case (.midpoint, 2):
            switch (refs[0], refs[1]) {
            case let (.point(p, _), .line(l, _)), let (.line(l, _), .point(p, _)):
                eq(id, p.variables + l.variables) { x in p.at(x).x - (l.a.at(x).x + l.b.at(x).x) / 2 }
                eq(id, p.variables + l.variables) { x in p.at(x).y - (l.a.at(x).y + l.b.at(x).y) / 2 }
            default:
                throw fail(c, "a point and a line")
            }

        case (.symmetric, 3):
            guard case let .point(p, _) = refs[0], case let .point(q, _) = refs[1], case let .line(l, _) = refs[2] else {
                throw fail(c, "two points and the line they are symmetric about")
            }
            let vars = p.variables + q.variables + l.variables
            eq(id, vars) { x in l.signedDistance((p.at(x) + q.at(x)) / 2, x) }
            eq(id, vars) { x in
                let d = l.direction(x)
                return d.dot(q.at(x) - p.at(x)) / Swift.max(d.length, 1e-300)
            }

        case (.collinear, 2):
            guard case let .line(l1, _) = refs[0], case let .line(l2, _) = refs[1] else {
                throw fail(c, "two lines")
            }
            eq(id, l1.variables + l2.variables) { x in l1.signedDistance(l2.a.at(x), x) }
            eq(id, l1.variables + l2.variables) { x in l1.signedDistance(l2.b.at(x), x) }

        case (.fixed, 1):
            try addFixed(id, c, refs[0])

        default:
            throw fail(c, "\(c.kind.allowedRefCounts) references")
        }
    }

    /// The signed angle from `a` to `b`, in (-π, π].
    static func angle(from a: SIMD2<Double>, to b: SIMD2<Double>) -> Double {
        atan2(a.cross(b), a.dot(b))
    }

    /// The target nearest to `angle` (a target of π also stands for -π).
    static func nearest(_ angle: Double, _ targets: [Double]) -> Double {
        targets.min { abs(CAD.signedAngle(angle - $0)) < abs(CAD.signedAngle(angle - $1)) } ?? 0
    }

    /// Two points for HORIZONTAL and VERTICAL: the ends of one line, or two points.
    private func pair(_ c: CAD.Constraint, _ refs: [Ref]) throws -> (PointTerm, PointTerm) {
        if refs.count == 1, case let .line(l, _) = refs[0] {
            return (l.a, l.b)
        }
        if refs.count == 2, case let .point(p, _) = refs[0], case let .point(q, _) = refs[1] {
            return (p, q)
        }
        throw fail(c, "a line or two points")
    }

    private mutating func hold(_ id: CAD.ID, _ p: PointTerm) {
        let anchor = previous?.position(of: p.id) ?? SIMD2(start[p.ix], start[p.iy])
        let x0 = anchor.x, y0 = anchor.y
        eq(id, [p.ix]) { x in x[p.ix] - x0 }
        eq(id, [p.iy]) { x in x[p.iy] - y0 }
    }

    private mutating func addFixed(_ id: CAD.ID, _ c: CAD.Constraint, _ r: Ref) throws {
        switch r {
        case let .point(p, _):
            hold(id, p)
        case let .line(l, _):
            hold(id, l.a)
            hold(id, l.b)
        case let .round(round):
            hold(id, round.center)
            if let ri = round.radiusIndex {
                var r0 = start[ri]
                if case let .circle(_, r)? = previous?.modelSpace.entities[round.entity]?.curve {
                    r0 = r
                }
                eq(id, [ri]) { x in x[ri] - r0 }
            } else if let s = round.start, let e = round.end {
                // The arc's own equation keeps the end on the circle: fix the start, and the direction of the end.
                hold(id, s)
                let c = round.center
                let e0 = previous?.position(of: e.id) ?? e.at(start)
                let c0 = previous?.position(of: c.id) ?? c.at(start)
                let u0 = (e0 - c0).normalized ?? SIMD2(1, 0)
                eq(id, c.variables + e.variables) { x in
                    let v = e.at(x) - c.at(x)
                    return u0.cross(v) / Swift.max(v.length, 1e-300)
                }
            }
        default:
            throw fail(c, "a point, line, circle or arc")
        }
    }

    /// What a dimension measures, in mm or radians.
    private func measure(_ c: CAD.Constraint, _ refs: [Ref]) throws -> SolverMeasure {
        switch c.kind {
        case .distance:
            switch (refs.count, refs.first, refs.last) {
            case let (1, .line(l, _)?, _):
                return SolverMeasure(variables: l.variables) { x in l.direction(x).length }
            case let (2, .point(p, _)?, .point(q, _)?):
                return SolverMeasure(variables: p.variables + q.variables) { x in p.at(x).distance(to: q.at(x)) }
            case let (2, .point(p, _)?, .line(l, _)?), let (2, .line(l, _)?, .point(p, _)?):
                return SolverMeasure(variables: p.variables + l.variables) { x in abs(l.signedDistance(p.at(x), x)) }
            default:
                throw fail(c, "a line, two points, or a point and a line")
            }
        case .horizontalDistance, .verticalDistance:
            let horizontal = c.kind == .horizontalDistance
            let (p, q) = try pair(c, refs)
            return SolverMeasure(variables: p.variables + q.variables) { x in
                horizontal ? q.at(x).x - p.at(x).x : q.at(x).y - p.at(x).y
            }
        case .angle:
            guard refs.count == 2, case let .line(l1, _) = refs[0], case let .line(l2, _) = refs[1] else {
                throw fail(c, "two lines")
            }
            return SolverMeasure(variables: l1.variables + l2.variables) { x in
                let d1 = l1.direction(x), d2 = l2.direction(x)
                return atan2(d1.cross(d2), d1.dot(d2))
            }
        case .radius, .diameter:
            guard refs.count == 1, case let .round(r) = refs[0] else {
                throw fail(c, "a circle or arc")
            }
            let factor: Double = c.kind == .diameter ? 2 : 1
            return SolverMeasure(variables: r.variables) { x in factor * r.radius(x) }
        default:
            throw fail(c, "a dimension")
        }
    }
}
