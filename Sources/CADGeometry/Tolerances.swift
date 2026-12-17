extension CAD {
    /// All named tolerances, in one place. Stored in the document header (spec "Tolerances").
    public struct Tolerances: Sendable, Equatable, Codable {
        /// Two points closer than this are the same point (mm).
        public var join: Double
        /// Maximum chord error when approximating curves with line segments (mm).
        public var curve: Double
        /// Two angles closer than this are equal (radians).
        public var angle: Double

        public init(join: Double = 0.001, curve: Double = 0.01, angle: Double = 1e-9) {
            precondition(join > 0 && curve > 0 && angle > 0, "tolerances must be positive")
            self.join = join
            self.curve = curve
            self.angle = angle
        }

        /// Proposed starting values; to be checked against machine accuracy.
        public static let standard = Tolerances()

        /// True when the two points are within the join tolerance of each other.
        public func coincide(_ a: SIMD2<Double>, _ b: SIMD2<Double>) -> Bool {
            a.isApproximatelyEqual(to: b, tolerance: join)
        }

        /// True when the two angles are equal within the angle tolerance, across the 2π wrap.
        public func equalAngles(_ a: Double, _ b: Double) -> Bool {
            abs(CAD.signedAngle(b - a)) <= angle
        }
    }
}
