import XCTest
import StratumCAD

final class GlobalParametersCommandTests: XCTestCase {
    func makeSession() async throws -> CADSession {
        let session = CADSession()
        try await session.setParameter(CAD.Parameter(name: "stock_w", expression: "300 mm"))
        try await session.setParameter(CAD.Parameter(name: "margin", expression: "10 mm"))
        try await session.setParameter(CAD.Parameter(name: "pocket_w", expression: "stock_w - 2 * margin"))
        try await session.setParameter(CAD.Parameter(name: "depth", unit: .inch, expression: "1"))
        try await session.setParameter(CAD.Parameter(name: "tilt", unit: .degree, expression: "90"))
        try await session.setParameter(CAD.Parameter(name: "sides", unit: .unitless, expression: "6"))
        return session
    }

    func radius(of id: CAD.ID, in session: CADSession) async throws -> Double {
        let document = await session.snapshot().document
        let entity = try XCTUnwrap(document.modelSpace.entities[id])
        guard case let .circle(_, radius) = entity.curve else {
            XCTFail("not a circle")
            return 0
        }
        return radius
    }

    func lineEnd(of id: CAD.ID, in session: CADSession) async throws -> SIMD2<Double> {
        let document = await session.snapshot().document
        let entity = try XCTUnwrap(document.modelSpace.entities[id])
        guard case let .line(_, end) = entity.curve else {
            XCTFail("not a line")
            return .zero
        }
        return try XCTUnwrap(document.position(of: end))
    }

    // MARK: lengths

    func testLengthFromAParameterName() async throws {
        let session = try await makeSession()
        let result = await session.execute("CIRCLE 0,0 stock_w")
        XCTAssertTrue(result.succeeded, "\(result.messages)")
        let r = try await radius(of: result.createdIDs[0], in: session)
        XCTAssertEqual(r, 300, accuracy: 1e-9)
    }

    func testLengthFromAnExpression() async throws {
        let session = try await makeSession()
        let result = await session.execute("CIRCLE 0,0 pocket_w/2")
        XCTAssertTrue(result.succeeded, "\(result.messages)")
        let r = try await radius(of: result.createdIDs[0], in: session)
        XCTAssertEqual(r, 140, accuracy: 1e-9)
    }

    func testExpressionInParenthesesWithSpaces() async throws {
        let session = try await makeSession()
        let result = await session.execute("CIRCLE 0,0 (pocket_w / 4 + 5mm)")
        XCTAssertTrue(result.succeeded, "\(result.messages)")
        let r = try await radius(of: result.createdIDs[0], in: session)
        XCTAssertEqual(r, 75, accuracy: 1e-9)
    }

    func testParameterInInchesIsConvertedToMillimetres() async throws {
        let session = try await makeSession()
        let result = await session.execute("CIRCLE 0,0 depth")
        XCTAssertTrue(result.succeeded, "\(result.messages)")
        let r = try await radius(of: result.createdIDs[0], in: session)
        XCTAssertEqual(r, 25.4, accuracy: 1e-9)
    }

    func testPlainNumberExpressionUsesTheDocumentUnit() async throws {
        let session = try await makeSession()
        let result = await session.execute("CIRCLE 0,0 (2 * 5)")
        XCTAssertTrue(result.succeeded, "\(result.messages)")
        let r = try await radius(of: result.createdIDs[0], in: session)
        XCTAssertEqual(r, 10, accuracy: 1e-9)
    }

    func testTheDiameterOptionStillWorks() async throws {
        let session = try await makeSession()
        let result = await session.execute("CIRCLE 0,0 D pocket_w")
        XCTAssertTrue(result.succeeded, "\(result.messages)")
        let r = try await radius(of: result.createdIDs[0], in: session)
        XCTAssertEqual(r, 140, accuracy: 1e-9)
    }

    // MARK: points

    func testPointsMadeOfParameters() async throws {
        let session = try await makeSession()
        let result = await session.execute("LINE 0,0 @stock_w,margin*2")
        XCTAssertTrue(result.succeeded, "\(result.messages)")
        let end = try await lineEnd(of: result.createdIDs[0], in: session)
        XCTAssertEqual(end.x, 300, accuracy: 1e-9)
        XCTAssertEqual(end.y, 20, accuracy: 1e-9)
    }

    func testAbsolutePointStartingWithAName() async throws {
        let session = try await makeSession()
        let result = await session.execute("LINE 0,0 margin,pocket_w")
        XCTAssertTrue(result.succeeded, "\(result.messages)")
        let end = try await lineEnd(of: result.createdIDs[0], in: session)
        XCTAssertEqual(end.x, 10, accuracy: 1e-9)
        XCTAssertEqual(end.y, 280, accuracy: 1e-9)
    }

    func testPolarPointWithAnAngleParameter() async throws {
        let session = try await makeSession()
        let result = await session.execute("LINE 0,0 @margin<tilt")
        XCTAssertTrue(result.succeeded, "\(result.messages)")
        let end = try await lineEnd(of: result.createdIDs[0], in: session)
        XCTAssertEqual(end.x, 0, accuracy: 1e-9)
        XCTAssertEqual(end.y, 10, accuracy: 1e-9)
    }

    func testPlainPointsAreUnchanged() async throws {
        let session = try await makeSession()
        let result = await session.execute("LINE 0,0 @100,50")
        XCTAssertTrue(result.succeeded, "\(result.messages)")
        let end = try await lineEnd(of: result.createdIDs[0], in: session)
        XCTAssertEqual(end, SIMD2<Double>(100, 50))
    }

    // MARK: numbers and integers

    func testIntegerFromAParameter() async throws {
        let session = try await makeSession()
        let result = await session.execute("POLYGON sides 0,0 I 50")
        XCTAssertTrue(result.succeeded, "\(result.messages)")
    }

    // MARK: refusals

    func testUnknownParameterPointsAtTheToken() async throws {
        let session = try await makeSession()
        let result = await session.execute("CIRCLE 0,0 nothing_w")
        XCTAssertFalse(result.succeeded)
        let message = try XCTUnwrap(result.errorMessage)
        XCTAssertTrue(message.text.contains("unknown parameter"), message.text)
        XCTAssertEqual(message.range, 11..<20)
        let document = await session.snapshot().document
        XCTAssertTrue(document.modelSpace.entities.isEmpty)
    }

    func testAnAngleIsNotALength() async throws {
        let session = try await makeSession()
        let result = await session.execute("CIRCLE 0,0 tilt")
        XCTAssertFalse(result.succeeded)
        XCTAssertTrue(result.errorMessage?.text.contains("angle") ?? false, "\(result.messages)")
    }

    func testALengthIsNotAnAngle() async throws {
        let session = try await makeSession()
        let result = await session.execute("ARC C 0,0 50 stock_w 90")
        XCTAssertFalse(result.succeeded)
        XCTAssertTrue(result.errorMessage?.text.contains("length") ?? false, "\(result.messages)")
    }

    func testAPointCannotUseAnAngleAsALength() async throws {
        let session = try await makeSession()
        let result = await session.execute("LINE 0,0 @tilt,10")
        XCTAssertFalse(result.succeeded)
    }

    // MARK: preview

    func testPreviewUsesParameters() async throws {
        let session = try await makeSession()
        let preview = await session.preview("CIRCLE 0,0 pocket_w/2")
        XCTAssertTrue(preview.succeeded, "\(preview.messages)")
        XCTAssertEqual(preview.shapes.count, 1)
    }

    // MARK: changing parameters

    func testNewValueIsUsedByTheNextCommand() async throws {
        let session = try await makeSession()
        let first = await session.execute("CIRCLE 0,0 pocket_w/2")
        try await session.setParameter(CAD.Parameter(name: "stock_w", expression: "500 mm"))
        let second = await session.execute("CIRCLE 0,0 pocket_w/2")
        let r1 = try await radius(of: first.createdIDs[0], in: session)
        let r2 = try await radius(of: second.createdIDs[0], in: session)
        XCTAssertEqual(r1, 140, accuracy: 1e-9)          // the first circle keeps its radius
        XCTAssertEqual(r2, 240, accuracy: 1e-9)
    }

    func testRemovingAParameterThatIsUsedIsRefused() async throws {
        let session = try await makeSession()
        do {
            try await session.removeParameter(named: "margin")
            XCTFail("expected an error")
        } catch let error as CAD.ModelError {
            XCTAssertEqual(error.code, .parameterInUse)
        }
        let removed = try await session.removeParameter(named: "pocket_w")
        XCTAssertEqual(removed.name, "pocket_w")
        try await session.removeParameter(named: "margin")
    }

    func testParametersAreNotPartOfUndo() async throws {
        let session = try await makeSession()
        await session.execute("CIRCLE 0,0 stock_w")
        await session.execute("UNDO")
        let parameters = await session.globalParameters
        XCTAssertEqual(parameters.all.count, 6)
        let canUndo = await session.canUndo
        XCTAssertFalse(canUndo)
    }

    func testParametersAreNotInTheDocumentFile() async throws {
        let session = try await makeSession()
        let documentText = try await session.save()
        let document = try CAD.JSON.decode(documentText)
        XCTAssertTrue(document.parameters.all.isEmpty)
    }

    func testTheSessionCanStartWithParameters() async throws {
        let set = try CAD.GlobalParameters([CAD.Parameter(name: "r", expression: "7 mm")])
        let session = CADSession(parameters: set)
        let result = await session.execute("CIRCLE 0,0 r")
        XCTAssertTrue(result.succeeded, "\(result.messages)")
        let r = try await radius(of: result.createdIDs[0], in: session)
        XCTAssertEqual(r, 7, accuracy: 1e-9)
    }

    // MARK: the parameters file

    func testSaveAndLoadRoundTrip() async throws {
        let session = try await makeSession()
        let text = await session.saveParameters()
        XCTAssertTrue(text.contains("\"StratumCAD.parameters\""), text)
        XCTAssertTrue(text.contains("stock_w - 2 * margin"), text)

        let other = CADSession()
        try await other.loadParameters(json: text)
        let expected = await session.globalParameters
        let loaded = await other.globalParameters
        XCTAssertEqual(loaded, expected)
        let again = await other.saveParameters()
        XCTAssertEqual(again, text)

        let result = await other.execute("CIRCLE 0,0 pocket_w/2")
        XCTAssertTrue(result.succeeded, "\(result.messages)")
    }

    func testEmptyFileRoundTrip() throws {
        let text = CAD.JSON.encode(CAD.GlobalParameters())
        let back = try CAD.JSON.decodeParameters(text)
        XCTAssertTrue(back.isEmpty)
    }

    func testAFileWithAMissingUnitReadsAsMillimetres() throws {
        let text = """
        {"format": "StratumCAD.parameters", "schemaVersion": 1,
         "parameters": [{"name": "w", "expression": "5"}]}
        """
        let set = try CAD.JSON.decodeParameters(text)
        XCTAssertEqual(set.value(of: "w"), CAD.Quantity(5, .length))
    }

    func jsonCode(_ text: String) -> CAD.JSONError.Code? {
        do {
            _ = try CAD.JSON.decodeParameters(text)
            return nil
        } catch {
            return (error as? CAD.JSONError)?.code
        }
    }

    func testBadFilesAreRefused() {
        XCTAssertEqual(jsonCode("not json"), .syntax)
        XCTAssertEqual(jsonCode("[]"), .notStratumCAD)
        XCTAssertEqual(jsonCode("{\"format\": \"StratumCAD\", \"schemaVersion\": 1}"), .notStratumCAD)
        XCTAssertEqual(jsonCode("{\"format\": \"StratumCAD.parameters\"}"), .missingField)
        XCTAssertEqual(jsonCode("{\"format\": \"StratumCAD.parameters\", \"schemaVersion\": 99, \"parameters\": []}"),
                       .newerSchema)
        XCTAssertEqual(jsonCode("{\"format\": \"StratumCAD.parameters\", \"schemaVersion\": 1, \"parameters\": [{\"name\": \"w\"}]}"),
                       .missingField)
        XCTAssertEqual(jsonCode("{\"format\": \"StratumCAD.parameters\", \"schemaVersion\": 1, \"parameters\": [{\"name\": \"w\", \"unit\": \"furlong\", \"expression\": \"1\"}]}"),
                       .invalidValue)
        // Breaks the rules for parameters: a name that is not an identifier, and a cycle.
        XCTAssertEqual(jsonCode("{\"format\": \"StratumCAD.parameters\", \"schemaVersion\": 1, \"parameters\": [{\"name\": \"1w\", \"expression\": \"1\"}]}"),
                       .invalidDocument)
        XCTAssertEqual(jsonCode("{\"format\": \"StratumCAD.parameters\", \"schemaVersion\": 1, \"parameters\": [{\"name\": \"a\", \"expression\": \"b\"}, {\"name\": \"b\", \"expression\": \"a\"}]}"),
                       .invalidDocument)
    }

    func testAFileThatIsRefusedLeavesTheParametersAlone() async throws {
        let session = try await makeSession()
        let before = await session.globalParameters
        do {
            try await session.loadParameters(json: "{\"format\": \"StratumCAD.parameters\", \"schemaVersion\": 99}")
            XCTFail("expected an error")
        } catch let error as CAD.JSONError {
            XCTAssertEqual(error.code, .newerSchema)
        }
        let after = await session.globalParameters
        XCTAssertEqual(after, before)
    }

    // MARK: PARAMDEL

    func testParamDelRemovesAParameter() async throws {
        let session = try await makeSession()
        let result = await session.execute("PARAMDEL depth")
        XCTAssertTrue(result.succeeded, "\(result.messages)")
        let parameters = await session.globalParameters
        XCTAssertNil(parameters.parameter(named: "depth"))
        XCTAssertNotNil(parameters.parameter(named: "margin"))
    }

    func testParamDelMakesNoRevisionAndNoUndoStep() async throws {
        let session = try await makeSession()
        let before = await session.snapshot().revision
        _ = await session.execute("PARAMDEL depth")
        let after = await session.snapshot().revision
        XCTAssertEqual(before, after)
    }

    func testParamDelRefusesAParameterThatOthersUse() async throws {
        let session = try await makeSession()
        let result = await session.execute("PARAMDEL margin")
        XCTAssertFalse(result.succeeded)
        let parameters = await session.globalParameters
        XCTAssertNotNil(parameters.parameter(named: "margin"))
    }

    func testParamDelRefusesAMissingNameAndAMissingArgument() async throws {
        let session = try await makeSession()
        let missing = await session.execute("PARAMDEL nothing")
        XCTAssertFalse(missing.succeeded)
        let empty = await session.execute("PARAMDEL")
        XCTAssertFalse(empty.succeeded)
    }

    // MARK: expressions in the file

    func testParamKeepsTheWholeExpressionInTheFileAndNotItsResult() async throws {
        let session = CADSession()
        for command in ["PARAM stock_w 300mm", "PARAM margin 10mm", "PARAM pocket_w (stock_w - 2 * margin)", "PARAM half pocket_w/2"] {
            let result = await session.execute(command)
            XCTAssertTrue(result.succeeded, "\(command): \(result.messages)")
        }
        let text = await session.saveParameters()
        XCTAssertTrue(text.contains("stock_w - 2 * margin"), text)
        XCTAssertTrue(text.contains("pocket_w/2"), text)
        XCTAssertFalse(text.contains("280"), text)

        // A session started from the file still has the dependencies: a new margin moves pocket_w and half
        let other = CADSession()
        try await other.loadParameters(json: text)
        let result = await other.execute("PARAM margin 20mm")
        XCTAssertTrue(result.succeeded, "\(result.messages)")
        let pocket = try await other.evaluate("pocket_w")
        let half = try await other.evaluate("half")
        XCTAssertEqual(pocket.value, 260, accuracy: 1e-9)
        XCTAssertEqual(half.value, 130, accuracy: 1e-9)
    }
}
