import XCTest
@testable import CADModel

final class PathTests: XCTestCase {
    /// A square of four lines plus helper to build it.
    func square() throws -> (doc: CAD.Document, lines: [CAD.ID], pts: [CAD.ID]) {
        var doc = CAD.Document()
        let p = [doc.addPoint([0, 0]), doc.addPoint([10, 0]), doc.addPoint([10, 10]), doc.addPoint([0, 10])]
        let l = try (0..<4).map { try doc.addEntity(.line(start: p[$0], end: p[($0 + 1) % 4])) }
        return (doc, l, p)
    }

    func testClosedPathOfLinesAndArcs() throws {
        var doc = CAD.Document()
        // rounded end: line, arc, line, line (closed), arc runs from p1 to p2 around center c
        let p0 = doc.addPoint([0, 0]), p1 = doc.addPoint([10, 0]), p2 = doc.addPoint([10, 10])
        let p3 = doc.addPoint([0, 10]), c2 = doc.addPoint([10, 5])
        let l0 = try doc.addEntity(.line(start: p0, end: p1))
        let a1 = try doc.addEntity(.arc(center: c2, start: p1, end: p2, ccw: true))
        let l2 = try doc.addEntity(.line(start: p2, end: p3))
        let l3 = try doc.addEntity(.line(start: p3, end: p0))
        let path = try doc.addPath(segments: [l0, a1, l2, l3], isClosed: true)
        XCTAssertEqual(doc.modelSpace.paths[path]?.segments, [l0, a1, l2, l3])
        XCTAssertTrue(doc.validate().isEmpty)
    }

    func testTraverseReportsDirection() throws {
        var (doc, l, p) = try square()
        // reverse the direction of the third line by flipping its end points
        let flipped = try doc.addEntity(.line(start: p[3], end: p[2]))
        let id = try doc.addPath(segments: [l[0], l[1], flipped, l[3]], isClosed: true)
        let path = try XCTUnwrap(doc.modelSpace.paths[id])
        let steps = try path.traverse(endpoints: { doc.segmentEndpoints($0) })
        XCTAssertEqual(steps.map(\.forward), [true, true, false, true])
        XCTAssertEqual(steps.map(\.to), [p[1], p[2], p[3], p[0]])
    }

    func testOpenPath() throws {
        var (doc, l, _) = try square()
        XCTAssertNoThrow(try doc.addPath(segments: [l[0], l[1], l[2]], isClosed: false))
    }

    func testOpenPathMarkedClosedIsRejected() throws {
        var (doc, l, _) = try square()
        XCTAssertThrowsError(try doc.addPath(segments: [l[0], l[1], l[2]], isClosed: true)) {
            XCTAssertEqual(($0 as? CAD.ModelError)?.code, .invalidPath)
        }
    }

    func testClosedLoopMarkedOpenIsRejected() throws {
        var (doc, l, _) = try square()
        XCTAssertThrowsError(try doc.addPath(segments: l, isClosed: false))
    }

    func testDisconnectedSegmentsAreRejected() throws {
        var (doc, l, _) = try square()
        XCTAssertThrowsError(try doc.addPath(segments: [l[0], l[2]], isClosed: false)) {
            XCTAssertTrue("\($0)".contains("does not connect"))
        }
    }

    func testPathRejections() throws {
        var (doc, l, _) = try square()
        let c = doc.addPoint([50, 50])
        let circle = try doc.addEntity(.circle(center: c, radius: 5))
        func code(_ body: () throws -> Void) -> CAD.ModelError.Code? {
            do {
                try body()
                return nil
            } catch {
                return (error as? CAD.ModelError)?.code
            }
        }
        XCTAssertEqual(code { try doc.addPath(segments: [], isClosed: false) }, .invalidPath)
        XCTAssertEqual(code { try doc.addPath(segments: [l[0], 999], isClosed: false) }, .danglingReference)
        XCTAssertEqual(code { try doc.addPath(segments: [circle], isClosed: false) }, .invalidPath)
        XCTAssertEqual(code { try doc.addPath(segments: [l[0], l[0]], isClosed: false) }, .invalidPath)
        XCTAssertEqual(code { try doc.addPath(segments: [l[0]], isClosed: true) }, .invalidPath)
    }

    func testSegmentCannotBeInTwoPaths() throws {
        var (doc, l, _) = try square()
        try doc.addPath(segments: [l[0], l[1]], isClosed: false)
        XCTAssertThrowsError(try doc.addPath(segments: [l[1], l[2]], isClosed: false))
    }

    func testTwoArcsMakeAClosedPath() throws {
        var doc = CAD.Document()
        let c = doc.addPoint([0, 0]), a = doc.addPoint([5, 0]), b = doc.addPoint([-5, 0])
        let top = try doc.addEntity(.arc(center: c, start: a, end: b, ccw: true))
        let bottom = try doc.addEntity(.arc(center: c, start: b, end: a, ccw: true))
        XCTAssertNoThrow(try doc.addPath(segments: [top, bottom], isClosed: true))
    }
}
