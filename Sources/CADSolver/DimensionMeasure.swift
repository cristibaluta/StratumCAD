import CADModel

extension CAD {
    /// What a dimension measures on the geometry as it is, without solving anything (step 9.3).
    public enum DimensionMeasure {
        /// The value of the dimension `constraint` (its own value is ignored) on `document`, in mm or
        /// radians, with the signs the solver uses: an angle is counterclockwise from the first line to the
        /// second, in (-π, π]; a horizontal or vertical distance is the second point minus the first (the
        /// end of a line minus its start). Throws `ModelError` when the references do not fit the kind.
        public static func value(of constraint: CAD.Constraint, in document: CAD.Document) throws -> Double {
            guard constraint.kind.isDimension else {
                throw CAD.ModelError(.invalidConstraint, "\(constraint.kind.rawValue) is not a dimension")
            }
            var system = EquationSystem(measuring: document)
            return try system.measurement(of: constraint)
        }
    }
}
