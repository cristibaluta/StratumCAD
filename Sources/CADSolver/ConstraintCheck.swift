import CADModel

extension CAD {
    /// Whether a constraint holds on the geometry as it is, without solving anything (step 9.6). The modify
    /// commands use it to tell the constraints that a change keeps from those it breaks.
    public enum ConstraintCheck {
        /// The largest residual of `constraint` on `document`, in mm or radians: 0 when it holds exactly.
        /// FIXED is measured against where its points are in `previous` (so it always holds without one);
        /// driven dimensions always hold. Throws `ModelError` when the references do not fit the kind.
        public static func residual(of constraint: CAD.Constraint,
                                    in document: CAD.Document,
                                    previous: CAD.Document? = nil) throws -> Double {
            var system = EquationSystem(checking: document, previous: previous)
            return try system.residual(of: constraint)
        }

        /// True when `constraint` holds within `tolerance` (mm or radians); false when it does not, or when
        /// it cannot be evaluated.
        public static func holds(_ constraint: CAD.Constraint,
                                 in document: CAD.Document,
                                 previous: CAD.Document? = nil,
                                 tolerance: Double = 1e-7) -> Bool {
            guard let r = try? residual(of: constraint, in: document, previous: previous) else {
                return false
            }
            return r <= tolerance
        }
    }
}
