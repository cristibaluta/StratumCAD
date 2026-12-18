import Foundation

// Only stdlib SIMD types are used (no `import simd`), because the `simd` module
// does not exist on Linux. The helpers below replace the few functions we need.

extension SIMD2 where Scalar == Double {
    /// Squared length. Can overflow for coordinates beyond about 1e154; prefer `length`.
    @inlinable public var lengthSquared: Double {
        x * x + y * y
    }

    /// Euclidean length, scaled so it does not overflow or underflow for very large or tiny values.
    public var length: Double {
        guard x.isFinite && y.isFinite else {
            return (x.isNaN || y.isNaN) ? .nan : .infinity
        }
        let m = Swift.max(abs(x), abs(y))
        if m == 0 {
            return 0
        }
        let a = x / m, b = y / m
        return m * (a * a + b * b).squareRoot()
    }

    public func distance(to other: SIMD2<Double>) -> Double {
        (self - other).length
    }

    @inlinable public func dot(_ other: SIMD2<Double>) -> Double {
        x * other.x + y * other.y
    }

    /// 2D cross product (z component of the 3D cross product).
    @inlinable public func cross(_ other: SIMD2<Double>) -> Double {
        x * other.y - y * other.x
    }

    /// Equal when the distance is at most `tolerance`.
    public func isApproximatelyEqual(to other: SIMD2<Double>, tolerance: Double) -> Bool {
        distance(to: other) <= tolerance
    }

    /// Direction angle in radians, in (-π, π]. Zero vector gives 0.
    public var angle: Double {
        atan2(y, x)
    }

    /// Unit vector, or nil when the length is zero or not finite.
    public var normalized: SIMD2<Double>? {
        let l = length
        guard l > 0, l.isFinite else {
            return nil
        }
        return SIMD2(x / l, y / l)
    }

    /// Counter-clockwise perpendicular, same length.
    @inlinable public var perpendicular: SIMD2<Double> {
        SIMD2(-y, x)
    }

    /// Point from polar coordinates (angle in radians, counter-clockwise from +X).
    public static func polar(radius: Double, angle: Double) -> SIMD2<Double> {
        SIMD2(radius * cos(angle), radius * sin(angle))
    }
}

extension CAD {
    /// Angle wrapped into [0, 2π).
    public static func normalizedAngle(_ a: Double) -> Double {
        let twoPi = 2 * Double.pi
        guard a.isFinite else {
            return .nan
        }
        var r = a.truncatingRemainder(dividingBy: twoPi)
        if r < 0 {
            r += twoPi
        }
        if r >= twoPi {
            r = 0
        } // tiny negative input can round up to exactly 2π
        return r
    }

    /// Angle wrapped into (-π, π].
    public static func signedAngle(_ a: Double) -> Double {
        var r = normalizedAngle(a)
        if r > Double.pi {
            r -= 2 * Double.pi
        }
        return r
    }

    /// Counter-clockwise sweep from `start` to `end`, in [0, 2π).
    public static func ccwSweep(from start: Double, to end: Double) -> Double {
        normalizedAngle(end - start)
    }
}
