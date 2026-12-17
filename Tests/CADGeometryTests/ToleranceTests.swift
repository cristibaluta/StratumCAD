import XCTest
@testable import CADGeometry

final class ToleranceTests: XCTestCase {
    func testStandardValues() {
        let t = CAD.Tolerances.standard
        XCTAssertEqual(t.join, 0.001)
        XCTAssertEqual(t.curve, 0.01)
        XCTAssertGreaterThan(t.angle, 0)
    }

    func testCoincide() {
        let t = CAD.Tolerances.standard
        XCTAssertTrue(t.coincide([0, 0], [0.0005, 0]))
        XCTAssertTrue(t.coincide([0, 0], [0.001, 0]))      // exactly on the tolerance
        XCTAssertFalse(t.coincide([0, 0], [0.0011, 0]))
    }

    func testCoincideAtLargeCoordinates() {
        let t = CAD.Tolerances.standard
        let base = SIMD2<Double>(1e9, -1e9)
        XCTAssertTrue(t.coincide(base, base + [0.0005, 0.0005]))
        XCTAssertFalse(t.coincide(base, base + [0.01, 0]))
    }

    func testEqualAnglesAcrossWrap() {
        let t = CAD.Tolerances.standard
        XCTAssertTrue(t.equalAngles(0, 2 * .pi))
        XCTAssertTrue(t.equalAngles(-.pi, .pi))
        XCTAssertTrue(t.equalAngles(0.1, 0.1 + 4 * .pi))
        XCTAssertFalse(t.equalAngles(0, 0.001))
    }

    func testCodableRoundTrip() throws {
        let t = CAD.Tolerances(join: 0.002, curve: 0.05, angle: 1e-6)
        let data = try JSONEncoder().encode(t)
        XCTAssertEqual(try JSONDecoder().decode(CAD.Tolerances.self, from: data), t)
    }
}
