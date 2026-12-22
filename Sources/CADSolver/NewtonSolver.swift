import CADGeometry
import CADModel

extension CAD {
    /// The solver of version 1, written in Swift: a damped Newton (Levenberg–Marquardt) method that takes
    /// the smallest step that satisfies the equations, so geometry moves as little as possible and keeps
    /// its shape. Degrees of freedom and redundancy come from the rank of the Jacobian.
    ///
    /// It supports every geometric constraint and dimension of step 1.6 on points, lines, circles and
    /// arcs. Constraints on paths and splines are reported as unsupported.
    public struct NewtonSolver: ConstraintSolver {
        /// Largest number of Newton steps per solve.
        public var maxIterations: Int
        /// A residual below this (mm or radians, scaled up for very large coordinates) counts as met.
        public var tolerance: Double

        public init(maxIterations: Int = 100, tolerance: Double = 1e-10) {
            self.maxIterations = maxIterations
            self.tolerance = tolerance
        }

        // MARK: solve

        public func solve(_ document: Document,
                          previous: Document?,
                          changed: Set<ID>?,
                          held: Set<ID>) throws -> SolveResult {
            let system = EquationSystem(document, previous: previous)
            if let changed {
                for id in changed.sorted() {
                    if let problem = system.problems[id] {
                        throw SolverError(.unsupported,
                                          constraints: [id],
                                          message: "constraint #\(id) cannot be solved: \(problem)")
                    }
                }
            }

            var x = system.start
            var solved: [ID] = []
            for group in Groups(system).all where group.hasConstraint {
                if let changed, !group.touches(changed, system: system, document: document) {
                    continue
                }
                try solveGroup(group, system: system, held: held, x: &x)
                solved += group.constraints
            }

            var result = SolveResult(solvedConstraints: solved.sorted())
            var moved = Set<ID>()
            for (i, v) in system.variables.enumerated() where x[i] != system.start[i] {
                switch v {
                case .x(let id), .y(let id): moved.insert(id)
                case .radius(let id): result.radii[id] = x[i]
                }
            }
            for id in moved {
                result.points[id] = SIMD2(x[system.index[.x(id)]!], x[system.index[.y(id)]!])
            }
            for (id, measure) in system.measures {
                let value = measure.f(x)
                if let old = document.modelSpace.constraints[id]?.dimension?.value, value.isFinite, old != value {
                    if abs(old - value) > 1e-12 * Swift.max(1, abs(value)) {
                        result.drivenValues[id] = value
                    }
                }
            }
            return result
        }

        private func tolerance(for x: [Double]) -> Double {
            let scale = x.reduce(1) { Swift.max($0, abs($1)) }
            return tolerance * scale
        }

        private func solveGroup(_ group: Groups.Group,
                                system: EquationSystem,
                                held: Set<ID>,
                                x: inout [Double]) throws {
            let equations = group.equations.map { system.equations[$0] }
            let start = x

            // First try to keep what the command just placed where it is.
            var holds: [SolverEquation] = []
            for i in group.variables {
                let keep: Bool
                switch system.variables[i] {
                case .x(let id), .y(let id), .radius(let id): keep = held.contains(id)
                }
                if keep {
                    let target = start[i]
                    holds.append(SolverEquation(owner: .hold, variables: [i]) { v in v[i] - target })
                }
            }
            if !holds.isEmpty {
                var trial = start
                if run(equations + holds, variables: group.variables, x: &trial) {
                    try checkRedundancy(equations, variables: group.variables, x: trial)
                    x = trial
                    return
                }
            }
            var trial = start
            if run(equations, variables: group.variables, x: &trial) {
                try checkRedundancy(equations, variables: group.variables, x: trial)
                x = trial
                return
            }
            throw conflict(equations, variables: group.variables, start: start, system: system)
        }

        /// Damped Newton with the minimum-norm step. Returns true when every residual is within tolerance.
        func run(_ equations: [SolverEquation], variables: [Int], x: inout [Double]) -> Bool {
            let local = Dictionary(uniqueKeysWithValues: variables.enumerated().map { ($1, $0) })
            let tol = tolerance(for: x)
            var lambda = 1e-12
            var f = equations.map { $0.f(x) }
            for _ in 0..<maxIterations {
                if f.allSatisfy({ abs($0) <= tol && $0.isFinite }) {
                    return true
                }
                let norm = f.reduce(0) { $0 + $1 * $1 }
                guard norm.isFinite else {
                    return false
                }
                let jacobian = Self.jacobian(equations, local: local, count: variables.count, x: x)
                let a = Matrix.multiplyTransposed(jacobian)
                var improved = false
                for _ in 0..<12 {
                    var damped = a
                    for i in 0..<damped.count {
                        damped[i][i] += lambda * Swift.max(1, damped[i][i])
                    }
                    guard let y = Matrix.solve(damped, f) else {
                        lambda *= 10
                        continue
                    }
                    var trial = x
                    for (k, global) in variables.enumerated() {
                        var step = 0.0
                        for r in 0..<jacobian.count {
                            step += jacobian[r][k] * y[r]
                        }
                        trial[global] -= step
                    }
                    let tf = equations.map { $0.f(trial) }
                    let tnorm = tf.reduce(0) { $0 + $1 * $1 }
                    if tnorm.isFinite, tnorm < norm {
                        x = trial
                        f = tf
                        lambda = Swift.max(lambda / 10, 1e-15)
                        improved = true
                        break
                    }
                    lambda *= 10
                }
                if !improved {
                    break
                }
            }
            return f.allSatisfy { abs($0) <= tol && $0.isFinite }
        }

        /// Central differences, one row per equation and one column per variable of the group.
        static func jacobian(_ equations: [SolverEquation],
                             local: [Int: Int],
                             count: Int,
                             x: [Double]) -> [[Double]] {
            var scratch = x
            var rows: [[Double]] = []
            rows.reserveCapacity(equations.count)
            for e in equations {
                var row = [Double](repeating: 0, count: count)
                for v in Set(e.variables) {
                    guard let k = local[v] else {
                        continue
                    }
                    let h = 1e-7 * Swift.max(1, abs(x[v]))
                    scratch[v] = x[v] + h
                    let up = e.f(scratch)
                    scratch[v] = x[v] - h
                    let down = e.f(scratch)
                    scratch[v] = x[v]
                    row[k] = (up - down) / (2 * h)
                }
                rows.append(row)
            }
            return rows
        }

        // MARK: conflicts and redundancy

        private func constraintIDs(_ equations: [SolverEquation]) -> [ID] {
            var out: [ID] = []
            for e in equations {
                if case .constraint(let id) = e.owner, out.last != id {
                    out.append(id)
                }
            }
            return out
        }

        private func subset(_ equations: [SolverEquation], keeping ids: Set<ID>) -> [SolverEquation] {
            equations.filter { e in
                switch e.owner {
                case .constraint(let id): return ids.contains(id)
                case .arc, .hold: return true
                }
            }
        }

        private func names(_ ids: [ID]) -> String {
            let parts = ids.map { "#\($0)" }
            guard parts.count > 1 else {
                return parts.first ?? ""
            }
            return parts.dropLast().joined(separator: ", ") + " and " + parts.last!
        }

        /// Adds the constraints one by one (oldest first) until they can no longer be met: the last one
        /// added is the culprit. Then drops every earlier one that is not needed for the conflict, so what
        /// is left is a smallest set that cannot hold together.
        private func conflict(_ equations: [SolverEquation],
                              variables: [Int],
                              start: [Double],
                              system: EquationSystem) -> SolverError {
            let ids = constraintIDs(equations)
            func solvable(_ keep: Set<ID>) -> Bool {
                var trial = start
                return run(subset(equations, keeping: keep), variables: variables, x: &trial)
            }
            var culprit = ids.last!
            var prefix = Set<ID>()
            for id in ids {
                prefix.insert(id)
                if !solvable(prefix) {
                    culprit = id
                    break
                }
            }
            var set = ids.filter { prefix.contains($0) }
            for id in set.reversed() where id != culprit {
                let without = Set(set).subtracting([id])
                if !solvable(without) {
                    set.removeAll { $0 == id }
                }
            }
            let message: String
            if set.count == 1 {
                message = "constraint #\(culprit) cannot be met by the geometry it refers to; nothing was changed"
            } else {
                message = "the constraints \(names(set)) conflict: they cannot all hold at once; nothing was changed"
            }
            return SolverError(.conflicting, constraints: set, message: message)
        }

        /// Refuses constraints that say again what others already say: their rows of the Jacobian depend on
        /// the rows before them.
        private func checkRedundancy(_ equations: [SolverEquation], variables: [Int], x: [Double]) throws {
            let local = Dictionary(uniqueKeysWithValues: variables.enumerated().map { ($1, $0) })
            // Arcs first, so a constraint is blamed, never the geometry.
            let ordered = equations.filter { if case .arc = $0.owner { return true } else { return false } }
                + equations.filter { if case .constraint = $0.owner { return true } else { return false } }
            let rows = Self.jacobian(ordered, local: local, count: variables.count, x: x)
            guard let firstDependent = Matrix.rowBasis(rows).dependent.first else {
                return
            }
            guard case .constraint(let culprit) = ordered[firstDependent].owner else {
                return
            }
            func redundant(_ keep: Set<ID>) -> Bool {
                let indices = ordered.indices.filter { i in
                    switch ordered[i].owner {
                    case .constraint(let id): return keep.contains(id)
                    default: return true
                    }
                }
                return !Matrix.rowBasis(indices.map { rows[$0] }).dependent.isEmpty
            }
            let ids = constraintIDs(ordered)
            var set = Array(ids.prefix { $0 != culprit }) + [culprit]
            for id in set.reversed() where id != culprit {
                let without = Set(set).subtracting([id])
                if redundant(without) {
                    set.removeAll { $0 == id }
                }
            }
            let others = set.filter { $0 != culprit }
            let message: String
            if others.isEmpty {
                message = "constraint #\(culprit) says the same thing twice; nothing was changed"
            } else {
                message = "constraint #\(culprit) is not needed: \(names(others)) \(others.count == 1 ? "already fixes" : "already fix") what it fixes, so it would over-constrain the geometry; nothing was changed"
            }
            throw SolverError(.redundant, constraints: set.sorted(), message: message)
        }

        // MARK: analysis

        public func analyze(_ document: Document) -> ConstraintAnalysis {
            let system = EquationSystem(document)
            var analysis = ConstraintAnalysis(unsupported: system.problems)
            var determined = Set<Int>()
            var groupOf: [Int: Int] = [:]
            var freedom = 0
            var groups: [ConstraintAnalysis.Group] = []

            for group in Groups(system).all {
                let equations = group.equations.map { system.equations[$0] }
                let local = Dictionary(uniqueKeysWithValues: group.variables.enumerated().map { ($1, $0) })
                let rows = Self.jacobian(equations, local: local, count: group.variables.count, x: system.start)
                let basis = Matrix.rowBasis(rows).basis
                let dof = group.variables.count - basis.count
                freedom += dof
                for (k, v) in group.variables.enumerated() {
                    groupOf[v] = groups.count
                    let weight = basis.reduce(0) { $0 + $1[k] * $1[k] }
                    if weight > 1 - 1e-6 {
                        determined.insert(v)
                    }
                }
                if group.hasConstraint {
                    groups.append(ConstraintAnalysis.Group(constraints: group.constraints,
                                                           entities: [],
                                                           degreesOfFreedom: dof))
                } else {
                    groups.append(ConstraintAnalysis.Group(constraints: [], entities: [], degreesOfFreedom: dof))
                }
            }

            // Every point that an entity uses has two unknowns, every circle one more.
            var counted = Set<SolverVariable>()
            let space = document.modelSpace
            for id in space.entities.keys.sorted() {
                let entity = space.entities[id]!
                var variables: [SolverVariable] = []
                switch entity.curve {
                case .raw:
                    continue
                case .circle:
                    variables.append(.radius(id))
                default:
                    break
                }
                for p in entity.curve.pointIDs {
                    variables += [.x(p), .y(p)]
                }
                var full = true
                var inGroups = Set<Int>()
                for v in variables {
                    if let i = system.index[v] {
                        if !determined.contains(i) {
                            full = false
                        }
                        if let g = groupOf[i] {
                            inGroups.insert(g)
                        }
                    } else {
                        full = false
                        if counted.insert(v).inserted {
                            freedom += 1
                        }
                    }
                }
                analysis.status[id] = full ? .fullyConstrained : .underConstrained
                for g in inGroups {
                    groups[g].entities.append(id)
                }
            }
            analysis.degreesOfFreedom = freedom
            analysis.groups = groups.filter { !$0.constraints.isEmpty }
                .sorted { ($0.constraints.first ?? 0) < ($1.constraints.first ?? 0) }
            return analysis
        }
    }
}

// MARK: - Groups

/// Connected sets of variables and the equations that join them.
struct Groups {
    struct Group {
        var variables: [Int] = []
        var equations: [Int] = []
        var constraints: [CAD.ID] = []

        var hasConstraint: Bool {
            !constraints.isEmpty
        }

        /// True when the group holds a changed constraint, or a variable of a changed point or entity.
        func touches(_ changed: Set<CAD.ID>, system: EquationSystem, document: CAD.Document) -> Bool {
            if constraints.contains(where: { changed.contains($0) }) {
                return true
            }
            var ids = Set<CAD.ID>()
            for id in changed {
                if let entity = document.modelSpace.entities[id] {
                    ids.formUnion(entity.curve.pointIDs)
                    ids.insert(id)
                } else {
                    ids.insert(id)
                }
            }
            for v in variables {
                switch system.variables[v] {
                case .x(let id), .y(let id), .radius(let id):
                    if ids.contains(id) {
                        return true
                    }
                }
            }
            return false
        }
    }

    let all: [Group]

    init(_ system: EquationSystem) {
        var parent = Array(0..<system.variables.count)
        func find(_ i: Int) -> Int {
            var i = i
            while parent[i] != i {
                parent[i] = parent[parent[i]]
                i = parent[i]
            }
            return i
        }
        for e in system.equations {
            guard let first = e.variables.first else {
                continue
            }
            for v in e.variables.dropFirst() {
                let a = find(first), b = find(v)
                if a != b {
                    parent[b] = a
                }
            }
        }
        var byRoot: [Int: Group] = [:]
        var order: [Int] = []
        for v in 0..<system.variables.count {
            let r = find(v)
            if byRoot[r] == nil {
                byRoot[r] = Group()
                order.append(r)
            }
            byRoot[r]!.variables.append(v)
        }
        for (i, e) in system.equations.enumerated() {
            guard let first = e.variables.first else {
                continue
            }
            let r = find(first)
            byRoot[r]!.equations.append(i)
            if case .constraint(let id) = e.owner, byRoot[r]!.constraints.last != id {
                byRoot[r]!.constraints.append(id)
            }
        }
        all = order.map { byRoot[$0]! }
    }
}

// MARK: - Dense linear algebra

enum Matrix {
    /// `J Jᵀ`.
    static func multiplyTransposed(_ j: [[Double]]) -> [[Double]] {
        let m = j.count
        var out = [[Double]](repeating: [Double](repeating: 0, count: m), count: m)
        for r in 0..<m {
            for c in r..<m {
                var s = 0.0
                for k in 0..<j[r].count {
                    s += j[r][k] * j[c][k]
                }
                out[r][c] = s
                out[c][r] = s
            }
        }
        return out
    }

    /// Solves `a y = b` by Gaussian elimination with partial pivoting; nil when `a` is singular.
    static func solve(_ a: [[Double]], _ b: [Double]) -> [Double]? {
        let n = b.count
        var m = a
        var y = b
        for col in 0..<n {
            var pivot = col
            for r in (col + 1)..<Swift.max(col + 1, n) where abs(m[r][col]) > abs(m[pivot][col]) {
                pivot = r
            }
            guard abs(m[pivot][col]) > 1e-300 else {
                return nil
            }
            if pivot != col {
                m.swapAt(pivot, col)
                y.swapAt(pivot, col)
            }
            for r in (col + 1)..<Swift.max(col + 1, n) {
                let factor = m[r][col] / m[col][col]
                if factor == 0 {
                    continue
                }
                for c in col..<n {
                    m[r][c] -= factor * m[col][c]
                }
                y[r] -= factor * y[col]
            }
        }
        var out = [Double](repeating: 0, count: n)
        for r in stride(from: n - 1, through: 0, by: -1) {
            var s = y[r]
            for c in (r + 1)..<Swift.max(r + 1, n) {
                s -= m[r][c] * out[c]
            }
            out[r] = s / m[r][r]
        }
        return out.allSatisfy { $0.isFinite } ? out : nil
    }

    /// An orthonormal basis of the row space (modified Gram–Schmidt, rows taken in order), and the rows
    /// that depend on the rows before them.
    static func rowBasis(_ rows: [[Double]], tolerance: Double = 1e-7) -> (basis: [[Double]], dependent: [Int]) {
        var basis: [[Double]] = []
        var dependent: [Int] = []
        for (i, row) in rows.enumerated() {
            let norm = row.reduce(0) { $0 + $1 * $1 }.squareRoot()
            guard norm > 1e-12 else {
                dependent.append(i)
                continue
            }
            var v = row.map { $0 / norm }
            for _ in 0..<2 {
                for b in basis {
                    var d = 0.0
                    for k in 0..<v.count {
                        d += v[k] * b[k]
                    }
                    for k in 0..<v.count {
                        v[k] -= d * b[k]
                    }
                }
            }
            let rest = v.reduce(0) { $0 + $1 * $1 }.squareRoot()
            if rest < tolerance {
                dependent.append(i)
            } else {
                basis.append(v.map { $0 / rest })
            }
        }
        return (basis, dependent)
    }
}
