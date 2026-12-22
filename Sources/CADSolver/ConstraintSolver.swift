import CADModel

/// The constraint solver sits behind this protocol so the implementation (our own `CAD.NewtonSolver`,
/// PlaneGCS, SolveSpace or D-Cubed) can be swapped without touching the commands (step S.1).
///
/// A solver sees the document as points, curves and constraints, and answers two questions:
/// - `solve`: where must the points (and circle radii) go so every driving constraint holds? It starts from
///   the current geometry and moves things as little as it can, so shapes do not flip after a small edit.
///   Only the connected groups of constraints that touch `changed` are solved.
/// - `drag`: points are pulled toward places (a drag with the mouse); where does everything go?
/// - `analyze`: how many degrees of freedom are left, and which objects are fully constrained?
///
/// A solver never changes the document; the session turns a `SolveResult` into operations of the
/// running transaction, so a refusal leaves the document unchanged.
public protocol ConstraintSolver: Sendable {
    /// Solves the constraint groups that touch `changed` (IDs of points, entities and constraints; nil
    /// solves every group). `held` lists what the command has just placed: points (their position) and
    /// circles (their radius). The solver keeps them where they are when it can, and moves them only
    /// when the constraints cannot be met otherwise.
    ///
    /// `previous` is the document before the command: FIXED keeps points (and circle radii) where they
    /// were there, so a command cannot move fixed geometry. Nil uses `document` itself.
    ///
    /// Throws `CAD.SolverError` when the constraints conflict, are redundant, or cannot be solved, naming
    /// the constraints concerned.
    func solve(_ document: CAD.Document,
               previous: CAD.Document?,
               changed: Set<CAD.ID>?,
               held: Set<CAD.ID>) throws -> CAD.SolveResult

    /// Pulls the points in `targets` toward their places, from the geometry as it is (step 9.7). The
    /// points end exactly there when the constraints allow it, and everything tied to them moves as little
    /// as it can; otherwise they stop at the nearest place the constraints allow. FIXED holds where things
    /// are in `document`. Never refused because a target cannot be reached; throws only when the
    /// constraints cannot be solved at all. The result includes the dragged points.
    ///
    /// Nil when the solver has no drag of its own: the caller then moves the points and calls `solve`
    /// with them held, which gives the same kind of answer, more slowly.
    func drag(_ document: CAD.Document, targets: [CAD.ID: SIMD2<Double>]) throws -> CAD.SolveResult?

    /// Degrees of freedom and the status of every entity, for the geometry as it is.
    func analyze(_ document: CAD.Document) -> CAD.ConstraintAnalysis
}

extension ConstraintSolver {
    public func drag(_ document: CAD.Document, targets: [CAD.ID: SIMD2<Double>]) throws -> CAD.SolveResult? {
        nil
    }
}

extension CAD {
    /// What a solve changes. Only values that differ from the document are listed.
    public struct SolveResult: Sendable, Equatable {
        /// New positions of points.
        public var points: [ID: SIMD2<Double>]
        /// New radii of circle entities.
        public var radii: [ID: Double]
        /// New measured values of driven dimensions.
        public var drivenValues: [ID: Double]
        /// The constraints that were solved, in ID order.
        public var solvedConstraints: [ID]

        public init(points: [ID: SIMD2<Double>] = [:],
                    radii: [ID: Double] = [:],
                    drivenValues: [ID: Double] = [:],
                    solvedConstraints: [ID] = []) {
            self.points = points
            self.radii = radii
            self.drivenValues = drivenValues
            self.solvedConstraints = solvedConstraints
        }

        public var isEmpty: Bool {
            points.isEmpty && radii.isEmpty && drivenValues.isEmpty
        }

        /// The operations that apply this result to `document`, in a fixed order: points, circles, then
        /// driven dimensions, each by ascending ID.
        public func operations(in document: Document) -> [Operation] {
            var ops: [Operation] = []
            for id in points.keys.sorted() {
                ops.append(.movePoint(id: id, to: points[id]!))
            }
            for id in radii.keys.sorted() {
                guard var entity = document.modelSpace.entities[id],
                      case let .circle(center, _) = entity.curve else {
                    continue
                }
                entity.curve = .circle(center: center, radius: radii[id]!)
                ops.append(.setEntity(id: id, entity))
            }
            for id in drivenValues.keys.sorted() {
                guard var constraint = document.modelSpace.constraints[id], constraint.dimension != nil else {
                    continue
                }
                constraint.dimension!.value = drivenValues[id]!
                ops.append(.setConstraint(id: id, constraint))
            }
            return ops
        }
    }

    /// Why a solve was refused. `constraints` is the set concerned, in ID order: for a conflict, the
    /// smallest set found that cannot all hold together; for redundancy, a set in which one constraint
    /// says again what the others already say.
    public struct SolverError: Error, Sendable, Equatable, CustomStringConvertible {
        public enum Kind: String, Sendable {
            /// The constraints cannot all hold at once.
            case conflicting
            /// They can hold, but one of them is not needed (it would over-constrain the geometry).
            case redundant
            /// A constraint refers to something the solver cannot use (a path, a spline, the wrong kind of curve).
            case unsupported
        }

        public var kind: Kind
        public var constraints: [ID]
        public var message: String

        public init(_ kind: Kind, constraints: [ID], message: String) {
            self.kind = kind
            self.constraints = constraints
            self.message = message
        }

        public var description: String {
            message
        }
    }

    /// The degrees of freedom left in a document, and which entities are fully constrained.
    public struct ConstraintAnalysis: Sendable, Equatable {
        public enum Status: String, Sendable {
            /// Nothing about the entity can change without breaking a constraint.
            case fullyConstrained
            /// It can still move or change size.
            case underConstrained
        }

        /// One connected set of constraints and the entities whose points they hold.
        public struct Group: Sendable, Equatable {
            public var constraints: [ID]
            public var entities: [ID]
            public var degreesOfFreedom: Int
        }

        /// The degrees of freedom of all geometry: 2 per point and 1 per circle radius, less what the
        /// constraints (and the arcs, whose ends are equally far from their center) take away.
        public var degreesOfFreedom: Int
        /// The status of every entity that the solver understands (raw records are left out).
        public var status: [ID: Status]
        /// Groups that hold at least one constraint, ordered by their first constraint.
        public var groups: [Group]
        /// Constraints the solver cannot use, with the reason. They are not solved.
        public var unsupported: [ID: String]

        public init(degreesOfFreedom: Int = 0,
                    status: [ID: Status] = [:],
                    groups: [Group] = [],
                    unsupported: [ID: String] = [:]) {
            self.degreesOfFreedom = degreesOfFreedom
            self.status = status
            self.groups = groups
            self.unsupported = unsupported
        }

        public var fullyConstrained: Set<ID> {
            Set(status.filter { $0.value == .fullyConstrained }.keys)
        }

        public var underConstrained: Set<ID> {
            Set(status.filter { $0.value == .underConstrained }.keys)
        }
    }
}

extension CAD.Snapshot {
    /// Degrees of freedom and entity status of this revision.
    public func constraintAnalysis(using solver: any ConstraintSolver = CAD.NewtonSolver()) -> CAD.ConstraintAnalysis {
        solver.analyze(document)
    }
}
