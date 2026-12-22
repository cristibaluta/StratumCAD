import XCTest
import StratumCAD

/// Step 9.7: dragging with live solving.
final class DragTests: XCTestCase {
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

    func made(_ session: CADSession,
              _ command: String,
              file: StaticString = #filePath,
              line: UInt = #line) async throws -> CAD.ID {
        let result = await run(session, command, file: file, line: line)
        return try XCTUnwrap(result.createdIDs.first, file: file, line: line)
    }

    func position(_ session: CADSession, _ id: CAD.ID) async -> SIMD2<Double> {
        await session.snapshot().document.position(of: id) ?? SIMD2(.nan, .nan)
    }

    func ends(_ d: CAD.Document, _ line: CAD.ID) -> (SIMD2<Double>, SIMD2<Double>) {
        guard case let .line(s, e)? = d.modelSpace.entities[line]?.curve,
              let a = d.position(of: s), let b = d.position(of: e) else {
            return (SIMD2(.nan, .nan), SIMD2(.nan, .nan))
        }
        return (a, b)
    }

    func assertNear(_ p: SIMD2<Double>,
                    _ x: Double,
                    _ y: Double,
                    accuracy: Double = 1e-6,
                    file: StaticString = #filePath,
                    line: UInt = #line) {
        XCTAssertEqual(p.x, x, accuracy: accuracy, file: file, line: line)
        XCTAssertEqual(p.y, y, accuracy: accuracy, file: file, line: line)
    }

    /// The ID of the point at `p`.
    func point(at p: SIMD2<Double>, in d: CAD.Document) -> CAD.ID? {
        d.modelSpace.points.keys.sorted().first { d.modelSpace.points[$0]!.position.distance(to: p) < 1e-9 }
    }

    // MARK: behaviour

    func testFreePointGoesWhereItIsPulledAndDragsWhatShares() async throws {
        let session = CADSession()
        let l1 = try await made(session, "LINE 0,0 100,0 100,50")
        let result = await run(session, "DRAG #\(l1).end 120,10")
        XCTAssertTrue(texts(result).contains("Dragged #3 to 120,10"), texts(result))
        let d = await session.snapshot().document
        assertNear(ends(d, l1).1, 120, 10)
        assertNear(ends(d, l1 + 1).0, 120, 10)
    }

    func testRelativeTargetAndPointObject() async throws {
        let session = CADSession()
        let p = try await made(session, "POINT 10,10")
        await run(session, "DRAG #\(p) @5,-5")
        let d = await session.snapshot().document
        guard case .point(let pid)? = d.modelSpace.entities[p]?.curve else {
            return XCTFail("expected a point")
        }
        assertNear(d.position(of: pid)!, 15, 5)
    }

    func testDimensionedRectangleMovesWhole() async throws {
        let session = CADSession(inference: .on)
        await run(session, "REC 10,10 @120,80")
        let d0 = await session.snapshot().document
        let corner = try XCTUnwrap(point(at: SIMD2(130, 90), in: d0))
        await run(session, "DRAG #\(corner) 150,100")
        let d = await session.snapshot().document
        assertNear(d.position(of: corner)!, 150, 100)
        let start = try XCTUnwrap(point(at: SIMD2(30, 20), in: d), "the opposite corner followed")
        XCTAssertNotNil(start)
    }

    func testUndimensionedRectangleStretches() async throws {
        let session = CADSession(inference: .on)
        await run(session, "INFER DIMENSIONS OFF")
        await run(session, "REC 10,10 @120,80")
        let d0 = await session.snapshot().document
        let corner = try XCTUnwrap(point(at: SIMD2(130, 90), in: d0))
        await run(session, "DRAG #\(corner) 150,100")
        let d = await session.snapshot().document
        assertNear(d.position(of: corner)!, 150, 100)
        // Its sides stay level and upright; how far the other corners go is the solver's least change.
        for (_, e) in d.modelSpace.entities {
            guard case let .line(s, t) = e.curve, let a = d.position(of: s), let b = d.position(of: t) else {
                continue
            }
            XCTAssertTrue(abs(a.x - b.x) < eps || abs(a.y - b.y) < eps, "\(a) \(b)")
        }
    }

    func testFixedLengthStopsOnItsCircle() async throws {
        let session = CADSession()
        let line = try await made(session, "LINE 0,0 100,0")
        await run(session, "GC FIX #\(line).start")
        await run(session, "DCON A #\(line) 100")
        let result = await run(session, "DRAG #\(line).end 200,50")
        XCTAssertTrue(texts(result).contains("stopped it at"), texts(result))
        let d = await session.snapshot().document
        let end = ends(d, line).1
        let toward = SIMD2<Double>(200, 50) / SIMD2<Double>(200, 50).length * 100
        assertNear(end, toward.x, toward.y, accuracy: 1e-4)
        assertNear(ends(d, line).0, 0, 0)
    }

    func testFixedPointStays() async throws {
        let session = CADSession()
        let line = try await made(session, "LINE 0,0 100,0")
        await run(session, "GC FIX #\(line).start")
        let result = await run(session, "DRAG #\(line).start 20,20")
        XCTAssertTrue(texts(result).contains("stopped it at 0,0"), texts(result))
        let d = await session.snapshot().document
        assertNear(ends(d, line).0, 0, 0)
    }

    func testDraggingAnObjectTakesItsNeighboursAlong() async throws {
        let session = CADSession()
        let l1 = try await made(session, "LINE 0,0 100,0")
        let l2 = try await made(session, "LINE 100,0 100,50")
        await run(session, "GC H #\(l1)")
        await run(session, "GC C #\(l1).end #\(l2).start")
        await run(session, "DRAG #\(l1) 50,0 @0,20")
        let d = await session.snapshot().document
        assertNear(ends(d, l1).0, 0, 20)
        assertNear(ends(d, l1).1, 100, 20)
        assertNear(ends(d, l2).0, 100, 20)
        assertNear(ends(d, l2).1, 100, 50)
    }

    func testPreviewIsWhatExecuteGivesAndUndoRevertsIt() async throws {
        let session = CADSession()
        let line = try await made(session, "LINE 0,0 100,0")
        await run(session, "GC FIX #\(line).start")
        await run(session, "DCON A #\(line) 100")
        let before = await session.snapshot()
        let preview = await session.preview("DRAG #\(line).end 30,90")
        XCTAssertTrue(preview.succeeded)
        XCTAssertEqual(preview.shapes.map { $0.entity }, [line])
        let after = await session.snapshot()
        XCTAssertEqual(before.revision, after.revision, "a preview changes nothing")
        await run(session, "DRAG #\(line).end 30,90")
        let d = await session.snapshot().document
        guard case let .line(a, b)? = preview.shapes.first?.primitive else {
            return XCTFail("expected a line")
        }
        assertNear(a, ends(d, line).0.x, ends(d, line).0.y)
        assertNear(b, ends(d, line).1.x, ends(d, line).1.y)
        await run(session, "U")
        let undone = await session.snapshot().document
        XCTAssertEqual(undone, before.document)
    }

    func testBadInput() async throws {
        let session = CADSession()
        let line = try await made(session, "LINE 0,0 100,0")
        var result = await session.execute("DRAG #\(line) 10,10")
        XCTAssertFalse(result.succeeded)
        XCTAssertTrue(texts(result).contains("drag a point of it"), texts(result))
        result = await session.execute("DRAG #99 10,10")
        XCTAssertFalse(result.succeeded)
        result = await session.execute("DRAG #\(line).end")
        XCTAssertFalse(result.succeeded)
        await run(session, "LAYER NEW Locked")
        await run(session, "CHPROP #\(line) LAYER Locked")
        await run(session, "LAYER LOCK Locked")
        result = await session.execute("DRAG #\(line).end 10,10")
        XCTAssertFalse(result.succeeded)
        XCTAssertTrue(texts(result).contains("locked"), texts(result))
    }

    // MARK: budget

    /// The drawing of the time budget: 500 entities, with constraints in connected groups of up to 100.
    /// Five chains of rectangles that share corners: two with sizes (fully sized, free to move), three with
    /// only level and upright sides (free to stretch), and free lines for the rest.
    static func budgetDrawing() async -> (session: CADSession, corners: [CAD.ID]) {
        let session = CADSession(inference: .on)
        var corners: [CAD.ID] = []
        var entities = 0
        for chain in 0..<5 {
            await session.execute(chain < 2 ? "INFER DIMENSIONS ON" : "INFER DIMENSIONS OFF")
            let perChain = chain < 2 ? 16 : 25       // 96 and 100 constraints
            var corner = SIMD2<Double>(Double(chain) * 400, 0)
            var start = "\(Int(corner.x)),\(Int(corner.y))"
            for _ in 0..<perChain {
                await session.execute("REC \(start) @12,9")
                entities += 4
                corner += SIMD2(12, 9)
                let d = await session.snapshot().document
                let id = d.modelSpace.points.keys.sorted().first {
                    d.modelSpace.points[$0]!.position.distance(to: corner) < 1e-9
                }!
                start = "#\(id)"
            }
            corners.append(CAD.ID(String(start.dropFirst()))!)
        }
        await session.execute("INFER OFF")
        var row = 0
        while entities < 500 {
            await session.execute("LINE \(row * 3),-50 @0,-20")
            entities += 1
            row += 1
        }
        return (session, corners)
    }

    func testDragUpdateMeetsTheTimeBudget() async throws {
        let (session, corners) = await Self.budgetDrawing()
        let d = await session.snapshot().document
        XCTAssertEqual(d.modelSpace.entities.count, 500)
        let analysis = await session.constraintAnalysis()
        XCTAssertLessThanOrEqual(analysis.groups.map { $0.constraints.count }.max() ?? 0, 100)
        XCTAssertGreaterThanOrEqual(analysis.groups.map { $0.constraints.count }.max() ?? 0, 96)

        let clock = ContinuousClock()
        var worst = Duration.zero
        var total = Duration.zero
        var updates = 0
        for corner in corners {
            let from = d.position(of: corner)!
            for step in 1...10 {
                let to = from + SIMD2(Double(step) * 1.5, Double(step) * -0.7)
                let started = clock.now
                let preview = await session.preview("DRAG #\(corner) \(to.x),\(to.y)")
                let took = clock.now - started
                XCTAssertTrue(preview.succeeded, preview.messages.map { $0.text }.joined())
                worst = max(worst, took)
                total += took
                updates += 1
            }
        }
        print("DRAG budget: \(updates) updates, mean \(total / updates), worst \(worst)")
        #if DEBUG
        // Debug builds are many times slower; the budget is checked in release (swift test -c release).
        XCTAssertLessThan(worst, .seconds(5))
        #else
        XCTAssertLessThan(worst, .milliseconds(16))
        #endif
    }
}
