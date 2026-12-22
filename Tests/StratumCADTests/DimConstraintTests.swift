import XCTest
import StratumCAD

/// Step 9.3: DIMCONSTRAINT. Driving dimensions move the geometry; driven ones report it.
final class DimConstraintTests: XCTestCase {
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

    @discardableResult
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

    func created(_ session: CADSession, _ command: String,
                 file: StaticString = #filePath, line: UInt = #line) async throws -> CAD.ID {
        let result = await run(session, command, file: file, line: line)
        return try XCTUnwrap(result.createdIDs.first, file: file, line: line)
    }

    func ends(_ document: CAD.Document, _ line: CAD.ID) -> (SIMD2<Double>, SIMD2<Double>) {
        guard case let .line(s, e)? = document.modelSpace.entities[line]?.curve,
              let a = document.position(of: s), let b = document.position(of: e) else {
            return (SIMD2(.nan, .nan), SIMD2(.nan, .nan))
        }
        return (a, b)
    }

    func length(_ document: CAD.Document, _ line: CAD.ID) -> Double {
        let (a, b) = ends(document, line)
        return ((b - a) * (b - a)).sum().squareRoot()
    }

    func radius(_ document: CAD.Document, _ id: CAD.ID) -> Double {
        guard case let .circle(_, r)? = document.modelSpace.entities[id]?.curve else {
            return .nan
        }
        return r
    }

    func dimension(_ document: CAD.Document, _ id: CAD.ID) -> CAD.Constraint.Dimension? {
        document.modelSpace.constraints[id]?.dimension
    }

    let eps = 1e-6

    // MARK: adding

    func testAlignedWithValueSetsTheLength() async throws {
        let session = CADSession()
        let line = try await created(session, "LINE 0,0 30,40")
        let dim = try await created(session, "DCON ALIGNED #\(line) 100")
        let d = await session.snapshot().document
        XCTAssertEqual(length(d, line), 100, accuracy: eps)
        XCTAssertEqual(d.modelSpace.constraints[dim]?.kind, .distance)
        XCTAssertEqual(dimension(d, dim)?.value ?? 0, 100, accuracy: eps)
        XCTAssertEqual(dimension(d, dim)?.isDriving, true)
    }

    func testNoValueKeepsTheGeometry() async throws {
        let session = CADSession()
        let line = try await created(session, "LINE 0,0 30,40")
        let before = ends(await session.snapshot().document, line)
        let dim = try await created(session, "DCON A #\(line)")
        let d = await session.snapshot().document
        XCTAssertEqual(dimension(d, dim)?.value ?? 0, 50, accuracy: eps)
        let after = ends(d, line)
        XCTAssertEqual(after.0, before.0)
        XCTAssertEqual(after.1, before.1)
    }

    func testEditingTheValueMovesTheGeometry() async throws {
        let session = CADSession()
        let line = try await created(session, "LINE 0,0 100,0")
        await run(session, "GC HORIZONTAL #\(line)")
        await run(session, "GC FIX #\(line).start")
        let dim = try await created(session, "DCON A #\(line) 100")
        await run(session, "DCON EDIT #\(dim) 60")
        var d = await session.snapshot().document
        var (a, b) = ends(d, line)
        XCTAssertEqual(a.x, 0, accuracy: eps)
        XCTAssertEqual(a.y, 0, accuracy: eps)
        XCTAssertEqual(b.x, 60, accuracy: eps)
        XCTAssertEqual(b.y, 0, accuracy: eps)
        XCTAssertEqual(dimension(d, dim)?.value ?? 0, 60, accuracy: eps)

        // One undo step brings back the old value and the old geometry.
        await run(session, "UNDO")
        d = await session.snapshot().document
        (a, b) = ends(d, line)
        XCTAssertEqual(b.x, 100, accuracy: eps)
        XCTAssertEqual(dimension(d, dim)?.value ?? 0, 100, accuracy: eps)
    }

    func testHorizontalAndVerticalKeepTheDirection() async throws {
        let session = CADSession()
        let line = try await created(session, "LINE 100,50 20,10")
        await run(session, "GC FIX #\(line).start")
        await run(session, "DCON HORIZONTAL #\(line) 50")
        await run(session, "DCON VERTICAL #\(line) 30")
        let d = await session.snapshot().document
        let (a, b) = ends(d, line)
        XCTAssertEqual(a.x, 100, accuracy: eps)
        XCTAssertEqual(a.y, 50, accuracy: eps)
        XCTAssertEqual(b.x, 50, accuracy: eps)
        XCTAssertEqual(b.y, 20, accuracy: eps)
    }

    func testTwoPointsAndPointToLine() async throws {
        let session = CADSession()
        let l1 = try await created(session, "LINE 0,0 100,0")
        let l2 = try await created(session, "LINE 10,20 50,25")
        await run(session, "GC FIX #\(l1)")
        await run(session, "DCON A #\(l2).start #\(l1) 30")
        await run(session, "DCON H #\(l1).start #\(l2).start 15")
        let d = await session.snapshot().document
        let (a, _) = ends(d, l2)
        XCTAssertEqual(abs(a.y), 30, accuracy: eps)
        XCTAssertEqual(a.x, 15, accuracy: eps)
    }

    func testAngle() async throws {
        let session = CADSession()
        let l1 = try await created(session, "LINE 0,0 100,0")
        let l2 = try await created(session, "LINE 0,0 50,40")
        await run(session, "GC FIX #\(l1)")
        let dim = try await created(session, "DCON ANGULAR #\(l1) #\(l2) 30")
        let d = await session.snapshot().document
        let (a, b) = ends(d, l2)
        let angle = atan2(b.y - a.y, b.x - a.x) * 180 / .pi
        XCTAssertEqual(angle, 30, accuracy: 1e-5)
        XCTAssertEqual(dimension(d, dim)?.value ?? 0, .pi / 6, accuracy: eps)
    }

    func testRadiusAndDiameter() async throws {
        let session = CADSession()
        let c1 = try await created(session, "CIRCLE 0,0 10")
        let c2 = try await created(session, "CIRCLE 50,0 10")
        await run(session, "DCON RADIUS #\(c1) 12.5")
        await run(session, "DCON DIAMETER #\(c2) 40")
        let d = await session.snapshot().document
        XCTAssertEqual(radius(d, c1), 12.5, accuracy: eps)
        XCTAssertEqual(radius(d, c2), 20, accuracy: eps)
    }

    func testValueTakesUnitsAndParameters() async throws {
        let session = CADSession()
        let line = try await created(session, "LINE 0,0 10,0")
        await run(session, "PARAM w 2in")
        let dim = try await created(session, "DCON A #\(line) w")
        let d = await session.snapshot().document
        XCTAssertEqual(length(d, line), 50.8, accuracy: eps)
        XCTAssertEqual(dimension(d, dim)?.value ?? 0, 50.8, accuracy: eps)
    }

    func testLabelPosition() async throws {
        let session = CADSession()
        let line = try await created(session, "LINE 0,0 100,0")
        let placed = try await created(session, "DCON A #\(line) AT 50,20")
        var d = await session.snapshot().document
        XCTAssertEqual(dimension(d, placed)?.labelPosition, SIMD2(50, 20))
        await run(session, "DCON EDIT #\(placed) AT 50,-20")
        d = await session.snapshot().document
        XCTAssertEqual(dimension(d, placed)?.labelPosition, SIMD2(50, -20))
    }

    // MARK: driven

    func testDrivenFollowsTheGeometry() async throws {
        let session = CADSession()
        let line = try await created(session, "LINE 0,0 100,0")
        let driven = try await created(session, "DCON A #\(line) DRIVEN")
        var d = await session.snapshot().document
        XCTAssertEqual(dimension(d, driven)?.isDriving, false)
        XCTAssertEqual(dimension(d, driven)?.value ?? 0, 100, accuracy: eps)

        await run(session, "GC FIX #\(line).start")
        await run(session, "DCON H #\(line) 70")
        d = await session.snapshot().document
        XCTAssertEqual(length(d, line), 70, accuracy: eps)
        XCTAssertEqual(dimension(d, driven)?.value ?? 0, 70, accuracy: eps)
    }

    func testDrivenDoesNotConflict() async throws {
        let session = CADSession()
        let line = try await created(session, "LINE 0,0 100,0")
        await run(session, "DCON A #\(line) 100")
        // A second driving one only repeats the first; a driven one just reports.
        await refused(session, "DCON A #\(line)")
        await run(session, "DCON A #\(line) DRIVEN")
    }

    func testConvertingBetweenDrivingAndDriven() async throws {
        let session = CADSession()
        let line = try await created(session, "LINE 0,0 100,0")
        await run(session, "GC FIX #\(line).start")
        await run(session, "GC HORIZONTAL #\(line)")
        let dim = try await created(session, "DCON A #\(line) 100")
        await run(session, "DCON EDIT #\(dim) DRIVEN")
        var d = await session.snapshot().document
        XCTAssertEqual(dimension(d, dim)?.isDriving, false)
        await refused(session, "DCON EDIT #\(dim) 80")
        await run(session, "DCON EDIT #\(dim) 80 DRIVING")
        d = await session.snapshot().document
        XCTAssertEqual(dimension(d, dim)?.isDriving, true)
        XCTAssertEqual(length(d, line), 80, accuracy: eps)
    }

    // MARK: refusals

    func testConflictIsRefused() async throws {
        let session = CADSession()
        let c1 = try await created(session, "CIRCLE 0,0 10")
        await run(session, "DCON R #\(c1) 10")
        let result = await refused(session, "DCON D #\(c1) 30")
        XCTAssertTrue(texts(result).contains("#"), texts(result))
        let dim = try await created(session, "DCON D #\(c1) DRIVEN")
        _ = dim
    }

    func testWrongReferencesAreRefused() async throws {
        let session = CADSession()
        let line = try await created(session, "LINE 0,0 100,0")
        let circle = try await created(session, "CIRCLE 0,0 10")
        await refused(session, "DCON R #\(line) 5")
        await refused(session, "DCON AN #\(line) #\(circle) 30")
        await refused(session, "DCON A #\(line) 0")
        await refused(session, "DCON A #\(line) -5")
        await refused(session, "DCON AN #\(line) #\(line) 30")
        await refused(session, "DCON A #\(line) 50 DRIVEN")
        await refused(session, "DCON EDIT #\(line) 50")
        await refused(session, "DCON EDIT")
        await refused(session, "DCON")
        await refused(session, "DCON BOGUS #\(line)")
    }

    func testEditAGeometricConstraintIsRefused() async throws {
        let session = CADSession()
        let line = try await created(session, "LINE 0,0 100,0")
        let gc = try await created(session, "GC HORIZONTAL #\(line)")
        await refused(session, "DCON EDIT #\(gc) 5")
    }

    func testLockedLayerIsRefused() async throws {
        let session = CADSession()
        let line = try await created(session, "LINE 0,0 100,0")
        let dim = try await created(session, "DCON A #\(line) 100")
        await run(session, "LAYER NEW Locked")
        await run(session, "CHPROP #\(line) LAYER Locked")
        await run(session, "LAYER LOCK Locked")
        await refused(session, "DCON EDIT #\(dim) 50")
        await refused(session, "DCON H #\(line) 50")
        await run(session, "DCON H #\(line) DRIVEN")
    }

    // MARK: erase, save

    func testEraseADimensionKeepsTheGeometry() async throws {
        let session = CADSession()
        let line = try await created(session, "LINE 0,0 100,0")
        let dim = try await created(session, "DCON A #\(line) 100")
        let result = await run(session, "ERASE #\(dim)")
        XCTAssertEqual(texts(result), "Erased 1 constraint")
        let d = await session.snapshot().document
        XCTAssertNil(d.modelSpace.constraints[dim])
        XCTAssertNotNil(d.modelSpace.entities[line])
        await run(session, "DCON A #\(line) 60")
    }

    func testSaveAndLoad() async throws {
        let session = CADSession()
        let line = try await created(session, "LINE 0,0 100,0")
        let circle = try await created(session, "CIRCLE 0,0 10")
        let dim = try await created(session, "DCON A #\(line) 80 AT 40,10")
        let driven = try await created(session, "DCON D #\(circle) DRIVEN")
        let json = try await session.save()
        let other = CADSession()
        try await other.load(json: json)
        let again = try await other.save()
        XCTAssertEqual(json, again)
        let d = await other.snapshot().document
        XCTAssertEqual(dimension(d, dim)?.value ?? 0, 80, accuracy: eps)
        XCTAssertEqual(dimension(d, dim)?.labelPosition, SIMD2(40, 10))
        XCTAssertEqual(dimension(d, driven)?.isDriving, false)
        await run(other, "DCON EDIT #\(dim) 90")
        let edited = await other.snapshot().document
        XCTAssertEqual(length(edited, line), 90, accuracy: eps)
    }
}
