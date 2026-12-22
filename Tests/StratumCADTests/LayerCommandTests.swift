import XCTest
import StratumCAD

/// Phase 8: layers (8.1), properties of objects (8.2) and construction geometry (8.3).
final class LayerCommandTests: XCTestCase {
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
        return result
    }

    func layer(_ session: CADSession, _ name: String) async -> CAD.Layer? {
        let tables = await session.snapshot().document.tables
        return tables.layerID(named: name).flatMap { tables.layers[$0] }
    }

    // MARK: 8.1 LAYER

    func testNewLayersAndCurrentLayer() async throws {
        // Layer 0 is #1, walls #2 and holes #3.
        let session = CADSession()
        let created = await run(session, "LAYER NEW walls holes")
        XCTAssertEqual(created.createdIDs, [2, 3])
        await run(session, "LA SET walls")
        let line = await run(session, "LINE 0,0 10,0")
        let document = await session.snapshot().document
        XCTAssertEqual(document.currentLayerID, 2)
        XCTAssertEqual(document.modelSpace.entities[line.createdIDs[0]]?.layer, 2)

        await run(session, "LAYER SET 0")
        let after = await session.snapshot().document
        XCTAssertNil(after.header.currentLayer)
        XCTAssertEqual(after.currentLayerID, after.tables.layerZeroID)
    }

    func testMakeCreatesAndSetsCurrent() async throws {
        let session = CADSession()
        await run(session, "LAYER MAKE \"Outer walls\"")
        let document = await session.snapshot().document
        XCTAssertEqual(document.tables.layers[document.currentLayerID]?.name, "Outer walls")
        _ = await session.execute("U")
        let undone = await session.snapshot().document
        XCTAssertNil(undone.tables.layerID(named: "Outer walls"))
        XCTAssertEqual(undone.currentLayerID, undone.tables.layerZeroID)
    }

    func testLayerProperties() async throws {
        let session = CADSession()
        await run(session, "LAYER NEW walls")
        await run(session, "LINETYPE NEW dashed 10 -5")
        await run(session, "LAYER COLOR red walls")
        await run(session, "LAYER LTYPE dashed walls")
        await run(session, "LAYER LWEIGHT 0.35 walls")
        await run(session, "LAYER OFF walls")
        await run(session, "LAYER FREEZE walls")
        await run(session, "LAYER LOCK walls")
        await run(session, "LAYER RENAME walls outline")
        let l = await layer(session, "outline")
        XCTAssertEqual(l?.color, .index(1))
        XCTAssertNotNil(l?.linetype)
        XCTAssertEqual(l?.lineweight, 0.35)
        XCTAssertEqual(l?.isHidden, true)
        XCTAssertEqual(l?.isFrozen, true)
        XCTAssertEqual(l?.isLocked, true)
        await run(session, "LAYER COLOR \"#FF8000\" outline")
        await run(session, "LAYER LTYPE CONTINUOUS outline")
        await run(session, "LAYER LWEIGHT DEFAULT outline")
        let reset = await layer(session, "outline")
        XCTAssertEqual(reset?.color, .trueColor(red: 255, green: 128, blue: 0))
        XCTAssertNil(reset?.linetype)
        XCTAssertNil(reset?.lineweight)
    }

    func testHiddenAndFrozenLayersAreNotDrawnOrPicked() async throws {
        let session = CADSession()
        await run(session, "LAYER MAKE walls")
        await run(session, "LINE 0,0 10,0")
        await run(session, "LAYER SET 0")
        await run(session, "LAYER OFF walls")
        var snapshot = await session.snapshot()
        XCTAssertTrue(snapshot.renderBatch().runs.isEmpty)
        let hit = await session.pick(at: SIMD2(5, 0), pixelSize: 1)
        XCTAssertNil(hit)
        await run(session, "LAYER ON walls")
        await run(session, "LAYER FREEZE walls")
        snapshot = await session.snapshot()
        XCTAssertTrue(snapshot.renderBatch().runs.isEmpty)
        await run(session, "LAYER THAW walls")
        snapshot = await session.snapshot()
        XCTAssertEqual(snapshot.renderBatch().runs.count, 1)
    }

    func testLockedLayerCannotBeEdited() async throws {
        // walls #2, points #3 #4, line #5.
        let session = CADSession()
        await run(session, "LAYER MAKE walls")
        await run(session, "LINE 0,0 10,0")
        await run(session, "LAYER LOCK walls")
        _ = await refused(session, "ERASE #5")
        _ = await refused(session, "MOVE #5 0,0 @5,5")
        _ = await refused(session, "CHPROP #5 COLOR 1")
        _ = await refused(session, "CONSTRUCTION #5")
        // Drawing on a locked current layer is allowed, as in AutoCAD.
        await run(session, "CIRCLE 0,0 5")
        await run(session, "LAYER UNLOCK walls")
        await run(session, "ERASE #5")
    }

    func testRefusedLayerChanges() async throws {
        let session = CADSession()
        await run(session, "LAYER NEW walls")
        _ = await refused(session, "LAYER NEW WALLS")
        _ = await refused(session, "LAYER NEW a a")
        _ = await refused(session, "LAYER SET nowhere")
        _ = await refused(session, "LAYER RENAME 0 zero")
        _ = await refused(session, "LAYER DELETE 0")
        _ = await refused(session, "LAYER FREEZE 0")
        _ = await refused(session, "LAYER COLOR 300 walls")
        _ = await refused(session, "LAYER COLOR BYLAYER walls")
        _ = await refused(session, "LAYER LTYPE dashed walls")
        _ = await refused(session, "LAYER NEW a*b")
        _ = await refused(session, "LAYER JUMP walls")
        await run(session, "LAYER MAKE holes")
        _ = await refused(session, "LAYER DELETE holes")
        await run(session, "LINE 0,0 10,0")
        await run(session, "LAYER SET walls")
        _ = await refused(session, "LAYER DELETE holes")
        await run(session, "LAYER FREEZE holes")
        _ = await refused(session, "LAYER SET holes")
    }

    func testDeleteAndUndo() async throws {
        let session = CADSession()
        await run(session, "LAYER NEW a b")
        await run(session, "LAYER DELETE a b")
        let gone = await layer(session, "a")
        XCTAssertNil(gone)
        _ = await session.execute("U")
        let back = await layer(session, "b")
        XCTAssertNotNil(back)
    }

    func testCurrentLayerSurvivesSaveAndLoad() async throws {
        let session = CADSession()
        await run(session, "LAYER MAKE walls")
        await run(session, "LINE 0,0 10,0")
        let json = try await session.save()
        XCTAssertTrue(json.contains("\"currentLayer\""))
        let other = CADSession()
        try await other.load(json: json)
        let again = try await other.save()
        XCTAssertEqual(json, again)
        let document = await other.snapshot().document
        XCTAssertEqual(document.tables.layers[document.currentLayerID]?.name, "walls")
    }

    // MARK: linetypes

    func testLinetypes() async throws {
        let session = CADSession()
        await run(session, "LT NEW center 30 -5 5 -5")
        _ = await refused(session, "LT NEW center 1 -1")
        _ = await refused(session, "LT NEW solid 10 5")
        _ = await refused(session, "LT NEW continuous")
        await run(session, "LAYER NEW axes")
        await run(session, "LAYER LTYPE center axes")
        _ = await refused(session, "LT DELETE center")
        await run(session, "LAYER LTYPE continuous axes")
        await run(session, "LINE 0,0 10,0")
        await run(session, "CHPROP #6 LT center")
        _ = await refused(session, "LT DELETE center")
        await run(session, "CHPROP #6 LT BYLAYER")
        await run(session, "LT DELETE center")
    }

    // MARK: 8.2 CHPROP

    func testChangeProperties() async throws {
        // walls #2, points #3 #4, line #5, center #6, circle #7.
        let session = CADSession()
        await run(session, "LAYER NEW walls")
        await run(session, "LINE 0,0 10,0")
        await run(session, "CIRCLE 0,0 5")
        let result = await run(session, "CHPROP #5 #7 LAYER walls C 3 LW 0.5")
        XCTAssertTrue(texts(result).contains("Changed 2 objects"))
        let document = await session.snapshot().document
        for id: CAD.ID in [5, 7] {
            let e = document.modelSpace.entities[id]
            XCTAssertEqual(e?.layer, 2)
            XCTAssertEqual(e?.color, .index(3))
            XCTAssertEqual(e?.lineweight, 0.5)
        }
        let batch = await session.snapshot().renderBatch()
        XCTAssertEqual(batch.runs.first?.color, .index(3))

        await run(session, "CHPROP #5 C BYLAYER LW BYLAYER")
        let reset = await session.snapshot().document.modelSpace.entities[5]
        XCTAssertEqual(reset?.color, .byLayer)
        XCTAssertNil(reset?.lineweight)

        _ = await session.execute("U")
        _ = await session.execute("U")
        let undone = await session.snapshot().document.modelSpace.entities[5]
        XCTAssertEqual(undone?.layer, 1)
        XCTAssertEqual(undone?.color, .byLayer)
    }

    func testChangePropertiesOfAPath() async throws {
        // points #2 #3 #4, segments #5 #6, path #7, then the layer #8.
        let session = CADSession()
        await run(session, "PL 0,0 @40,0 @0,30")
        await run(session, "LAYER NEW walls")
        await run(session, "CHPROP #5 LA walls")
        let document = await session.snapshot().document
        XCTAssertEqual(document.modelSpace.entities[5]?.layer, 8)
        XCTAssertEqual(document.modelSpace.entities[6]?.layer, 8)
    }

    func testRefusedPropertyChanges() async throws {
        let session = CADSession()
        await run(session, "LINE 0,0 10,0")
        _ = await refused(session, "CHPROP #4")
        _ = await refused(session, "CHPROP LAYER 0")
        _ = await refused(session, "CHPROP #4 LAYER nowhere")
        _ = await refused(session, "CHPROP #4 C 1 C 2")
        _ = await refused(session, "CHPROP #4 LT dashed")
        _ = await refused(session, "CHPROP #4 LW -1")
        _ = await refused(session, "CHPROP #2 C 1")
        _ = await refused(session, "CHPROP #4 SIZE 2")
    }

    // MARK: 8.3 CONSTRUCTION

    func testConstructionToggle() async throws {
        // points #2 #3, line #4, center #5, circle #6.
        let session = CADSession()
        await run(session, "LINE 0,0 10,0")
        await run(session, "CIRCLE 0,0 5")
        await run(session, "CONSTRUCTION #4")
        var space = await session.snapshot().document.modelSpace
        XCTAssertEqual(space.entities[4]?.isConstruction, true)
        // Mixed: all become construction.
        await run(session, "CONSTRUCTION #4 #6")
        space = await session.snapshot().document.modelSpace
        XCTAssertEqual(space.entities[6]?.isConstruction, true)
        // All construction: all become normal.
        await run(session, "CONSTRUCTION #4 #6")
        space = await session.snapshot().document.modelSpace
        XCTAssertEqual(space.entities[4]?.isConstruction, false)
        XCTAssertEqual(space.entities[6]?.isConstruction, false)
        await run(session, "CONSTRUCTION ON #6")
        await run(session, "CONSTRUCTION ON #6")
        let batch = await session.snapshot().renderBatch()
        XCTAssertEqual(batch.runs.first { $0.entity == 6 }?.isConstruction, true)
        await run(session, "CONSTRUCTION OFF #6")
        _ = await session.execute("U")
        space = await session.snapshot().document.modelSpace
        XCTAssertEqual(space.entities[6]?.isConstruction, true)
        _ = await refused(session, "CONSTRUCTION")
        _ = await refused(session, "CONSTRUCTION #4.end")
    }
}
