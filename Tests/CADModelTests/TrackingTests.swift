import XCTest
@testable import CADModel

final class TrackingTests: XCTestCase {

    func testNothingTrackedGivesNothing() {
        XCTAssertNil(CAD.tracking(at: [5, 5], aperture: 1, origins: []))
    }

    func testVerticalAlignmentWithACenter() throws {
        // The cursor is 0.4 to the right of the vertical line through the center (10, 20)
        let result = try XCTUnwrap(CAD.tracking(at: [10.4, 50], aperture: 1, origins: [[10, 20]]))
        XCTAssertEqual(result.point, [10, 50])
        XCTAssertEqual(result.lines, [CAD.TrackingLine(origin: [10, 20], axis: .vertical)])
        XCTAssertEqual(result.distance, 0.4, accuracy: 1e-12)
        XCTAssertFalse(result.isIntersection)
    }

    func testHorizontalAlignmentWithACenter() throws {
        let result = try XCTUnwrap(CAD.tracking(at: [70, 19.7], aperture: 1, origins: [[10, 20]]))
        XCTAssertEqual(result.point, [70, 20])
        XCTAssertEqual(result.lines, [CAD.TrackingLine(origin: [10, 20], axis: .horizontal)])
    }

    func testOutsideTheApertureGivesNothing() {
        XCTAssertNil(CAD.tracking(at: [12, 50], aperture: 1, origins: [[10, 20]]))
    }

    func testCrossingOfTheVerticalOfOneAndTheHorizontalOfAnother() throws {
        // Vertical through the center (10, 20), horizontal through the endpoint (60, 40)
        let result = try XCTUnwrap(CAD.tracking(at: [10.3, 40.2], aperture: 1, origins: [[10, 20], [60, 40]]))
        XCTAssertEqual(result.point, [10, 40])
        XCTAssertTrue(result.isIntersection)
        XCTAssertEqual(result.lines, [CAD.TrackingLine(origin: [10, 20], axis: .vertical),
                                      CAD.TrackingLine(origin: [60, 40], axis: .horizontal)])
    }

    func testACrossingBeatsASingleAlignmentThatIsNearer() throws {
        // 0.1 from the vertical line of (10, 20), but within 1 of the crossing (10, 40) too
        let result = try XCTUnwrap(CAD.tracking(at: [10.1, 40.8], aperture: 1, origins: [[10, 20], [60, 40]]))
        XCTAssertEqual(result.point, [10, 40])
        XCTAssertTrue(result.isIntersection)
    }

    func testAPointDoesNotCrossItself() {
        // Only one origin: its own vertical and horizontal lines cross at the origin, which is an
        // object snap and not a tracking snap
        let result = CAD.tracking(at: [10.2, 20.2], aperture: 1, origins: [[10, 20]])
        XCTAssertEqual(result?.isIntersection, false)
    }

    func testPointsThatAreNotFiniteAreSkipped() throws {
        let result = try XCTUnwrap(CAD.tracking(at: [5, 9], aperture: 1,
                                                origins: [[.nan, 3], [5, .infinity], [5.2, 100]]))
        XCTAssertEqual(result.point, [5.2, 9])
    }

    // MARK: - With the objects of the drawing

    /// A circle of radius 10 around (0, 0), its center tracked.
    func circleDocument() throws -> (doc: CAD.Document, circle: CAD.ID) {
        var doc = CAD.Document()
        let center = doc.addPoint([0, 0])
        let circle = try doc.addEntity(.circle(center: center, radius: 10))
        return (doc, circle)
    }

    func testAlignmentLineSnapsToTheCrossingWithAShapeNearTheCursor() throws {
        let (doc, circle) = try circleDocument()
        // Tracking the point (-30, 0): its horizontal line runs through the circle at (10, 0) and (-10, 0).
        // The cursor is near the right side of the circle and 0.3 above the line.
        let result = try XCTUnwrap(doc.trackingSnap(at: [9.8, 0.3], aperture: 1, origins: [[-30, 0]]))
        XCTAssertEqual(result.point.x, 10, accuracy: 1e-9)
        XCTAssertEqual(result.point.y, 0, accuracy: 1e-9)
        XCTAssertEqual(result.entity, circle)
        XCTAssertEqual(result.lines, [CAD.TrackingLine(origin: [-30, 0], axis: .horizontal)])
    }

    func testAlignmentInTheOpenWhenNoShapeIsCrossedNearTheCursor() throws {
        let (doc, _) = try circleDocument()
        let result = try XCTUnwrap(doc.trackingSnap(at: [60, 0.3], aperture: 1, origins: [[-30, 0]]))
        XCTAssertEqual(result.point, [60, 0])
        XCTAssertNil(result.entity)
    }

    func testCrossingOfTwoAlignmentsStillWinsNearAShape() throws {
        let (doc, _) = try circleDocument()
        // Vertical line of (9.9, -40) and horizontal line of (-30, 0.2): they cross at (9.9, 0.2), on the circle
        let result = try XCTUnwrap(doc.trackingSnap(at: [10.1, 0.3], aperture: 1, origins: [[9.9, -40], [-30, 0.2]]))
        XCTAssertTrue(result.isIntersection)
        XCTAssertEqual(result.point, [9.9, 0.2])
    }
}

