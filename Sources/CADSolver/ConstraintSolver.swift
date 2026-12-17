import CADModel

/// The constraint solver sits behind this protocol so the implementation
/// (PlaneGCS, SolveSpace, D-Cubed or our own) can be swapped. Requirements are added in step S.1,
/// against the constraint types of step 1.6.
public protocol ConstraintSolver: Sendable {}
