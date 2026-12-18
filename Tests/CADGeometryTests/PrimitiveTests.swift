import XCTest
@testable import CADGeometry

final class PrimitiveTests: XCTestCase {
    let acc = 1e-12

    func assertPoint(_ p: SIMD2<Double>, _ x: Double, _ y: Double, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(p.x, x, accuracy: acc, file: file, line: line)
        XCTAssertEqual(p.y, y, accuracy: acc, file: file, line: line)
    }

    // MARK: lines

    func testLine() {
        let l = CAD.Primitive.line(start: [0, 0], end: [3, 4])
        XCTAssertEqual(l.length, 5, accuracy: acc)
        XCTAssertEqual(l.bounds, CAD.Bounds(min: [0, 0], max: [3, 4]))
        assertPoint(l.point(at: 0.5), 1.5, 2)
        let n = l.nearest(to: [4, 0])
        XCTAssertEqual(n.parameter, 0.48, accuracy: acc)
        XCTAssertEqual(n.distance, 3.2, accuracy: acc)
    }

    func testLineNearestClampsToEnds() {
        let l = CAD.Primitive.line(start: [0, 0], end: [10, 0])
        XCTAssertEqual(l.nearest(to: [-5, 3]).parameter, 0)
        XCTAssertEqual(l.nearest(to: [15, 3]).parameter, 1)
        XCTAssertEqual(l.nearest(to: [15, 3]).distance, (25.0 + 9.0).squareRoot(), accuracy: acc)
    }

    func testTinyLine() {
        let l = CAD.Primitive.line(start: [1, 1], end: [1, 1])
        XCTAssertEqual(l.length, 0)
        let n = l.nearest(to: [4, 5])
        XCTAssertEqual(n.parameter, 0)
        XCTAssertEqual(n.distance, 5, accuracy: acc)
        let tiny = CAD.Primitive.line(start: [0, 0], end: [1e-9, 0])
        XCTAssertEqual(tiny.nearest(to: [1, 0]).parameter, 1)
    }

    // MARK: circles

    func testCircle() {
        let c = CAD.Primitive.circle(center: [1, 1], radius: 2)
        XCTAssertEqual(c.length, 4 * .pi, accuracy: acc)
        XCTAssertEqual(c.bounds, CAD.Bounds(min: [-1, -1], max: [3, 3]))
        assertPoint(c.point(at: 0.25), 1, 3)
        let n = c.nearest(to: [1, 10])
        assertPoint(n.point, 1, 3)
        XCTAssertEqual(n.distance, 7, accuracy: acc)
        XCTAssertEqual(n.parameter, 0.25, accuracy: acc)
    }

    func testCircleNearestFromCenter() {
        let n = CAD.Primitive.circle(center: [0, 0], radius: 2).nearest(to: [0, 0])
        XCTAssertEqual(n.distance, 2, accuracy: acc)
    }

    // MARK: arcs

    func testQuarterArcCCW() {
        let a = CAD.Primitive.arc(center: [0, 0], radius: 1, startAngle: 0, sweep: .pi / 2)
        XCTAssertEqual(a.length, .pi / 2, accuracy: acc)
        let b = a.bounds
        XCTAssertEqual(b.min.x, 0, accuracy: acc)
        XCTAssertEqual(b.min.y, 0, accuracy: acc)
        XCTAssertEqual(b.max.x, 1, accuracy: acc)
        XCTAssertEqual(b.max.y, 1, accuracy: acc)
        let n = a.nearest(to: [2, 2])
        XCTAssertEqual(n.parameter, 0.5, accuracy: acc)
        assertPoint(n.point, 0.5.squareRoot(), 0.5.squareRoot())
    }

    func testArcNearestOutsideRangeUsesEndpoint() {
        let a = CAD.Primitive.arc(center: [0, 0], radius: 1, startAngle: 0, sweep: .pi / 2)
        let n = a.nearest(to: [-1, 0])
        XCTAssertEqual(n.parameter, 1)
        assertPoint(n.point, 0, 1)
        XCTAssertEqual(a.nearest(to: [1, -1]).parameter, 0)
    }

    func testClockwiseArc() {
        // from (0,1) clockwise to (1,0)
        let a = CAD.Primitive.arc(center: [0, 0], radius: 1, startAngle: .pi / 2, sweep: -.pi / 2)
        assertPoint(a.point(at: 0), 0, 1)
        assertPoint(a.point(at: 1), 1, 0)
        XCTAssertEqual(a.nearest(to: [2, 2]).parameter, 0.5, accuracy: acc)
        XCTAssertEqual(a.nearest(to: [2, 0.0001]).parameter, 1, accuracy: 1e-3)
        XCTAssertEqual(a.bounds.max.x, 1, accuracy: acc)
        XCTAssertEqual(a.bounds.min.x, 0, accuracy: acc)
    }

    func testThreeQuarterArcBoundsIncludeExtremes() {
        let a = CAD.Primitive.arc(center: [0, 0], radius: 1, startAngle: 0, sweep: 1.5 * .pi)
        let b = a.bounds
        XCTAssertEqual(b.min.x, -1, accuracy: acc)
        XCTAssertEqual(b.min.y, -1, accuracy: acc)
        XCTAssertEqual(b.max.x, 1, accuracy: acc)
        XCTAssertEqual(b.max.y, 1, accuracy: acc)
    }

    func testArcCrossingZeroAngle() {
        // from -45 degrees to +45 degrees: includes the +X extreme only
        let a = CAD.Primitive.arc(center: [0, 0], radius: 2, startAngle: -.pi / 4, sweep: .pi / 2)
        XCTAssertEqual(a.bounds.max.x, 2, accuracy: acc)
        XCTAssertEqual(a.bounds.max.y, 2 * 0.5.squareRoot(), accuracy: acc)
        XCTAssertEqual(a.bounds.min.x, 2 * 0.5.squareRoot(), accuracy: acc)
    }

    func testArcNearestFromCenter() {
        let a = CAD.Primitive.arc(center: [0, 0], radius: 1, startAngle: 0, sweep: 1)
        XCTAssertEqual(a.nearest(to: [0, 0]).distance, 1, accuracy: acc)
    }

    // MARK: point, bounds

    func testPointPrimitive() {
        let p = CAD.Primitive.point([2, 3])
        XCTAssertEqual(p.length, 0)
        XCTAssertEqual(p.bounds, CAD.Bounds([2, 3]))
        XCTAssertEqual(p.nearest(to: [5, 7]).distance, 5, accuracy: acc)
    }

    func testBoundsUnionAndContains() {
        let a = CAD.Bounds(min: [0, 0], max: [1, 1]), b = CAD.Bounds(min: [2, -1], max: [3, 0])
        XCTAssertEqual(a.union(b), CAD.Bounds(min: [0, -1], max: [3, 1]))
        XCTAssertTrue(a.contains([1, 1]))
        XCTAssertFalse(a.contains([1.1, 1]))
        XCTAssertTrue(a.contains([1.1, 1], tolerance: 0.2))
    }

    func testLargeCoordinates() {
        let l = CAD.Primitive.line(start: [1e9, 1e9], end: [1e9 + 3, 1e9 + 4])
        XCTAssertEqual(l.length, 5, accuracy: 1e-6)
        XCTAssertEqual(l.nearest(to: [1e9 + 3, 1e9 + 4]).parameter, 1, accuracy: 1e-9)
    }
}
