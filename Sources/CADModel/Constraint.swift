extension CAD {
    /// Constraints and dimensions, stored by reference to IDs. `CADSolver` solves them (step 9.1).
    public struct Constraint: Sendable, Equatable {
        public enum Kind: String, Sendable, Codable, CaseIterable {
            // geometric
            case coincident, horizontal, vertical, parallel, perpendicular, tangent
            case concentric, equal, midpoint, symmetric, collinear, fixed
            // dimensions
            case distance, horizontalDistance, verticalDistance, angle, radius, diameter

            public var isDimension: Bool {
                switch self {
                case .distance, .horizontalDistance, .verticalDistance, .angle, .radius, .diameter: return true
                default: return false
                }
            }

            /// How many referenced objects the constraint takes.
            public var allowedRefCounts: ClosedRange<Int> {
                switch self {
                case .fixed, .radius, .diameter: return 1...1
                case .horizontal, .vertical, .distance, .horizontalDistance, .verticalDistance: return 1...2
                case .symmetric: return 3...3
                default: return 2...2
                }
            }
        }

        /// Extra data of a dimension.
        public struct Dimension: Sendable, Equatable {
            /// Value in mm or radians. Always kept up to date, also when driven by an expression.
            public var value: Double
            /// Expression or parameter name the value comes from, e.g. `pocket_w / 2`.
            public var expression: String?
            /// Driving dimensions control the geometry; driven ones report it.
            public var isDriving: Bool
            /// Where the label sits.
            public var labelPosition: SIMD2<Double>

            public init(value: Double,
                        expression: String? = nil,
                        isDriving: Bool = true,
                        labelPosition: SIMD2<Double> = .zero) {
                self.value = value
                self.expression = expression
                self.isDriving = isDriving
                self.labelPosition = labelPosition
            }
        }

        public var kind: Kind
        /// IDs of the points, entities or paths it applies to.
        public var refs: [ID]
        public var dimension: Dimension?

        public init(_ kind: Kind, refs: [ID], dimension: Dimension? = nil) {
            self.kind = kind
            self.refs = refs
            self.dimension = dimension
        }

        /// Checks everything that can be checked without the document: reference count,
        /// distinct references, and that dimensions (and only dimensions) carry a valid value.
        public func validateShape() throws {
            let range = kind.allowedRefCounts
            guard range.contains(refs.count) else {
                let expected = range.lowerBound == range.upperBound
                    ? String(range.lowerBound)
                    : String(range.lowerBound) + " or " + String(range.upperBound)
                throw ModelError(.invalidConstraint,
                                 kind.rawValue + " takes " + expected + " reference(s), got " + String(refs.count))
            }
            guard Set(refs).count == refs.count else {
                throw ModelError(.invalidConstraint, "\(kind.rawValue) references the same object twice")
            }
            if kind.isDimension {
                guard let d = dimension else {
                    throw ModelError(.invalidConstraint, "\(kind.rawValue) needs a dimension value")
                }
                guard d.value.isFinite, d.labelPosition.x.isFinite, d.labelPosition.y.isFinite else {
                    throw ModelError(.invalidValue, "dimension values must be finite")
                }
                switch kind {
                case .radius, .diameter:
                    guard d.value > 0 else {
                        throw ModelError(.invalidValue, "\(kind.rawValue) must be positive, got \(d.value)")
                    }
                case .distance:
                    guard d.value >= 0 else {
                        throw ModelError(.invalidValue, "distance must not be negative, got \(d.value)")
                    }
                default:
                    break
                }
                if let x = d.expression, x.allSatisfy({ $0.isWhitespace }) {
                    throw ModelError(.invalidValue, "dimension expression is empty")
                }
            } else if dimension != nil {
                throw ModelError(.invalidConstraint, "\(kind.rawValue) is not a dimension and takes no value")
            }
        }
    }
}
