import XCTest
import StratumCAD

/// Step 9.4: the drawing's own parameters, evaluated with cycle rejection, and dimensions that follow them.
final class DocumentParametersTests: XCTestCase {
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

    func value(_ document: CAD.Document, _ name: String) -> Double? {
        (try? document.parameterValues())?[name.lowercased()]?.value
    }

    func dimension(_ document: CAD.Document, _ id: CAD.ID) -> CAD.Constraint.Dimension? {
        document.modelSpace.constraints[id]?.dimension
    }

    let eps = 1e-6

    /// A horizontal line fixed at its start, with the plate parameters of the spec.
    func plate(_ session: CADSession) async throws -> (line: CAD.ID, dim: CAD.ID) {
        await run(session, "PARAMETERS SET stock_w 300mm")
        await run(session, "PAR SET margin 10mm")
        await run(session, "PAR SET pocket_w (stock_w - 2 * margin)")
        let line = try await created(session, "LINE 0,0 100,0")
        await run(session, "GC HORIZONTAL #\(line)")
        await run(session, "GC FIX #\(line).start")
        let dim = try await created(session, "DCON ALIGNED #\(line) pocket_w")
        return (line, dim)
    }

    // MARK: done when

    func testPocketFollowsStockAndMovesTheGeometry() async throws {
        let session = CADSession()
        let (line, dim) = try await plate(session)
        var d = await session.snapshot().document
        XCTAssertEqual(value(d, "pocket_w") ?? 0, 280, accuracy: eps)
        XCTAssertEqual(length(d, line), 280, accuracy: eps)
        XCTAssertEqual(dimension(d, dim)?.expression, "pocket_w")

        let result = await run(session, "PAR SET stock_w 400mm")
        XCTAssertTrue(texts(result).contains("pocket_w"), texts(result))
        XCTAssertTrue(texts(result).contains("dimension #\(dim)"), texts(result))
        d = await session.snapshot().document
        XCTAssertEqual(value(d, "pocket_w") ?? 0, 380, accuracy: eps)
        XCTAssertEqual(dimension(d, dim)?.value ?? 0, 380, accuracy: eps)
        XCTAssertEqual(length(d, line), 380, accuracy: eps)
        XCTAssertEqual(ends(d, line).0.x, 0, accuracy: eps)

        // One undo step: the parameter, the dimension and the geometry come back together.
        await run(session, "UNDO")
        d = await session.snapshot().document
        XCTAssertEqual(value(d, "pocket_w") ?? 0, 280, accuracy: eps)
        XCTAssertEqual(dimension(d, dim)?.value ?? 0, 280, accuracy: eps)
        XCTAssertEqual(length(d, line), 280, accuracy: eps)
    }

    func testExpressionsInDimensionsAndAngles() async throws {
        let session = CADSession()
        await run(session, "PAR SET w 120mm")
        await run(session, "PAR SET tilt 30deg")
        let l1 = try await created(session, "LINE 0,0 100,0")
        let l2 = try await created(session, "LINE 0,0 50,40")
        await run(session, "GC FIX #\(l1)")
        await run(session, "GC C #\(l1).start #\(l2).start")
        let len = try await created(session, "DCON A #\(l2) w/2")
        let ang = try await created(session, "DCON AN #\(l1) #\(l2) tilt")
        var d = await session.snapshot().document
        XCTAssertEqual(dimension(d, len)?.expression, "w/2")
        XCTAssertEqual(length(d, l2), 60, accuracy: eps)

        await run(session, "PAR SET tilt 45deg")
        await run(session, "PAR SET w 200mm")
        d = await session.snapshot().document
        let (a, b) = ends(d, l2)
        XCTAssertEqual(atan2(b.y - a.y, b.x - a.x) * 180 / .pi, 45, accuracy: 1e-5)
        XCTAssertEqual(length(d, l2), 100, accuracy: eps)
        XCTAssertEqual(dimension(d, ang)?.value ?? 0, .pi / 4, accuracy: eps)
    }

    func testHorizontalDistanceKeepsItsDirection() async throws {
        let session = CADSession()
        await run(session, "PAR SET span 50mm")
        let line = try await created(session, "LINE 100,0 20,0")
        await run(session, "GC FIX #\(line).start")
        await run(session, "GC H #\(line)")
        let dim = try await created(session, "DCON H #\(line) span")
        await run(session, "PAR SET span 70mm")
        let d = await session.snapshot().document
        XCTAssertEqual(ends(d, line).1.x, 30, accuracy: eps)
        XCTAssertEqual(dimension(d, dim)?.value ?? 0, -70, accuracy: eps)
    }

    // MARK: rules

    func testCyclesAreRefused() async throws {
        let session = CADSession()
        await run(session, "PAR SET a 10mm")
        await run(session, "PAR SET b a*2")
        var result = await refused(session, "PAR SET a b/2")
        XCTAssertTrue(texts(result).contains("circle"), texts(result))
        result = await refused(session, "PAR SET c c+1mm")
        XCTAssertTrue(texts(result).contains("circle"), texts(result))
        let d = await session.snapshot().document
        XCTAssertEqual(value(d, "b") ?? 0, 20, accuracy: eps)
    }

    func testUnits() async throws {
        let session = CADSession()
        await run(session, "PAR SET count 3")
        await run(session, "PAR SET count 4")
        await run(session, "PAR SET len 2in")
        let d = await session.snapshot().document
        XCTAssertEqual(d.parameters.parameter(named: "count")?.unit, .unitless)
        XCTAssertEqual(d.parameters.parameter(named: "len")?.unit, .millimetre)
        XCTAssertEqual(d.parameters.parameter(named: "len")?.expression, "2in")
        XCTAssertEqual(value(d, "len") ?? 0, 50.8, accuracy: eps)
        await refused(session, "PAR SET count 5mm+1")
    }

    func testDrawingParametersWorkOnTheCommandLineAndHideGlobalOnes() async throws {
        let session = CADSession()
        await run(session, "PARAM w 5mm")
        await run(session, "PAR SET w 50mm")
        let circle = try await created(session, "CIRCLE 0,0 w")
        let d = await session.snapshot().document
        guard case let .circle(_, r)? = d.modelSpace.entities[circle]?.curve else {
            return XCTFail("no circle")
        }
        XCTAssertEqual(r, 50, accuracy: eps)
    }

    func testGlobalParametersStayOutOfTheFile() async throws {
        let session = CADSession()
        await run(session, "PARAM g 5mm")
        await run(session, "PAR SET d 10mm")
        let line = try await created(session, "LINE 0,0 100,0")
        var result = await refused(session, "PAR SET x g*2")
        XCTAssertTrue(texts(result).contains("global"), texts(result))
        result = await refused(session, "DCON A #\(line) d+g")
        XCTAssertTrue(texts(result).contains("global"), texts(result))
        // A global parameter alone is read once, as before.
        let dim = try await created(session, "DCON A #\(line) g*4")
        let d = await session.snapshot().document
        XCTAssertNil(dimension(d, dim)?.expression)
        XCTAssertEqual(length(d, line), 20, accuracy: eps)
    }

    func testDeleteIsRefusedWhileUsed() async throws {
        let session = CADSession()
        let (_, dim) = try await plate(session)
        var result = await refused(session, "PAR DELETE stock_w")
        XCTAssertTrue(texts(result).contains("pocket_w"), texts(result))
        result = await refused(session, "PAR DELETE pocket_w")
        XCTAssertTrue(texts(result).contains("dimension #\(dim)"), texts(result))
        await refused(session, "PAR DELETE nothing")
        await run(session, "ERASE #\(dim)")
        await run(session, "PAR DELETE pocket_w")
        await run(session, "PAR DELETE margin")
        let d = await session.snapshot().document
        XCTAssertEqual(d.parameters.all.map(\.name), ["stock_w"])
    }

    func testValuesADimensionCannotTakeAreRefused() async throws {
        let session = CADSession()
        let (line, _) = try await plate(session)
        await refused(session, "PAR SET stock_w 20mm")      // pocket_w would be 0
        await refused(session, "PAR SET pocket_w 5deg")     // an angle for a length
        await refused(session, "PAR SET margin 10deg")      // pocket_w no longer evaluates
        let d = await session.snapshot().document
        XCTAssertEqual(length(d, line), 280, accuracy: eps)
    }

    func testNumbersAndDrivenUnlink() async throws {
        let session = CADSession()
        let (line, dim) = try await plate(session)
        await run(session, "DCON EDIT #\(dim) 150")
        var d = await session.snapshot().document
        XCTAssertNil(dimension(d, dim)?.expression)
        await run(session, "PAR SET stock_w 500mm")
        d = await session.snapshot().document
        XCTAssertEqual(length(d, line), 150, accuracy: eps)

        await run(session, "DCON EDIT #\(dim) pocket_w")
        d = await session.snapshot().document
        XCTAssertEqual(length(d, line), 480, accuracy: eps)
        await run(session, "DCON EDIT #\(dim) DRIVEN")
        d = await session.snapshot().document
        XCTAssertNil(dimension(d, dim)?.expression)
    }

    func testListAndBadInput() async throws {
        let session = CADSession()
        var result = await run(session, "PAR LIST")
        XCTAssertEqual(texts(result), "The drawing has no parameters")
        _ = try await plate(session)
        result = await run(session, "PAR LIST")
        XCTAssertEqual(texts(result), "stock_w = 300 mm\nmargin = 10 mm\npocket_w = 280 mm (stock_w - 2 * margin)")
        await refused(session, "PAR")
        await refused(session, "PAR BOGUS")
        await refused(session, "PAR SET")
        await refused(session, "PAR SET x")
        await refused(session, "PAR SET 1x 5mm")
        await refused(session, "PAR SET pi 5mm")
        await refused(session, "PAR SET x 5mm 6mm")
        await refused(session, "PAR SET x nothing_here")
        await refused(session, "PAR SET x 10,10")
    }

    // MARK: file

    func testSaveAndLoad() async throws {
        let session = CADSession()
        let (line, dim) = try await plate(session)
        let json = try await session.save()
        let other = CADSession()
        try await other.load(json: json)
        let again = try await other.save()
        XCTAssertEqual(json, again)
        await run(other, "PAR SET stock_w 250mm")
        let d = await other.snapshot().document
        XCTAssertEqual(dimension(d, dim)?.expression, "pocket_w")
        XCTAssertEqual(length(d, line), 230, accuracy: eps)
    }

    func testFileWithACycleIsRefused() async throws {
        let session = CADSession()
        await run(session, "PAR SET a 10mm")
        await run(session, "PAR SET b a*2")
        let json = try await session.save()
        XCTAssertTrue(json.contains("\"10mm\""))
        let broken = json.replacingOccurrences(of: "\"10mm\"", with: "\"b\"")
        let other = CADSession()
        do {
            try await other.load(json: broken)
            XCTFail("a file whose parameters depend on each other in a circle should be refused")
        } catch {
            XCTAssertTrue("\(error)".contains("circle"), "\(error)")
        }
    }
}
