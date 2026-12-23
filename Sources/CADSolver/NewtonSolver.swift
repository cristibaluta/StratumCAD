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
                // Redundancy is a property of the constraints: a group whose constraints did not change
                // (a drag, step 9.7) was checked when they were added.
                let checks = changed.map { c in group.constraints.contains { c.contains($0) } } ?? true
                try solveGroup(group, system: system, held: held, checkingRedundancy: checks, x: &x)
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

        // MARK: drag

        /// Starts from the geometry as it is, where the constraints hold, and adds equations that hold the
        /// dragged points at their targets. The minimum-norm Newton step then moves along what the
        /// constraints allow: a fully sized shape only moves, and a free one stretches as little as it can.
        /// When the targets cannot all be met, the least-squares compromise between targets and
        /// constraints is taken back onto the constraints, which puts the points at the nearest place
        /// they can go. Only the groups that hold a dragged point are solved; a point in no group goes to
        /// its target.
        public func drag(_ document: Document, targets: [ID: SIMD2<Double>]) throws -> SolveResult? {
            let system = EquationSystem(document, previous: document)
            var x = system.start
            var solved: [ID] = []
            var placed = Set<ID>()
            for group in Groups(system).all where group.hasConstraint {
                func holds() -> [SolverEquation] {
                    var out: [SolverEquation] = []
                    for i in group.variables {
                        switch system.variables[i] {
                        case .x(let id):
                            if let t = targets[id] {
                                out.append(SolverEquation(owner: .hold, variables: [i]) { v in v[i] - t.x })
                            }
                        case .y(let id):
                            if let t = targets[id] {
                                out.append(SolverEquation(owner: .hold, variables: [i]) { v in v[i] - t.y })
                            }
                        case .radius:
                            break
                        }
                    }
                    return out
                }
                let firm = holds()
                for i in group.variables {
                    if case .x(let id) = system.variables[i], targets[id] != nil {
                        placed.insert(id)
                    }
                }
                guard !firm.isEmpty else {
                    continue
                }
                if let problem = group.constraints.lazy.compactMap({ system.problems[$0] }).first {
                    throw SolverError(.unsupported, constraints: group.constraints, message: problem)
                }
                let equations = group.equations.map { system.equations[$0] }
                var trial = x
                if !run(equations + firm, variables: group.variables, x: &trial) {
                    // Out of reach: from the dragged points at their targets, the smallest change that meets
                    // the constraints, which takes a point straight back to the nearest place it may be.
                    // Failing that, everything stays where it was.
                    trial = x
                    for i in group.variables {
                        switch system.variables[i] {
                        case .x(let id):
                            trial[i] = targets[id]?.x ?? trial[i]
                        case .y(let id):
                            trial[i] = targets[id]?.y ?? trial[i]
                        case .radius:
                            break
                        }
                    }
                    if !run(equations, variables: group.variables, x: &trial) {
                        trial = x
                        guard run(equations, variables: group.variables, x: &trial) else {
                            throw conflict(equations, variables: group.variables, start: x, system: system)
                        }
                    }
                }
                x = trial
                solved += group.constraints
            }

            var result = SolveResult(solvedConstraints: solved.sorted())
            for (id, target) in targets where !placed.contains(id) {
                if document.position(of: id) != target {
                    result.points[id] = target
                }
            }
            // Rounding noise (a fixed point "moved" by 1e-22) is not a move.
            var moved = Set<ID>()
            for (i, v) in system.variables.enumerated()
                where abs(x[i] - system.start[i]) > 1e-12 * Swift.max(1, abs(system.start[i])) {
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
                if let old = document.modelSpace.constraints[id]?.dimension?.value, value.isFinite,
                   abs(old - value) > 1e-12 * Swift.max(1, abs(value)) {
                    result.drivenValues[id] = value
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
                                checkingRedundancy: Bool,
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
                    if checkingRedundancy {
                        try checkRedundancy(equations, variables: group.variables, x: trial)
                    }
                    x = trial
                    return
                }
            }
            var trial = start
            if run(equations, variables: group.variables, x: &trial) {
                if checkingRedundancy {
                    try checkRedundancy(equations, variables: group.variables, x: trial)
                }
                x = trial
                return
            }
            throw conflict(equations, variables: group.variables, start: start, system: system)
        }

        /// Damped Newton with the minimum-norm step. Returns true when every residual is within tolerance.
        ///
        /// The step is `Jᵀ y` with `(J Jᵀ + λ D) y = f`. Every equation reads a few variables, so `J` is kept
        /// as sparse rows and `J Jᵀ` is built from the rows that share a variable; the damped system is
        /// solved by Cholesky on one flat array (step 9.7: a drag update must fit in a frame).
        func run(_ equations: [SolverEquation], variables: [Int], x: inout [Double]) -> Bool {
            let local = Dictionary(uniqueKeysWithValues: variables.enumerated().map { ($1, $0) })
            let tol = tolerance(for: x)
            let m = equations.count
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
                let rows = Self.sparseJacobian(equations, local: local, x: x)
                let a = SparseRow.normalMatrix(rows, columns: variables.count)
                var improved = false
                for _ in 0..<12 {
                    var damped = a
                    for i in 0..<m {
                        damped[i * m + i] += lambda * Swift.max(1, a[i * m + i])
                    }
                    guard let y = Matrix.choleskySolve(&damped, size: m, f) else {
                        lambda *= 10
                        continue
                    }
                    var trial = x
                    for (r, row) in rows.enumerated() where y[r] != 0 {
                        for (k, column) in row.columns.enumerated() {
                            trial[variables[column]] -= row.values[k] * y[r]
                        }
                    }
                    let tf = equations.map { $0.f(trial) }
                    let tnorm = tf.reduce(0) { $0 + $1 * $1 }
                    if tnorm.isFinite, tnorm < norm {
                        x = trial
                        f = tf
                        lambda = Swift.max(lambda / 10, 1e-15)
                        // Barely better: a least-squares point of equations that cannot all hold.
                        improved = norm - tnorm > 1e-12 * norm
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

        /// Central differences, as sparse rows: only the columns of the variables each equation reads.
        static func sparseJacobian(_ equations: [SolverEquation], local: [Int: Int], x: [Double]) -> [SparseRow] {
            var scratch = x
            var rows: [SparseRow] = []
            rows.reserveCapacity(equations.count)
            for e in equations {
                var row = SparseRow()
                var seen = Set<Int>()
                for v in e.variables where seen.insert(v).inserted {
                    guard let k = local[v] else {
                        continue
                    }
                    let h = 1e-7 * Swift.max(1, abs(x[v]))
                    scratch[v] = x[v] + h
                    let up = e.f(scratch)
                    scratch[v] = x[v] - h
                    let down = e.f(scratch)
                    scratch[v] = x[v]
                    let value = (up - down) / (2 * h)
                    if value != 0 {
                        row.columns.append(k)
                        row.values.append(value)
                    }
                }
                rows.append(row)
            }
            return rows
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
                message = "constraint #\(culprit) would over-constrain the geometry: with \(names(others)) it fixes the same thing twice; nothing was changed"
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
                case .raw, .text:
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

// MARK: - Sparse rows

/// One row of a Jacobian: the columns it has values in, and those values.
struct SparseRow {
    var columns: [Int] = []
    var values: [Double] = []

    /// `J Jᵀ` as a flat row-major array of `rows.count²` values. Only rows that share a column meet, so
    /// the work is the sum over columns of the square of how many rows use them.
    static func normalMatrix(_ rows: [SparseRow], columns: Int) -> [Double] {
        let m = rows.count
        var byColumn = [[(row: Int, value: Double)]](repeating: [], count: columns)
        for (r, row) in rows.enumerated() {
            for (k, c) in row.columns.enumerated() {
                byColumn[c].append((r, row.values[k]))
            }
        }
        var out = [Double](repeating: 0, count: m * m)
        out.withUnsafeMutableBufferPointer { a in
            for entries in byColumn {
                for i in entries.indices {
                    let (r, v) = entries[i]
                    for j in i..<entries.count {
                        let (s, w) = entries[j]
                        a[r * m + s] += v * w
                        if r != s {
                            a[s * m + r] += v * w
                        }
                    }
                }
            }
        }
        return out
    }
}

// MARK: - Dense linear algebra

enum Matrix {
    /// Solves `a y = b` for a symmetric positive definite `a` (flat, row-major, `size²` values) by
    /// Cholesky; `a` is overwritten. Nil when `a` is not positive definite to working precision.
    static func choleskySolve(_ a: inout [Double], size n: Int, _ b: [Double]) -> [Double]? {
        var y = b
        let ok = a.withUnsafeMutableBufferPointer { l -> Bool in
            for j in 0..<n {
                var d = l[j * n + j]
                for k in 0..<j {
                    d -= l[j * n + k] * l[j * n + k]
                }
                guard d > 1e-300, d.isFinite else {
                    return false
                }
                let root = d.squareRoot()
                l[j * n + j] = root
                for i in (j + 1)..<Swift.max(j + 1, n) {
                    var s = l[i * n + j]
                    for k in 0..<j {
                        s -= l[i * n + k] * l[j * n + k]
                    }
                    l[i * n + j] = s / root
                }
            }
            for i in 0..<n {
                var s = y[i]
                for k in 0..<i {
                    s -= l[i * n + k] * y[k]
                }
                y[i] = s / l[i * n + i]
            }
            for i in stride(from: n - 1, through: 0, by: -1) {
                var s = y[i]
                for k in (i + 1)..<Swift.max(i + 1, n) {
                    s -= l[k * n + i] * y[k]
                }
                y[i] = s / l[i * n + i]
            }
            return true
        }
        guard ok, y.allSatisfy({ $0.isFinite }) else {
            return nil
        }
        return y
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
