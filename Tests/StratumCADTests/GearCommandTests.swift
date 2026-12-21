import XCTest
import StratumCAD

final class GearCommandTests: XCTestCase {
    func texts(_ result: CommandResult) -> String {
        result.messages.map { $0.text }.joined(separator: "\n")
    }

    // MARK: the gear

    func testStandardGearHasTheStandardDiameters() async throws {
        let session = CADSession()
        let result = await session.execute("GEAR 2 20 0,0")
        XCTAssertTrue(result.succeeded, texts(result))
        let text = texts(result)
        XCTAssertTrue(text.contains("Pitch diameter 40, outside diameter 44, root diameter 35"), text)
        XCTAssertTrue(text.contains("base diameter 37.5877"), text)
        XCTAssertTrue(text.contains("circular pitch 6.2832"), text)
        XCTAssertTrue(text.contains("tooth thickness 3.1416"), text)
    }

    func testEveryToothHasSixSegmentsWhenTheRootIsInsideTheBaseCircle() async throws {
        // 20 teeth at 20 degrees: radial line, flank, tip arc, flank, radial line, root arc.
        let session = CADSession()
        let result = await session.execute("GEAR 2 20 0,0")
        XCTAssertEqual(result.createdIDs.count, 20 * 6)
    }

    func testEveryToothHasFourSegmentsWhenTheRootIsOutsideTheBaseCircle() async throws {
        // 60 teeth: the involute starts on the root circle.
        let session = CADSession()
        let result = await session.execute("GEAR 1 60 0,0")
        XCTAssertTrue(result.succeeded, texts(result))
        XCTAssertEqual(result.createdIDs.count, 60 * 4)
    }

    func testAllPointsAreBetweenTheRootAndTheOutsideCircle() async throws {
        let session = CADSession()
        let result = await session.execute("GEAR 2 20 10,5")
        XCTAssertTrue(result.succeeded, texts(result))
        let document = await session.snapshot().document
        var smallest = Double.infinity
        var largest = 0.0
        for point in document.modelSpace.points.values {
            let distance = (point.position - SIMD2<Double>(10, 5)).length
            if distance < 1 {
                continue
            }
            smallest = Swift.min(smallest, distance)
            largest = Swift.max(largest, distance)
        }
        XCTAssertEqual(smallest, 17.5, accuracy: 1e-9)
        XCTAssertEqual(largest, 22, accuracy: 1e-9)
    }

    func testBoreIsACircleOnTheCenter() async throws {
        let session = CADSession()
        let result = await session.execute("GEAR 2 20 0,0 BORE 8")
        XCTAssertTrue(result.succeeded, texts(result))
        XCTAssertEqual(result.createdIDs.count, 20 * 6 + 1)
        let document = await session.snapshot().document
        let last = try XCTUnwrap(result.createdIDs.last)
        let entity = try XCTUnwrap(document.modelSpace.entities[last])
        guard case let .circle(_, radius) = entity.curve else {
            XCTFail("the bore is not a circle")
            return
        }
        XCTAssertEqual(radius, 4, accuracy: 1e-9)
    }

    func testProfileShiftMovesTheOutsideAndRootCircles() async throws {
        let session = CADSession()
        let result = await session.execute("GEAR 2 20 0,0 X 0.5")
        XCTAssertTrue(result.succeeded, texts(result))
        XCTAssertTrue(texts(result).contains("outside diameter 46, root diameter 37"), texts(result))
    }

    func testOptionsCanComeInAnyOrderAndAliasWorks() async throws {
        let session = CADSession()
        let result = await session.execute("SPUR 2 20 0,0 BORE 8 PA 25 BACKLASH 0.05")
        XCTAssertTrue(result.succeeded, texts(result))
        XCTAssertTrue(texts(result).contains("pressure angle 25 degrees"), texts(result))
    }

    func testFewTeethSayThatTheRootIsNotUndercut() async throws {
        let session = CADSession()
        let result = await session.execute("GEAR 2 12 0,0")
        XCTAssertTrue(result.succeeded, texts(result))
        XCTAssertTrue(texts(result).contains("undercut"), texts(result))
    }

    func testOneUndoStepRemovesTheWholeGear() async throws {
        let session = CADSession()
        _ = await session.execute("GEAR 2 20 0,0")
        _ = await session.undo()
        let document = await session.snapshot().document
        XCTAssertTrue(document.modelSpace.entities.isEmpty)
    }

    // MARK: refused

    func testRefusals() async throws {
        let session = CADSession()
        let commands = [
            "GEAR 2 5 0,0",                       // too few teeth
            "GEAR 2 301 0,0",                     // too many teeth
            "GEAR 0 20 0,0",                      // no module
            "GEAR 2 20 0,0 PA 50",                // pressure angle out of range
            "GEAR 2 20 0,0 PA 20 PA 20",          // twice
            "GEAR 2 20 0,0 BORE 40",              // bore larger than the root circle
            "GEAR 2 20 0,0 BACKLASH -1",          // negative backlash
            "GEAR 2 20 0,0 SIZE 4"                // unknown option
        ]
        for command in commands {
            let result = await session.execute(command)
            XCTAssertFalse(result.succeeded, command)
        }
        let document = await session.snapshot().document
        XCTAssertTrue(document.modelSpace.entities.isEmpty)
    }
}
