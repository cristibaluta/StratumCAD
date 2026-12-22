import XCTest
import StratumCAD

/// Step 9.6: what the modify commands do to constraints.
final class ModifyPolicyTests: XCTestCase {
    let eps = 1e-6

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

    /// The ID the command made: the first of `createdIDs`.
    func made(_ session: CADSession,
              _ command: String,
              file: StaticString = #filePath,
              line: UInt = #line) async throws -> CAD.ID {
        let result = await run(session, command, file: file, line: line)
        return try XCTUnwrap(result.createdIDs.first, file: file, line: line)
    }

    func document(_ session: CADSession) async -> CAD.Document {
        await session.snapshot().document
    }

    func ends(_ d: CAD.Document, _ line: CAD.ID) -> (SIMD2<Double>, SIMD2<Double>) {
        guard case let .line(s, e)? = d.modelSpace.entities[line]?.curve,
              let a = d.position(of: s), let b = d.position(of: e) else {
            return (SIMD2(.nan, .nan), SIMD2(.nan, .nan))
        }
        return (a, b)
    }

    func constraints(_ d: CAD.Document, _ kind: CAD.Constraint.Kind) -> [(id: CAD.ID, c: CAD.Constraint)] {
        d.modelSpace.constraints.keys.sorted().compactMap { id in
            let c = d.modelSpace.constraints[id]!
            return c.kind == kind ? (id, c) : nil
        }
    }

    func assertNear(_ p: SIMD2<Double>, _ x: Double, _ y: Double, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(p.x, x, accuracy: eps, file: file, line: line)
        XCTAssertEqual(p.y, y, accuracy: eps, file: file, line: line)
    }

    // MARK: MOVE, ROTATE

    func testMoveKeepsInternalConstraints() async throws {
        let session = CADSession()
        let line = try await made(session, "LINE 0,0 100,0")
        let h = try await made(session, "GC H #\(line)")
        let length = try await made(session, "DCON A #\(line) 100")
        let before = await document(session).modelSpace.constraints
        await run(session, "MOVE #\(line) 0,0 @10,20")
        let d = await document(session)
        XCTAssertEqual(d.modelSpace.constraints[h], before[h])
        XCTAssertEqual(d.modelSpace.constraints[length], before[length])
        let (a, b) = ends(d, line)
        assertNear(a, 10, 20)
        assertNear(b, 110, 20)
    }

    func testMoveDragsAFreeNeighbourAlong() async throws {
        // A coincident constraint to a line that is free to follow does not block the move.
        let session = CADSession()
        let l1 = try await made(session, "LINE 0,0 100,0")
        let l2 = try await made(session, "LINE 100,0 100,50")
        await run(session, "GC C #\(l1).end #\(l2).start")
        await run(session, "MOVE #\(l1) 0,0 @0,-20")
        let d = await document(session)
        assertNear(ends(d, l1).1, 100, -20)
        assertNear(ends(d, l2).0, 100, -20)
        XCTAssertEqual(constraints(d, .coincident).count, 1)
    }

    func testFixedPointBlocksMoveUntilReleased() async throws {
        let session = CADSession()
        let line = try await made(session, "LINE 0,0 100,0")
        let fix = try await made(session, "GC FIX #\(line).start")
        let result = await refused(session, "MOVE #\(line) 0,0 @20,30")
        XCTAssertTrue(texts(result).contains("#\(fix) (fixed)"), texts(result))
        let released = await run(session, "MOVE #\(line) 0,0 @20,30 RELEASE")
        XCTAssertTrue(texts(released).contains("released #\(fix) (fixed)"), texts(released))
        let d = await document(session)
        XCTAssertNil(d.modelSpace.constraints[fix])
        assertNear(ends(d, line).0, 20, 30)
        assertNear(ends(d, line).1, 120, 30)
    }

    func testQuarterTurnMakesHorizontalVertical() async throws {
        let session = CADSession()
        let line = try await made(session, "LINE 0,0 100,0")
        let h = try await made(session, "GC H #\(line)")
        let dx = try await made(session, "DCON H #\(line) 100")
        await run(session, "ROTATE #\(line) 0,0 90")
        let d = await document(session)
        XCTAssertEqual(d.modelSpace.constraints[h]?.kind, .vertical)
        XCTAssertEqual(d.modelSpace.constraints[dx]?.kind, .verticalDistance)
        XCTAssertEqual(d.modelSpace.constraints[dx]?.dimension?.value ?? 0, 100, accuracy: eps)
        assertNear(ends(d, line).1, 0, 100)

        // A half turn keeps it horizontal; the horizontal distance takes the new sign.
        await run(session, "ROTATE #\(line) 0,0 90")
        let e = await document(session)
        XCTAssertEqual(e.modelSpace.constraints[h]?.kind, .horizontal)
        XCTAssertEqual(e.modelSpace.constraints[dx]?.kind, .horizontalDistance)
        XCTAssertEqual(e.modelSpace.constraints[dx]?.dimension?.value ?? 0, -100, accuracy: eps)
    }

    func testTurnThatBreaksHorizontalIsRefusedUntilReleased() async throws {
        let session = CADSession()
        let line = try await made(session, "LINE 0,0 100,0")
        let h = try await made(session, "GC H #\(line)")
        let result = await refused(session, "ROTATE #\(line) 0,0 30")
        XCTAssertTrue(texts(result).contains("#\(h) (horizontal)"), texts(result))
        await run(session, "ROTATE #\(line) 0,0 30 RELEASE")
        let d = await document(session)
        XCTAssertNil(d.modelSpace.constraints[h])
        let (a, b) = ends(d, line)
        XCTAssertEqual(b.y - a.y, 50, accuracy: eps)
    }

    // MARK: SCALE

    func testScaleScalesNumbersAndAsksBeforeReplacingExpressions() async throws {
        let session = CADSession()
        let line = try await made(session, "LINE 0,0 100,0")
        let length = try await made(session, "DCON A #\(line) 100")
        await run(session, "SCALE #\(line) 0,0 2")
        let d = await document(session)
        XCTAssertEqual(d.modelSpace.constraints[length]?.dimension?.value ?? 0, 200, accuracy: eps)
        assertNear(ends(d, line).1, 200, 0)

        await run(session, "PAR SET w 50mm")
        let other = try await made(session, "LINE 0,10 50,10")
        let linked = try await made(session, "DCON A #\(other) w")
        let result = await refused(session, "SCALE #\(other) 0,10 3")
        XCTAssertTrue(texts(result).contains("#\(linked)"), texts(result))
        XCTAssertTrue(texts(result).contains("RELEASE"), texts(result))
        await run(session, "SCALE #\(other) 0,10 3 RELEASE")
        let e = await document(session)
        XCTAssertNil(e.modelSpace.constraints[linked]?.dimension?.expression)
        XCTAssertEqual(e.modelSpace.constraints[linked]?.dimension?.value ?? 0, 150, accuracy: eps)
        assertNear(ends(e, other).1, 150, 10)
    }

    // MARK: COPY, ARRAY, MIRROR

    func testCopyCopiesInternalConstraintsButNotFix() async throws {
        let session = CADSession()
        let line = try await made(session, "LINE 0,0 100,0")
        await run(session, "GC H #\(line)")
        await run(session, "DCON A #\(line) 100")
        await run(session, "GC FIX #\(line).start")
        let copy = try await made(session, "COPY #\(line) 0,0 @0,50")
        let d = await document(session)
        XCTAssertEqual(constraints(d, .horizontal).map { $0.c.refs }, [[line], [copy]])
        XCTAssertEqual(constraints(d, .distance).map { $0.c.refs }, [[line], [copy]])
        XCTAssertEqual(constraints(d, .fixed).count, 1)
    }

    func testPolarArrayTurnsHorizontalCopies() async throws {
        let session = CADSession()
        let line = try await made(session, "LINE 10,0 50,0")
        await run(session, "GC H #\(line)")
        await run(session, "ARRAY #\(line) POLAR 0,0 4")
        let d = await document(session)
        XCTAssertEqual(constraints(d, .horizontal).count, 2)
        XCTAssertEqual(constraints(d, .vertical).count, 2)
    }

    func testMirrorFlipsSignedDistances() async throws {
        let session = CADSession()
        let line = try await made(session, "LINE 10,0 40,0")
        await run(session, "DCON H #\(line) 30")
        let copy = try await made(session, "MIRROR #\(line) 0,0 0,10")
        let d = await document(session)
        let mirrored = try XCTUnwrap(constraints(d, .horizontalDistance).first { $0.c.refs == [copy] })
        XCTAssertEqual(mirrored.c.dimension?.value ?? 0, -30, accuracy: eps)
    }

    func testMirrorSymmetricHoldsTheImage() async throws {
        let session = CADSession()
        let axis = try await made(session, "LINE 0,-50 0,50")
        let line = try await made(session, "LINE 10,0 40,20")
        let copy = try await made(session, "MIRROR #\(line) #\(axis).start #\(axis).end S")
        let d = await document(session)
        XCTAssertEqual(constraints(d, .symmetric).count, 2)
        assertNear(ends(d, copy).0, -10, 0)
        // Moving the original drags the image along, mirrored; the axis is fixed so it stays.
        await run(session, "GC FIX #\(axis)")
        await run(session, "MOVE #\(line) 0,0 @5,0")
        let e = await document(session)
        assertNear(ends(e, copy).0, -15, 0)
        assertNear(ends(e, copy).1, -45, 20)
    }

    // MARK: TRIM, EXTEND

    func testTrimHoldsTheNewEndOnTheEdgeAndDropsTheLength() async throws {
        let session = CADSession()
        let line = try await made(session, "LINE 0,0 100,0")
        let edge = try await made(session, "LINE 50,-10 50,10")
        let length = try await made(session, "DCON A #\(line) 100")
        let result = await run(session, "TRIM #\(edge) #\(line) 80,0")
        XCTAssertTrue(texts(result).contains("removed #\(length)"), texts(result))
        let d = await document(session)
        XCTAssertNil(d.modelSpace.constraints[length])
        guard case let .line(_, end)? = d.modelSpace.entities[line]?.curve else {
            return XCTFail("expected the line")
        }
        XCTAssertEqual(constraints(d, .coincident).map { $0.c.refs }, [[end, edge]])
    }

    func testTrimInTheMiddleKeepsThePiecesInLine() async throws {
        let session = CADSession()
        let line = try await made(session, "LINE 0,0 100,0")
        let e1 = try await made(session, "LINE 30,-10 30,10")
        let e2 = try await made(session, "LINE 60,-10 60,10")
        await run(session, "GC H #\(line)")
        let result = await run(session, "TRIM #\(e1) #\(e2) #\(line) 45,0")
        let rest = try XCTUnwrap(result.createdIDs.first)
        let d = await document(session)
        XCTAssertEqual(constraints(d, .collinear).map { $0.c.refs }, [[line, rest]])
        XCTAssertEqual(constraints(d, .coincident).count, 2)
        XCTAssertEqual(constraints(d, .horizontal).count, 1, "the copy of H is implied by COLLINEAR")
    }

    func testExtendHoldsTheNewEndOnTheEdge() async throws {
        let session = CADSession()
        let line = try await made(session, "LINE 0,0 50,0")
        let edge = try await made(session, "LINE 80,-10 80,10")
        await run(session, "EXTEND #\(edge) #\(line) 45,0")
        let d = await document(session)
        guard case let .line(_, end)? = d.modelSpace.entities[line]?.curve else {
            return XCTFail("expected the line")
        }
        XCTAssertEqual(constraints(d, .coincident).map { $0.c.refs }, [[end, edge]])
        assertNear(ends(d, line).1, 80, 0)
    }

    // MARK: FILLET, CHAMFER, OFFSET

    func testFilletAddsTangentsAndADrivingRadius() async throws {
        let session = CADSession()
        let l1 = try await made(session, "LINE 0,0 100,0")
        let l2 = try await made(session, "LINE 0,0 0,100")
        // The far ends stay and the lines keep their direction; the near ends are free to follow the radius.
        await run(session, "GC FIX #\(l1).end")
        await run(session, "GC FIX #\(l2).end")
        await run(session, "GC H #\(l1)")
        await run(session, "GC V #\(l2)")
        let arc = try await made(session, "FILLET 10 #\(l1) 50,0 #\(l2) 0,50")
        let d = await document(session)
        XCTAssertEqual(Set(constraints(d, .tangent).map { $0.c.refs }), [[l1, arc], [l2, arc]])
        let radius = try XCTUnwrap(constraints(d, .radius).first)
        XCTAssertEqual(radius.c.refs, [arc])
        await run(session, "DCON EDIT #\(radius.id) 20")
        let e = await document(session)
        guard case let .arc(c, _, _, _)? = e.modelSpace.entities[arc]?.curve else {
            return XCTFail("expected the arc")
        }
        assertNear(e.position(of: c)!, 20, 20)
    }

    func testChamferAddsADrivingSize() async throws {
        let session = CADSession()
        let l1 = try await made(session, "LINE 0,0 100,0")
        let l2 = try await made(session, "LINE 0,0 0,100")
        let cut = try await made(session, "CHAMFER 10 #\(l1) 50,0 #\(l2) 0,50")
        let d = await document(session)
        let size = try XCTUnwrap(constraints(d, .distance).first)
        XCTAssertEqual(size.c.refs, [cut])
        XCTAssertEqual(size.c.dimension?.value ?? 0, 10 * 2.0.squareRoot(), accuracy: eps)
    }

    func testOffsetIsLinkedByOneDistance() async throws {
        let session = CADSession()
        let line = try await made(session, "LINE 0,0 100,0")
        await run(session, "GC FIX #\(line)")
        let copy = try await made(session, "OFFSET 10 #\(line) 50,5")
        let d = await document(session)
        XCTAssertEqual(constraints(d, .parallel).map { $0.c.refs }, [[line, copy]])
        let distance = try XCTUnwrap(constraints(d, .distance).first)
        XCTAssertEqual(distance.c.dimension?.value ?? 0, 10, accuracy: eps)
        await run(session, "DCON EDIT #\(distance.id) 25")
        let e = await document(session)
        XCTAssertEqual(ends(e, copy).0.y, 25, accuracy: eps)
        XCTAssertEqual(ends(e, copy).1.y, 25, accuracy: eps)

        let circle = try await made(session, "CIRCLE 0,50 10")
        let ring = try await made(session, "OFFSET 5 #\(circle) 0,70")
        let f = await document(session)
        XCTAssertEqual(constraints(f, .concentric).map { $0.c.refs }, [[circle, ring]])
    }
}
