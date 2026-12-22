import XCTest
import StratumCAD

/// `TESTCONSTRAIN kind #a [#b] [#c] [value | DRIVEN value]`: stores any constraint as it is given, so the solver
/// can be tested on its own, and on dimensions before DIMCONSTRAINT (step 9.3) exists. Lengths in mm, angles in degrees.
struct TestConstrainCommand: CADCommand {
    var spec: CommandSpec {
        CommandSpec(name: "TESTCONSTRAIN", summary: "Store a constraint (tests only)")
    }

    func run(_ invocation: Invocation, in tx: inout CAD.Transaction) throws -> CommandOutput {
        var cursor = invocation.cursor()
        guard let first = cursor.take(), case .word(let word) = first.value,
              let kind = CAD.Constraint.Kind(rawValue: word) else {
            throw cursor.error("unknown constraint kind")
        }
        var refs: [CAD.ID] = []
        while let next = cursor.peek(), case .reference = next.value {
            refs.append(try cursor.reference("object").reference.id)
        }
        var dimension: CAD.Constraint.Dimension?
        if kind.isDimension {
            let driven = cursor.takeWord(["DRIVEN"]) != nil
            var value = try cursor.number("value")
            if kind == .angle {
                value *= Double.pi / 180
            }
            dimension = CAD.Constraint.Dimension(value: value, isDriving: !driven)
        }
        try cursor.expectEnd()
        let id = tx.allocateID()
        try tx.apply(.addConstraint(id: id, CAD.Constraint(kind, refs: refs, dimension: dimension)))
        return CommandOutput(createdIDs: [id])
    }
}

final class SolverTests: XCTestCase {
    func makeSession() -> CADSession {
        var registry = CommandRegistry.standard
        try! registry.register(TestConstrainCommand())
        return CADSession(registry: registry)
    }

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
        let before = await session.snapshot()
        let result = await session.execute(command)
        XCTAssertFalse(result.succeeded, "\(command) should be refused", file: file, line: line)
        let after = await session.snapshot()
        XCTAssertEqual(before.document, after.document, "a refused command changes nothing", file: file, line: line)
        XCTAssertEqual(before.revision, after.revision, file: file, line: line)
        return result
    }

    func position(_ session: CADSession, _ id: CAD.ID) async -> SIMD2<Double> {
        await session.snapshot().document.position(of: id) ?? SIMD2(.nan, .nan)
    }

    func assertNear(_ a: SIMD2<Double>,
                    _ x: Double,
                    _ y: Double,
                    file: StaticString = #filePath,
                    line: UInt = #line) {
        XCTAssertEqual(a.x, x, accuracy: 1e-7, file: file, line: line)
        XCTAssertEqual(a.y, y, accuracy: 1e-7, file: file, line: line)
    }

    // MARK: solving

    func testHorizontalTurnsTheLineAboutItsMiddle() async throws {
        // Points #2 #3, line #4, constraint #5.
        let session = makeSession()
        await run(session, "LINE 0,0 100,10")
        let result = await run(session, "TESTCONSTRAIN horizontal #4")
        XCTAssertEqual(result.createdIDs, [5])
        // The ends move at right angles to the line, as little as they can: it turns about its middle.
        let a = await position(session, 2), b = await position(session, 3)
        XCTAssertEqual(a.y, 5, accuracy: 1e-7)
        XCTAssertEqual(b.y, 5, accuracy: 1e-7)
        assertNear((a + b) / 2, 50, 5)
    }

    func testDrivingDistanceMovesTheGeometryAndUndoRestoresIt() async throws {
        // Points #2 #3, line #4, fixed #5, distance #6.
        let session = makeSession()
        await run(session, "LINE 0,0 100,0")
        await run(session, "TESTCONSTRAIN fixed #2")
        await run(session, "TESTCONSTRAIN horizontal #4")
        await run(session, "TESTCONSTRAIN distance #4 60")
        let a = await position(session, 2), b = await position(session, 3)
        assertNear(a, 0, 0)
        assertNear(b, 60, 0)
        _ = await session.execute("U")
        let back = await position(session, 3)
        assertNear(back, 100, 0)
    }

    func testTangentLineAndCircle() async throws {
        // Points #2 #3, line #4, center #5, circle #6, constraint #7.
        let session = makeSession()
        await run(session, "LINE -50,0 50,0")
        await run(session, "CIRCLE 0,14 10")
        await run(session, "TESTCONSTRAIN fixed #4")
        await run(session, "TESTCONSTRAIN tangent #4 #6")
        let document = await session.snapshot().document
        let center = try XCTUnwrap(document.position(of: 5))
        guard case let .circle(_, radius)? = document.modelSpace.entities[6]?.curve else {
            return XCTFail("the circle is gone")
        }
        XCTAssertEqual(center.y, radius, accuracy: 1e-7)
    }

    func testRadiusOfAnArc() async throws {
        let session = makeSession()
        let created = await run(session, "ARC C 0,0 40,0 0,40").createdIDs
        let arc = try XCTUnwrap(created.first)
        await run(session, "TESTCONSTRAIN radius #\(arc) 25")
        let document = await session.snapshot().document
        guard case let .arc(c, s, e, _)? = document.modelSpace.entities[arc]?.curve else {
            return XCTFail("expected an arc")
        }
        let cp = try XCTUnwrap(document.position(of: c))
        XCTAssertEqual(cp.distance(to: try XCTUnwrap(document.position(of: s))), 25, accuracy: 1e-7)
        XCTAssertEqual(cp.distance(to: try XCTUnwrap(document.position(of: e))), 25, accuracy: 1e-7)
    }

    func testDrivenDimensionReportsTheGeometry() async throws {
        // Points #2 #3, line #4, driven #5, fixed #6, driving #7.
        let session = makeSession()
        await run(session, "LINE 0,0 100,0")
        await run(session, "TESTCONSTRAIN distance #4 DRIVEN 100")
        await run(session, "TESTCONSTRAIN fixed #2")
        await run(session, "TESTCONSTRAIN distance #2 #3 40")
        let driven = await session.snapshot().document.modelSpace.constraints[5]?.dimension?.value
        XCTAssertEqual(driven ?? 0, 40, accuracy: 1e-7)
    }

    // MARK: conflicts (done when: refused, names the set, changes nothing)

    func testConflictingConstraintIsRefusedAndNamed() async throws {
        // Points #2 #3, line #4, fixed #5; the distance would be #6.
        let session = makeSession()
        await run(session, "LINE 0,0 100,0")
        await run(session, "TESTCONSTRAIN fixed #4")
        let result = await refused(session, "TESTCONSTRAIN distance #4 50")
        XCTAssertEqual(result.conflicts, [5, 6])
        XCTAssertTrue(texts(result).contains("#5 and #6"), texts(result))
    }

    func testConflictSetLeavesOutConstraintsThatAreNotPartOfIt() async throws {
        // Points #2 #3, line #4, point #5, line #6; vertical #7, fixed #8 and #9; horizontal would be #10.
        let session = makeSession()
        await run(session, "LINE 0,0 100,10")
        await run(session, "LINE #4.end 100,60")
        await run(session, "TESTCONSTRAIN vertical #6")
        await run(session, "TESTCONSTRAIN fixed #2")
        await run(session, "TESTCONSTRAIN fixed #3")
        let result = await refused(session, "TESTCONSTRAIN horizontal #4")
        XCTAssertEqual(result.conflicts, [8, 9, 10])
    }

    func testParallelAndPerpendicularConflict() async throws {
        // Lines #4 and #7; parallel #8; perpendicular would be #9.
        let session = makeSession()
        await run(session, "LINE 0,0 100,0")
        await run(session, "LINE 0,20 100,30")
        await run(session, "TESTCONSTRAIN parallel #4 #7")
        let result = await refused(session, "TESTCONSTRAIN perpendicular #4 #7")
        XCTAssertEqual(result.conflicts, [8, 9])
    }

    func testRedundantConstraintIsRefused() async throws {
        let session = makeSession()
        await run(session, "LINE 0,0 100,0")
        await run(session, "TESTCONSTRAIN horizontal #4")
        let result = await refused(session, "TESTCONSTRAIN horizontal #4")
        XCTAssertEqual(result.conflicts, [5, 6])
        XCTAssertTrue(texts(result).contains("over-constrain"), texts(result))
    }

    func testUnsupportedReferenceIsRefused() async throws {
        let session = makeSession()
        await run(session, "LINE 0,0 100,0")
        await run(session, "CIRCLE 0,50 10")
        let result = await refused(session, "TESTCONSTRAIN parallel #4 #6")
        XCTAssertEqual(result.conflicts, [7])
    }

    // MARK: degrees of freedom

    func testDegreesOfFreedomOfARectangle() async throws {
        // Corners #2 to #5, lines #6 to #9.
        let session = makeSession()
        await run(session, "REC 0,0 120,80")
        var analysis = await session.constraintAnalysis()
        XCTAssertEqual(analysis.degreesOfFreedom, 8)
        XCTAssertEqual(analysis.underConstrained, [6, 7, 8, 9])

        let document = await session.snapshot().document
        var horizontal: [CAD.ID] = []
        var vertical: [CAD.ID] = []
        for id: CAD.ID in [6, 7, 8, 9] {
            guard case let .line(s, e)? = document.modelSpace.entities[id]?.curve,
                  let a = document.position(of: s), let b = document.position(of: e) else {
                return XCTFail("expected a line")
            }
            if a.y == b.y {
                horizontal.append(id)
            } else {
                vertical.append(id)
            }
        }
        XCTAssertEqual(horizontal.count, 2)
        for id in horizontal {
            await run(session, "TESTCONSTRAIN horizontal #\(id)")
        }
        for id in vertical {
            await run(session, "TESTCONSTRAIN vertical #\(id)")
        }
        analysis = await session.constraintAnalysis()
        XCTAssertEqual(analysis.degreesOfFreedom, 4)
        XCTAssertEqual(analysis.groups.count, 1)

        await run(session, "TESTCONSTRAIN fixed #2")
        await run(session, "TESTCONSTRAIN distance #\(horizontal[0]) 120")
        analysis = await session.constraintAnalysis()
        XCTAssertEqual(analysis.degreesOfFreedom, 1)
        XCTAssertFalse(analysis.underConstrained.isEmpty)

        await run(session, "TESTCONSTRAIN distance #\(vertical[0]) 50")
        analysis = await session.constraintAnalysis()
        XCTAssertEqual(analysis.degreesOfFreedom, 0)
        XCTAssertEqual(analysis.fullyConstrained, [6, 7, 8, 9])

        // The height followed the new dimension, and the width stayed.
        let after = await session.snapshot().document
        let ys = after.modelSpace.points.values.map { $0.position.y }
        XCTAssertEqual((ys.max() ?? 0) - (ys.min() ?? 0), 50, accuracy: 1e-7)
        let xs = after.modelSpace.points.values.map { $0.position.x }
        XCTAssertEqual((xs.max() ?? 0) - (xs.min() ?? 0), 120, accuracy: 1e-7)
    }

    func testDegreesOfFreedomOfCirclesAndArcs() async throws {
        let session = makeSession()
        await run(session, "CIRCLE 0,0 10")
        await run(session, "ARC C 50,0 70,0 50,20")
        let analysis = await session.constraintAnalysis()
        XCTAssertEqual(analysis.degreesOfFreedom, 3 + 5)
    }

    // MARK: groups

    func testOnlyTheChangedGroupIsSolved() async throws {
        let session = makeSession()
        await run(session, "LINE 0,0 100,0")
        await run(session, "TESTCONSTRAIN horizontal #4")
        await run(session, "LINE 0,50 100,60")
        let document = await session.snapshot().document
        // A new constraint on the second line: the first group is not solved again.
        let solver = CAD.NewtonSolver()
        let result = try solver.solve(document, previous: nil, changed: [6, 7], held: [])
        XCTAssertEqual(result.solvedConstraints, [])
        let all = try solver.solve(document, previous: nil, changed: nil, held: [])
        XCTAssertEqual(all.solvedConstraints, [5])
        XCTAssertTrue(all.isEmpty)
    }

    func testPreviewShowsTheSolvedGeometry() async throws {
        let session = makeSession()
        await run(session, "LINE 0,0 100,10")
        let preview = await session.preview("TESTCONSTRAIN horizontal #4")
        XCTAssertTrue(preview.succeeded)
        guard case let .line(a, b)? = preview.shapes.first?.primitive else {
            return XCTFail("expected the line in the preview")
        }
        XCTAssertEqual(a.y, 5, accuracy: 1e-7)
        XCTAssertEqual(b.y, 5, accuracy: 1e-7)
        let revision = await session.snapshot().revision
        XCTAssertEqual(revision, 1)
    }

    func testCommandsOnConstrainedGeometryAreSolved() async throws {
        // A circle with a driving radius: SCALE doubles the circle and its dimension (step 9.6). A fixed
        // center blocks a MOVE, which is refused.
        let session = makeSession()
        await run(session, "CIRCLE 0,0 10")
        await run(session, "TESTCONSTRAIN radius #3 10")
        await run(session, "SCALE #3 0,0 2")
        let scaled = await session.snapshot().document.modelSpace.entities[3]?.curve
        guard case let .circle(_, radius)? = scaled else {
            return XCTFail("expected the circle")
        }
        XCTAssertEqual(radius, 20, accuracy: 1e-7)
        let dimension = await session.snapshot().document.modelSpace.constraints[4]?.dimension?.value
        XCTAssertEqual(dimension ?? 0, 20, accuracy: 1e-7)
        await run(session, "TESTCONSTRAIN fixed #2")
        let move = await session.execute("MOVE #3 0,0 @30,0")
        XCTAssertFalse(move.succeeded)
        let center = await position(session, 2)
        assertNear(center, 0, 0)
    }

    func testConstraintsSurviveSaveAndLoad() async throws {
        let session = makeSession()
        await run(session, "LINE 0,0 100,10")
        await run(session, "TESTCONSTRAIN horizontal #4")
        let json = try await session.save()
        let other = makeSession()
        try await other.load(json: json)
        let again = try await other.save()
        XCTAssertEqual(json, again)
        let analysis = await other.constraintAnalysis()
        XCTAssertEqual(analysis.degreesOfFreedom, 3)
    }
}
