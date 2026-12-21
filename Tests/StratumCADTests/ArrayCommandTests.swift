import XCTest
import StratumCAD

final class ArrayCommandTests: XCTestCase {
    func texts(_ result: CommandResult) -> String {
        result.messages.map { $0.text }.joined(separator: "\n")
    }

    /// The centers of every circle in the drawing, sorted by x and then y.
    func circleCenters(_ session: CADSession) async -> [SIMD2<Double>] {
        let space = await session.snapshot().document.modelSpace
        var centers: [SIMD2<Double>] = []
        for entity in space.entities.values {
            if case let .circle(center, _) = entity.curve, let point = space.points[center] {
                centers.append(point.position)
            }
        }
        return centers.sorted { a, b in
            a.x == b.x ? a.y < b.y : a.x < b.x
        }
    }

    func assertCenter(_ actual: SIMD2<Double>,
                      _ x: Double,
                      _ y: Double,
                      file: StaticString = #filePath,
                      line: UInt = #line) {
        XCTAssertEqual(actual.x, x, accuracy: 1e-9, file: file, line: line)
        XCTAssertEqual(actual.y, y, accuracy: 1e-9, file: file, line: line)
    }

    // MARK: rectangular

    func testRectangularArrayMakesTheGrid() async throws {
        // Layer 0 is #1, the circle's center is #2 and the circle is #3.
        let session = CADSession()
        _ = await session.execute("CIRCLE 0,0 5")
        let result = await session.execute("ARRAY #3 RECT 2 3 20 30")
        XCTAssertTrue(result.succeeded, texts(result))
        XCTAssertEqual(result.createdIDs.count, 5)

        let centers = await circleCenters(session)
        XCTAssertEqual(centers.count, 6)
        let expected: [(Double, Double)] = [(0, 0), (0, 20), (30, 0), (30, 20), (60, 0), (60, 20)]
        for (center, want) in zip(centers, expected) {
            assertCenter(center, want.0, want.1)
        }
    }

    func testNegativeDistancesGoTheOtherWay() async throws {
        let session = CADSession()
        _ = await session.execute("CIRCLE 0,0 5")
        let result = await session.execute("AR #3 RECT 2 2 -10 -10")
        XCTAssertTrue(result.succeeded, texts(result))
        let centers = await circleCenters(session)
        XCTAssertEqual(centers.count, 4)
        assertCenter(centers[0], -10, -10)
        assertCenter(centers[1], -10, 0)
        assertCenter(centers[2], 0, -10)
        assertCenter(centers[3], 0, 0)
    }

    func testOneRowIsAStraightLine() async throws {
        let session = CADSession()
        _ = await session.execute("CIRCLE 0,0 5")
        let result = await session.execute("ARRAY #3 RECT 1 4 0 15")
        XCTAssertTrue(result.succeeded, texts(result))
        let centers = await circleCenters(session)
        XCTAssertEqual(centers.count, 4)
        assertCenter(centers[3], 45, 0)
    }

    func testCopiesOfARectangleKeepItsCornersTogether() async throws {
        // The four lines are #6 to #9 and share their corners; every copy gets corners of its own.
        let session = CADSession()
        _ = await session.execute("REC 0,0 40,30")
        let result = await session.execute("ARRAY #6 #7 #8 #9 RECT 1 2 0 100")
        XCTAssertTrue(result.succeeded, texts(result))
        XCTAssertEqual(result.createdIDs.count, 4)
        let document = await session.snapshot().document
        XCTAssertEqual(document.modelSpace.points.count, 8)
        XCTAssertEqual(document.modelSpace.entities.count, 8)
    }

    func testAnArrayIsOneUndoStep() async throws {
        let session = CADSession()
        _ = await session.execute("CIRCLE 0,0 5")
        _ = await session.execute("ARRAY #3 RECT 3 3 10 10")
        let before = await circleCenters(session)
        XCTAssertEqual(before.count, 9)
        _ = await session.execute("U")
        let after = await circleCenters(session)
        XCTAssertEqual(after.count, 1)
    }

    func testRectangularArrayRefusesWhatWouldChangeNothing() async throws {
        let session = CADSession()
        _ = await session.execute("CIRCLE 0,0 5")
        for command in ["ARRAY #3 RECT 1 1 10 10",
                        "ARRAY #3 RECT 0 3 10 10",
                        "ARRAY #3 RECT 2 3 0 10",
                        "ARRAY #3 RECT 2 3 10 0",
                        "ARRAY #3 RECT 2.5 3 10 10",
                        "ARRAY #3 RECT 200 200 10 10",
                        "ARRAY #3 RECT 2 3 10"] {
            let result = await session.execute(command)
            XCTAssertFalse(result.succeeded, command)
        }
        let centers = await circleCenters(session)
        XCTAssertEqual(centers.count, 1)
    }

    // MARK: polar

    func testPolarArrayOverAFullCircleDividesItByTheCount() async throws {
        let session = CADSession()
        _ = await session.execute("CIRCLE 10,0 2")
        let result = await session.execute("ARRAY #3 POLAR 0,0 4")
        XCTAssertTrue(result.succeeded, texts(result))
        XCTAssertEqual(result.createdIDs.count, 3)
        let centers = await circleCenters(session)
        XCTAssertEqual(centers.count, 4)
        // Quarter turns are exact: 10,0 then 0,10 then -10,0 then 0,-10
        assertCenter(centers[0], -10, 0)
        assertCenter(centers[1], 0, -10)
        assertCenter(centers[2], 0, 10)
        assertCenter(centers[3], 10, 0)
    }

    func testPolarArrayOverPartOfACirclePutsTheLastItemAtTheEnd() async throws {
        let session = CADSession()
        _ = await session.execute("CIRCLE 10,0 1")
        let result = await session.execute("ARRAY #3 POLAR 0,0 3 90")
        XCTAssertTrue(result.succeeded, texts(result))
        let centers = await circleCenters(session)
        XCTAssertEqual(centers.count, 3)
        let r = 10 * cos(Double.pi / 4)
        assertCenter(centers[0], 0, 10)
        assertCenter(centers[1], r, r)
        assertCenter(centers[2], 10, 0)
    }

    func testANegativeAngleGoesClockwise() async throws {
        let session = CADSession()
        _ = await session.execute("CIRCLE 10,0 1")
        let result = await session.execute("ARRAY #3 POLAR 0,0 2 -90")
        XCTAssertTrue(result.succeeded, texts(result))
        let centers = await circleCenters(session)
        XCTAssertEqual(centers.count, 2)
        assertCenter(centers[0], 0, -10)
        assertCenter(centers[1], 10, 0)
    }

    func testItemsTurnWithTheirPlaceByDefault() async throws {
        // A line along X, 10 from the center, turned a quarter: it ends up along Y.
        let session = CADSession()
        _ = await session.execute("LINE 10,0 20,0")
        let result = await session.execute("ARRAY #4 POLAR 0,0 2 90")
        XCTAssertTrue(result.succeeded, texts(result))
        let space = await session.snapshot().document.modelSpace
        var found = false
        for entity in space.entities.values {
            guard case let .line(start, end) = entity.curve,
                  let a = space.points[start]?.position,
                  let b = space.points[end]?.position else {
                continue
            }
            if abs(a.x) < 1e-9 && abs(b.x) < 1e-9 {
                found = true
                XCTAssertEqual(a.y, 10, accuracy: 1e-9)
                XCTAssertEqual(b.y, 20, accuracy: 1e-9)
            }
        }
        XCTAssertTrue(found, "no line along Y")
    }

    func testNKeepsTheItemsFacingTheSameWay() async throws {
        // The same line, not turned: the middle goes from 15,0 to 0,15 and the line stays along X.
        let session = CADSession()
        _ = await session.execute("LINE 10,0 20,0")
        let result = await session.execute("ARRAY #4 POLAR 0,0 2 90 N")
        XCTAssertTrue(result.succeeded, texts(result))
        let space = await session.snapshot().document.modelSpace
        var found = false
        for entity in space.entities.values {
            guard case let .line(start, end) = entity.curve,
                  let a = space.points[start]?.position,
                  let b = space.points[end]?.position else {
                continue
            }
            if abs(a.y - 15) < 1e-9 {
                found = true
                XCTAssertEqual(b.y, 15, accuracy: 1e-9)
                XCTAssertEqual(a.x, -5, accuracy: 1e-9)
                XCTAssertEqual(b.x, 5, accuracy: 1e-9)
            }
        }
        XCTAssertTrue(found, "no line at y = 15")
    }

    func testTheCenterCanBeAReference() async throws {
        let session = CADSession()
        _ = await session.execute("CIRCLE 50,50 3")          // center #2, circle #3
        _ = await session.execute("CIRCLE 60,50 1")          // center #4, circle #5
        let result = await session.execute("ARRAY #5 POLAR #3.center 2 180")
        XCTAssertTrue(result.succeeded, texts(result))
        let centers = await circleCenters(session)
        XCTAssertEqual(centers.count, 3)
        assertCenter(centers[0], 40, 50)
    }

    func testPolarArrayRefusesWhatWouldChangeNothing() async throws {
        let session = CADSession()
        _ = await session.execute("CIRCLE 10,0 2")
        for command in ["ARRAY #3 POLAR 0,0 1",
                        "ARRAY #3 POLAR 0,0 0",
                        "ARRAY #3 POLAR 0,0 4 0",
                        "ARRAY #3 POLAR 0,0 4 400",
                        "ARRAY #3 POLAR 0,0",
                        "ARRAY #3 POLAR"] {
            let result = await session.execute(command)
            XCTAssertFalse(result.succeeded, command)
        }
        let centers = await circleCenters(session)
        XCTAssertEqual(centers.count, 1)
    }

    // MARK: both

    func testNeedsObjectsAndAKnownType() async throws {
        let session = CADSession()
        _ = await session.execute("CIRCLE 0,0 5")
        for command in ["ARRAY", "ARRAY RECT 2 2 10 10", "ARRAY #3", "ARRAY #3 DIAMOND 2 2 10 10"] {
            let result = await session.execute(command)
            XCTAssertFalse(result.succeeded, command)
        }
    }

    func testAnArrayOfAPolylineKeepsItsPath() async throws {
        let session = CADSession()
        _ = await session.execute("PL 0,0 @40,0 @0,30")      // points #2 to #4, segments #5 and #6, path #7
        let result = await session.execute("ARRAY #5 RECT 1 3 0 60")
        XCTAssertTrue(result.succeeded, texts(result))
        // Two segments and a path record for each of the two copies
        XCTAssertEqual(result.createdIDs.count, 6)
        let space = await session.snapshot().document.modelSpace
        XCTAssertEqual(space.paths.count, 3)
    }

    func testArrayCanBeFoundByItsSpec() async throws {
        let session = CADSession()
        let spec = session.spec(for: "AR")
        XCTAssertEqual(spec?.name, "ARRAY")
    }
}
