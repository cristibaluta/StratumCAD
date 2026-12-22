import XCTest
import StratumCAD

/// Step 9.2: GEOMCONSTRAINT. Each constraint solves, and survives save and load.
final class GeomConstraintTests: XCTestCase {
    func texts(_ result: CommandResult) -> String {
        result.messages.map { $0.text }.joined(separator: "\n")
    }

    @discardableResult
    func run(_ session: CADSession,
             _ command: String,
             file: StaticString = #filePath,
             line: UInt = #line) async -> CommandResult {
        let result = await session.execute(command)
        XCTAssertTrue(result.succeeded, "\(command): \(texts(result))", file: file, line: line)
        return result
    }

    func refused(_ session: CADSession,
                 _ command: String,
                 file: StaticString = #filePath,
                 line: UInt = #line) async -> CommandResult {
        let before = await session.snapshot().document
        let result = await session.execute(command)
        XCTAssertFalse(result.succeeded, "\(command) should be refused", file: file, line: line)
        let after = await session.snapshot().document
        XCTAssertEqual(before, after, "a refused command changes nothing", file: file, line: line)
        return result
    }

    func p(_ document: CAD.Document, _ id: CAD.ID) -> SIMD2<Double> {
        document.position(of: id) ?? SIMD2(.nan, .nan)
    }

    func ends(_ document: CAD.Document, _ line: CAD.ID) -> (SIMD2<Double>, SIMD2<Double>) {
        guard case let .line(s, e)? = document.modelSpace.entities[line]?.curve else {
            return (SIMD2(.nan, .nan), SIMD2(.nan, .nan))
        }
        return (p(document, s), p(document, e))
    }

    func circle(_ document: CAD.Document, _ id: CAD.ID) -> (center: SIMD2<Double>, radius: Double) {
        guard case let .circle(c, r)? = document.modelSpace.entities[id]?.curve else {
            return (SIMD2(.nan, .nan), .nan)
        }
        return (p(document, c), r)
    }

    /// Adds the constraint, checks the geometry, then saves, loads and saves again: the file is the same,
    /// the constraint is there, still satisfied, and the solver understands it.
    func constrain(_ session: CADSession,
                   _ command: String,
                   kind: CAD.Constraint.Kind,
                   file: StaticString = #filePath,
                   line: UInt = #line,
                   check: (CAD.Document) -> Void) async throws {
        let result = await run(session, command, file: file, line: line)
        let id = try XCTUnwrap(result.createdIDs.first, file: file, line: line)
        let document = await session.snapshot().document
        XCTAssertEqual(document.modelSpace.constraints[id]?.kind, kind, file: file, line: line)
        check(document)

        let json = try await session.save()
        let other = CADSession()
        try await other.load(json: json)
        let again = try await other.save()
        XCTAssertEqual(json, again, file: file, line: line)
        let loaded = await other.snapshot().document
        XCTAssertEqual(loaded.modelSpace.constraints[id]?.kind, kind, file: file, line: line)
        check(loaded)
        let analysis = await other.constraintAnalysis()
        XCTAssertTrue(analysis.unsupported.isEmpty, "\(analysis.unsupported)", file: file, line: line)
    }

    let eps = 1e-7

    // MARK: each constraint

    func testHorizontalLine() async throws {
        let session = CADSession()
        await run(session, "LINE 0,0 100,10")
        try await constrain(session, "GC HORIZONTAL #4", kind: .horizontal) { d in
            let (a, b) = self.ends(d, 4)
            XCTAssertEqual(a.y, b.y, accuracy: self.eps)
        }
    }

    func testHorizontalPoints() async throws {
        let session = CADSession()
        await run(session, "LINE 0,0 50,0")
        await run(session, "LINE 60,10 100,20")
        try await constrain(session, "GC H #4.end #7.start", kind: .horizontal) { d in
            XCTAssertEqual(self.p(d, 3).y, self.p(d, 5).y, accuracy: self.eps)
        }
    }

    func testVertical() async throws {
        let session = CADSession()
        await run(session, "LINE 0,0 10,100")
        try await constrain(session, "GC V #4", kind: .vertical) { d in
            let (a, b) = self.ends(d, 4)
            XCTAssertEqual(a.x, b.x, accuracy: self.eps)
        }
    }

    func testParallel() async throws {
        let session = CADSession()
        await run(session, "LINE 0,0 100,0")
        await run(session, "LINE 0,20 100,35")
        try await constrain(session, "GC PA #4 #7", kind: .parallel) { d in
            let (a, b) = self.ends(d, 4), (c, e) = self.ends(d, 7)
            XCTAssertEqual((b - a).cross(e - c) / ((b - a).length * (e - c).length), 0, accuracy: self.eps)
        }
    }

    func testPerpendicular() async throws {
        let session = CADSession()
        await run(session, "LINE 0,0 100,0")
        await run(session, "LINE 0,20 100,35")
        try await constrain(session, "GC P #4 #7", kind: .perpendicular) { d in
            let (a, b) = self.ends(d, 4), (c, e) = self.ends(d, 7)
            XCTAssertEqual((b - a).dot(e - c) / ((b - a).length * (e - c).length), 0, accuracy: self.eps)
        }
    }

    func testTangentLineAndCircle() async throws {
        let session = CADSession()
        await run(session, "LINE -50,0 50,0")
        await run(session, "CIRCLE 0,14 10")
        try await constrain(session, "GC TANGENT #4 #6", kind: .tangent) { d in
            let (a, b) = self.ends(d, 4)
            let c = self.circle(d, 6)
            let distance = abs((b - a).cross(c.center - a)) / (b - a).length
            XCTAssertEqual(distance, c.radius, accuracy: self.eps)
        }
    }

    func testTangentCircles() async throws {
        let session = CADSession()
        await run(session, "CIRCLE 0,0 10")
        await run(session, "CIRCLE 25,0 10")
        try await constrain(session, "GC T #3 #5", kind: .tangent) { d in
            let c1 = self.circle(d, 3), c2 = self.circle(d, 5)
            XCTAssertEqual(c1.center.distance(to: c2.center), c1.radius + c2.radius, accuracy: self.eps)
        }
    }

    func testCoincidentPoints() async throws {
        let session = CADSession()
        await run(session, "LINE 0,0 50,0")
        await run(session, "LINE 52,3 100,0")
        try await constrain(session, "GC COINCIDENT #4.end #7.start", kind: .coincident) { d in
            XCTAssertEqual(self.p(d, 3).distance(to: self.p(d, 5)), 0, accuracy: self.eps)
        }
    }

    func testPointOnLine() async throws {
        // Line #4; POINT object #6 on point #5.
        let session = CADSession()
        await run(session, "LINE 0,0 100,0")
        await run(session, "POINT 50,5")
        try await constrain(session, "GC C #6 #4", kind: .coincident) { d in
            let (a, b) = self.ends(d, 4)
            XCTAssertEqual((b - a).cross(self.p(d, 5) - a), 0, accuracy: 1e-5)
        }
    }

    func testPointOnCircle() async throws {
        // Circle #3; line #6 from point #4.
        let session = CADSession()
        await run(session, "CIRCLE 0,0 20")
        await run(session, "LINE 25,0 60,0")
        try await constrain(session, "GC C #6.start #3", kind: .coincident) { d in
            let c = self.circle(d, 3)
            XCTAssertEqual(self.p(d, 4).distance(to: c.center), c.radius, accuracy: self.eps)
        }
    }

    func testConcentric() async throws {
        let session = CADSession()
        await run(session, "CIRCLE 0,0 10")
        await run(session, "ARC C 3,4 23,4 3,24")
        let arc = await session.snapshot().document.modelSpace.entities.first { entry in
            if case .arc = entry.value.curve {
                return true
            }
            return false
        }?.key ?? 0
        try await constrain(session, "GC CON #3 #\(arc)", kind: .concentric) { d in
            guard case let .arc(c, _, _, _)? = d.modelSpace.entities[arc]?.curve else {
                return XCTFail("expected the arc")
            }
            XCTAssertEqual(self.p(d, 2).distance(to: self.p(d, c)), 0, accuracy: self.eps)
        }
    }

    func testCollinear() async throws {
        let session = CADSession()
        await run(session, "LINE 0,0 50,0")
        await run(session, "LINE 60,5 100,8")
        try await constrain(session, "GC COL #4 #7", kind: .collinear) { d in
            let (a, b) = self.ends(d, 4), (c, e) = self.ends(d, 7)
            let length = (b - a).length
            XCTAssertEqual((b - a).cross(c - a) / length, 0, accuracy: self.eps)
            XCTAssertEqual((b - a).cross(e - a) / length, 0, accuracy: self.eps)
        }
    }

    func testSymmetric() async throws {
        // Axis #4; POINT objects #6 (point #5) and #8 (point #7).
        let session = CADSession()
        await run(session, "LINE 0,-50 0,50")
        await run(session, "GC FIX #4")
        await run(session, "POINT -20,10")
        await run(session, "POINT 25,12")
        try await constrain(session, "GC S #6 #8 #4", kind: .symmetric) { d in
            let a = self.p(d, 6), b = self.p(d, 8)
            XCTAssertEqual(a.x, -b.x, accuracy: self.eps)
            XCTAssertEqual(a.y, b.y, accuracy: self.eps)
        }
    }

    func testEqualLinesAndCircles() async throws {
        let session = CADSession()
        await run(session, "LINE 0,0 100,0")
        await run(session, "LINE 0,20 60,20")
        try await constrain(session, "GC EQUAL #4 #7", kind: .equal) { d in
            let (a, b) = self.ends(d, 4), (c, e) = self.ends(d, 7)
            XCTAssertEqual(a.distance(to: b), c.distance(to: e), accuracy: self.eps)
        }
        await run(session, "CIRCLE 0,60 10")
        await run(session, "CIRCLE 40,60 20")
        try await constrain(session, "GC E #10 #12", kind: .equal) { d in
            XCTAssertEqual(self.circle(d, 10).radius, self.circle(d, 12).radius, accuracy: self.eps)
        }
    }

    func testMidpoint() async throws {
        let session = CADSession()
        await run(session, "LINE 0,0 100,0")
        await run(session, "POINT 40,10")
        try await constrain(session, "GC MID #6 #4", kind: .midpoint) { d in
            let (a, b) = self.ends(d, 4)
            XCTAssertEqual(self.p(d, 5).distance(to: (a + b) / 2), 0, accuracy: self.eps)
        }
    }

    func testFixHoldsAgainstMove() async throws {
        let session = CADSession()
        await run(session, "LINE 0,0 100,0")
        try await constrain(session, "GC FIX #4.start", kind: .fixed) { d in
            XCTAssertEqual(self.p(d, 2), SIMD2(0, 0))
        }
        // Step 9.6: the fixed point blocks the move, so MOVE names it and changes nothing.
        let result = await refused(session, "MOVE #4 0,0 @20,30")
        XCTAssertTrue(texts(result).contains("#5 (fixed)"), texts(result))
        XCTAssertTrue(texts(result).contains("RELEASE"), texts(result))
        let d = await session.snapshot().document
        XCTAssertEqual(p(d, 2).distance(to: SIMD2(0, 0)), 0, accuracy: eps)
        XCTAssertEqual(p(d, 3).distance(to: SIMD2(100, 0)), 0, accuracy: eps)
    }

    // MARK: conflicts, undo and bad input

    func testConflictIsRefusedAndNamed() async throws {
        // Line #4 fixed (#5) and horizontal; a vertical then conflicts with both... with #6.
        let session = CADSession()
        await run(session, "LINE 0,0 100,0")
        await run(session, "GC FIX #4")
        let result = await refused(session, "GC V #4")
        XCTAssertEqual(result.conflicts, [5, 6])
        let redundant = await refused(session, "GC H #4")
        XCTAssertEqual(redundant.conflicts, [5, 6])
    }

    func testUndoRemovesTheConstraintAndRestoresTheGeometry() async throws {
        let session = CADSession()
        await run(session, "LINE 0,0 100,10")
        await run(session, "GC H #4")
        _ = await session.execute("U")
        let d = await session.snapshot().document
        XCTAssertTrue(d.modelSpace.constraints.isEmpty)
        XCTAssertEqual(p(d, 3), SIMD2(100, 10))
    }

    func testEraseRemovesTheConstraint() async throws {
        let session = CADSession()
        await run(session, "LINE 0,0 100,10")
        await run(session, "GC H #4")
        await run(session, "ERASE #4")
        let d = await session.snapshot().document
        XCTAssertTrue(d.modelSpace.constraints.isEmpty)
    }

    func testBadInput() async throws {
        // Line #4, circle #6, line #8 sharing #3 with #4, spline #12, polyline path #18.
        let session = CADSession()
        await run(session, "LINE 0,0 100,0")
        await run(session, "CIRCLE 0,50 10")
        await run(session, "LINE #4.end 100,40")
        await run(session, "SPL 0,-20 20,-30 40,-20")
        await run(session, "PL 0,-60 @40,0 @0,20")
        _ = await refused(session, "GC")
        _ = await refused(session, "GC SIDEWAYS #4")
        _ = await refused(session, "GC H")
        _ = await refused(session, "GC H #4.mid #8.end")
        _ = await refused(session, "GC PA #4 #6")
        _ = await refused(session, "GC T #4 #8")
        _ = await refused(session, "GC C #4.end #8.start")
        _ = await refused(session, "GC PA #4 #4")
        _ = await refused(session, "GC FIX #12")
        _ = await refused(session, "GC FIX #18")
        _ = await refused(session, "GC FIX #99")
        _ = await refused(session, "GC S #4.start #4.end #6")
        await run(session, "LAYER MAKE locked")
        await run(session, "LINE 200,0 300,0")
        await run(session, "LAYER LOCK locked")
        let locked = await session.snapshot().document.modelSpace.entities.keys.max() ?? 0
        _ = await refused(session, "GC H #\(locked)")
    }
}
