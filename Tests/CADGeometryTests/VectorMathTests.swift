import XCTest
@testable import CADGeometry

final class VectorMathTests: XCTestCase {
    func testLengthAndDistance() {
        XCTAssertEqual(SIMD2<Double>(3, 4).length, 5, accuracy: 1e-15)
        XCTAssertEqual(SIMD2<Double>(0, 0).length, 0)
        XCTAssertEqual(SIMD2<Double>(1, 1).distance(to: [4, 5]), 5, accuracy: 1e-15)
    }

    func testLengthDoesNotOverflowOrUnderflow() {
        let big = SIMD2<Double>(3e200, 4e200)
        XCTAssertEqual(big.length / 1e200, 5, accuracy: 1e-12)
        XCTAssertTrue(big.lengthSquared.isInfinite)            // the naive form overflows
        let tiny = SIMD2<Double>(3e-200, 4e-200)
        XCTAssertEqual(tiny.length / 1e-200, 5, accuracy: 1e-12)
    }

    func testLengthNonFinite() {
        XCTAssertTrue(SIMD2<Double>(.infinity, 1).length.isInfinite)
        XCTAssertTrue(SIMD2<Double>(.nan, 1).length.isNaN)
    }

    func testDistanceAtLargeCoordinates() {
        let a = SIMD2<Double>(1e12, 1e12)
        let b = a + [3, 4]
        XCTAssertEqual(a.distance(to: b), 5, accuracy: 1e-3)   // spacing of doubles near 1e12 is ~1e-4
        XCTAssertTrue(a.isApproximatelyEqual(to: a, tolerance: 0))
    }

    func testDotCrossPerpendicular() {
        let a = SIMD2<Double>(1, 0), b = SIMD2<Double>(0, 1)
        XCTAssertEqual(a.dot(b), 0)
        XCTAssertEqual(a.cross(b), 1)
        XCTAssertEqual(b.cross(a), -1)
        XCTAssertEqual(a.perpendicular, b)
    }

    func testNormalized() {
        XCTAssertEqual(SIMD2<Double>(0, 5).normalized, SIMD2(0, 1))
        XCTAssertNil(SIMD2<Double>(0, 0).normalized)
        XCTAssertNotNil(SIMD2<Double>(1e200, 1e200).normalized)
    }

    func testPolarAndAngle() {
        let p = SIMD2<Double>.polar(radius: 2, angle: .pi / 2)
        XCTAssertEqual(p.x, 0, accuracy: 1e-15)
        XCTAssertEqual(p.y, 2, accuracy: 1e-15)
        XCTAssertEqual(SIMD2<Double>(-1, 0).angle, .pi, accuracy: 1e-15)
        XCTAssertEqual(SIMD2<Double>(0, 0).angle, 0)
    }

    func testNormalizedAngle() {
        let cases: [(Double, Double)] = [
            (0, 0), (.pi, .pi), (2 * .pi, 0), (-.pi / 2, 1.5 * .pi),
            (5 * .pi, .pi), (-4 * .pi, 0), (3 * .pi / 2, 3 * .pi / 2),
        ]
        for (input, expected) in cases {
            XCTAssertEqual(CAD.normalizedAngle(input), expected, accuracy: 1e-12, "input \(input)")
        }
    }

    func testNormalizedAngleStaysBelowTwoPi() {
        let r = CAD.normalizedAngle(-1e-20)       // -1e-20 + 2π rounds to exactly 2π
        XCTAssertGreaterThanOrEqual(r, 0)
        XCTAssertLessThan(r, 2 * .pi)
        XCTAssertTrue(CAD.normalizedAngle(.nan).isNaN)
        XCTAssertTrue(CAD.normalizedAngle(.infinity).isNaN)
    }

    func testSignedAngleRange() {
        XCTAssertEqual(CAD.signedAngle(.pi), .pi, accuracy: 1e-15)        // +π included
        XCTAssertEqual(CAD.signedAngle(-.pi), .pi, accuracy: 1e-12)       // -π maps to +π
        XCTAssertEqual(CAD.signedAngle(1.5 * .pi), -.pi / 2, accuracy: 1e-12)
        XCTAssertEqual(CAD.signedAngle(-3 * .pi / 2), .pi / 2, accuracy: 1e-12)
    }

    func testCCWSweep() {
        XCTAssertEqual(CAD.ccwSweep(from: 0, to: .pi / 2), .pi / 2, accuracy: 1e-15)
        XCTAssertEqual(CAD.ccwSweep(from: .pi / 2, to: 0), 1.5 * .pi, accuracy: 1e-12)
        XCTAssertEqual(CAD.ccwSweep(from: 1, to: 1), 0)
    }
}
