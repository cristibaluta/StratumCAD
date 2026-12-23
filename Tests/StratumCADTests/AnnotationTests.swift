import XCTest
import StratumCAD

/// Phase 10: text styles, TEXT and MTEXT, dimension annotations and live dimensions.
final class AnnotationTests: XCTestCase {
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

    func created(_ session: CADSession,
                 _ command: String,
                 file: StaticString = #filePath,
                 line: UInt = #line) async throws -> CAD.ID {
        let result = await run(session, command, file: file, line: line)
        return try XCTUnwrap(result.createdIDs.first, file: file, line: line)
    }

    func text(_ document: CAD.Document, _ id: CAD.ID) -> CAD.Text? {
        if case .text(let t)? = document.modelSpace.entities[id]?.curve {
            return t
        }
        return nil
    }

    func roundTrip(_ session: CADSession, file: StaticString = #filePath, line: UInt = #line) async throws {
        let json = try await session.save()
        let other = CADSession()
        try await other.load(json: json)
        let again = try await other.save()
        XCTAssertEqual(json, again, "save, load, save gives the same text", file: file, line: line)
        let a = await session.snapshot().document
        let b = await other.snapshot().document
        XCTAssertEqual(a.modelSpace, b.modelSpace, file: file, line: line)
        XCTAssertEqual(a.tables, b.tables, file: file, line: line)
    }

    // MARK: font

    func testFontCoversASCIIAndSymbols() {
        let font = CAD.StrokeFont.simplex
        for scalar in 32...126 {
            let c = Character(UnicodeScalar(UInt8(scalar)))
            XCTAssertTrue(font.has(c), "missing glyph for \(c)")
            if c != " " {
                XCTAssertFalse(font.glyph(for: c).strokes.isEmpty, "empty glyph for \(c)")
            }
        }
        for c in "°±×Ø⌀" {
            XCTAssertTrue(font.has(c))
        }
        XCTAssertFalse(font.has("€"))
        XCTAssertEqual(font.glyph(for: "€").strokes.count, 1, "an unknown character is a box")
        XCTAssertEqual(font.width(of: ""), 0)
        XCTAssertEqual(font.width(of: "H"), 4)
        XCTAssertEqual(font.width(of: "HH"), 9.5)
    }

    func testControlCodes() {
        XCTAssertEqual(CAD.Text.decodeControlCodes("%%c8 %%p0.1 45%%d 100%%%"), "Ø8 ±0.1 45° 100%")
        XCTAssertEqual(CAD.Text.decodeControlCodes("50%"), "50%")
    }

    // MARK: TEXT

    func testTextCommand() async throws {
        let session = CADSession()
        let result = await run(session, "TEXT 10,20 5 \"Hello world\"")
        let id = try XCTUnwrap(result.createdIDs.first)
        let document = await session.snapshot().document
        let t = try XCTUnwrap(text(document, id))
        XCTAssertEqual(t.content, "Hello world")
        XCTAssertEqual(t.height, 5)
        XCTAssertEqual(t.rotation, 0)
        XCTAssertEqual(t.justification, .bottomLeft)
        XCTAssertEqual(document.position(of: t.position), SIMD2(10, 20))

        // The box: from the insertion point (baseline left), 5 high above, descenders below.
        let layout = try XCTUnwrap(document.textLayout(of: id))
        XCTAssertEqual(layout.corners[0].x, 10, accuracy: 1e-9)
        XCTAssertEqual(layout.corners[3].y, 25, accuracy: 1e-9)
        XCTAssertEqual(layout.corners[0].y, 20 - 5.0 / 3, accuracy: 1e-9)
        XCTAssertFalse(layout.strokes.isEmpty)

        // The render batch draws it as one run of lines.
        let batch = await session.snapshot().renderBatch()
        XCTAssertEqual(batch.runs.map { $0.entity }, [id])
        XCTAssertTrue(batch.undrawn.isEmpty)
        XCTAssertFalse(batch.runs[0].indexRange.isEmpty)
    }

    func testTextForms() async throws {
        let session = CADSession()
        var id = try await created(session, "TEXT 0,0 5 30 Slot")
        var document = await session.snapshot().document
        XCTAssertEqual(text(document, id)?.rotation ?? 0, 30 * .pi / 180, accuracy: 1e-12)
        XCTAssertEqual(text(document, id)?.content, "Slot")

        id = try await created(session, "TEXT 0,0 5 42")
        document = await session.snapshot().document
        XCTAssertEqual(text(document, id)?.content, "42", "the last argument is always the text")
        XCTAssertEqual(text(document, id)?.height, 5)

        id = try await created(session, "TEXT 0,0 Hello")
        document = await session.snapshot().document
        XCTAssertEqual(text(document, id)?.height, CAD.defaultTextHeight)

        id = try await created(session, "TEXT J MC 0,0 5 \"Centered\"")
        document = await session.snapshot().document
        XCTAssertEqual(text(document, id)?.justification, .middleCenter)
        let box = try XCTUnwrap(document.textLayout(of: id)).corners
        XCTAssertEqual((box[0].x + box[1].x) / 2, 0, accuracy: 1e-9, "centered on the insertion point")

        await refused(session, "TEXT 0,0")
        await refused(session, "TEXT 0,0 0 x")
        await refused(session, "TEXT 0,0 5 30 10 x")
        await refused(session, "TEXT J XX 0,0 5 x")
    }

    func testTextSharesAReferencedPoint() async throws {
        let session = CADSession()
        let line = try await created(session, "LINE 0,0 @50,0")
        let id = try await created(session, "TEXT #\(line).end 3 A")
        let document = await session.snapshot().document
        guard case let .line(_, end)? = document.modelSpace.entities[line]?.curve else {
            return XCTFail()
        }
        XCTAssertEqual(text(document, id)?.position, end)
    }

    func testMoveRotateScaleMirrorErase() async throws {
        let session = CADSession()
        let id = try await created(session, "TEXT 10,0 5 Hi")
        await run(session, "MOVE #\(id) 0,0 @10,10")
        var document = await session.snapshot().document
        var t = try XCTUnwrap(text(document, id))
        XCTAssertEqual(document.position(of: t.position), SIMD2(20, 10))

        await run(session, "ROTATE #\(id) 0,0 90")
        document = await session.snapshot().document
        t = try XCTUnwrap(text(document, id))
        XCTAssertEqual(t.rotation, .pi / 2, accuracy: 1e-12)
        XCTAssertEqual(document.position(of: t.position), SIMD2(-10, 20))

        await run(session, "SCALE #\(id) #\(id).start 2")
        document = await session.snapshot().document
        XCTAssertEqual(text(document, id)?.height, 10)

        let copy = await run(session, "MIRROR #\(id) 0,0 0,10")
        document = await session.snapshot().document
        let mirrored = try XCTUnwrap(text(document, try XCTUnwrap(copy.createdIDs.first)))
        XCTAssertEqual(document.position(of: mirrored.position), SIMD2(10, 20))
        XCTAssertEqual(mirrored.rotation, .pi / 2, accuracy: 1e-12, "a mirror keeps text readable")

        await run(session, "ERASE #\(id)")
        document = await session.snapshot().document
        XCTAssertNil(document.modelSpace.entities[id])
        XCTAssertNil(document.modelSpace.points[t.position], "the insertion point goes with the text")

        await refused(session, "OFFSET 2 #\(try XCTUnwrap(copy.createdIDs.first)) 0,0")
    }

    func testPickAndSelectText() async throws {
        let session = CADSession()
        let id = try await created(session, "TEXT 0,0 10 HELLO")
        let snapshot = await session.snapshot()
        XCTAssertEqual(snapshot.pick(at: SIMD2(5, 5))?.entity, id, "picked inside the box")
        XCTAssertNil(snapshot.pick(at: SIMD2(5, 50)))
        XCTAssertEqual(snapshot.select(window: SIMD2(-5, -5), SIMD2(100, 20), mode: .window), [id])
        XCTAssertEqual(snapshot.select(window: SIMD2(-5, -5), SIMD2(10, 20), mode: .window), [])
        XCTAssertEqual(snapshot.select(window: SIMD2(-5, -5), SIMD2(10, 20), mode: .crossing), [id])
        XCTAssertEqual(snapshot.select(window: SIMD2(2, 2), SIMD2(3, 3), mode: .crossing), [id], "inside the box")
    }

    // MARK: MTEXT

    func testMtextWrapsAndBreaks() async throws {
        let session = CADSession()
        var id = try await created(session, "MTEXT 0,50 H 6 \"First line\\PSecond line\"")
        var document = await session.snapshot().document
        var layout = try XCTUnwrap(document.textLayout(of: id))
        XCTAssertEqual(layout.lines, ["First line", "Second line"])
        XCTAssertEqual(text(document, id)?.justification, .topLeft)
        XCTAssertEqual(layout.corners[3], SIMD2(0, 50), "top left at the point")

        // Each glyph is about 5.5 font units of 6: "one two three" wraps at a narrow width.
        id = try await created(session, "MTEXT 0,0 W 40 H 6 \"one two three four\"")
        document = await session.snapshot().document
        layout = try XCTUnwrap(document.textLayout(of: id))
        XCTAssertGreaterThan(layout.lines.count, 1)
        XCTAssertEqual(layout.lines.joined(separator: " "), "one two three four")
        let width = layout.corners[1].x - layout.corners[0].x
        XCTAssertLessThanOrEqual(width, 40 + 1e-9)

        await refused(session, "MTEXT 0,0 LS 9 x")
        await refused(session, "MTEXT 0,0 W 10 W 20 x")
        try await roundTrip(session)
    }

    // MARK: STYLE

    func testTextStyles() async throws {
        let session = CADSession()
        let style = try await created(session, "STYLE NEW label HEIGHT 4 WIDTH 0.8 OBLIQUE 10")
        await run(session, "STYLE SET label")
        var document = await session.snapshot().document
        XCTAssertEqual(document.header.currentTextStyle, style)

        let id = try await created(session, "TEXT 0,0 15 Tag")
        document = await session.snapshot().document
        let t = try XCTUnwrap(text(document, id))
        XCTAssertEqual(t.style, style)
        XCTAssertEqual(t.height, 4, "the fixed height of the style")
        XCTAssertEqual(t.rotation, 15 * .pi / 180, accuracy: 1e-12, "with a fixed height the number is the rotation")

        await refused(session, "TEXT 0,0 5 0 x")
        await refused(session, "STYLE NEW label")
        await refused(session, "STYLE NEW Standard")
        await refused(session, "STYLE NEW x FONT arial")
        await refused(session, "STYLE NEW x WIDTH 0")
        await refused(session, "STYLE DELETE label")
        try await roundTrip(session)

        await run(session, "STYLE SET STANDARD")
        await refused(session, "STYLE DELETE label")
        await run(session, "ERASE #\(id)")
        await run(session, "STYLE RENAME label tags")
        await run(session, "STYLE DELETE tags")
        document = await session.snapshot().document
        XCTAssertTrue(document.tables.textStyles.isEmpty)
        await run(session, "U")
        document = await session.snapshot().document
        XCTAssertEqual(document.tables.textStyles[style]?.name, "tags")
    }

    // MARK: dimensions

    func testDimLinksToExistingDimensions() async throws {
        let session = CADSession(inference: .on)
        let rect = await run(session, "REC 0,0 @120,80")
        let bottom = try XCTUnwrap(rect.createdIDs.first)
        let inferredWidth = try XCTUnwrap(rect.inferred.first { $0.constraint.kind == .horizontalDistance }).id

        // DIM L on the bottom side finds the inferred driving width and only moves its label.
        let linked = await run(session, "DIM L #\(bottom) AT 60,-20")
        XCTAssertTrue(linked.createdIDs.isEmpty)
        var document = await session.snapshot().document
        XCTAssertEqual(document.modelSpace.constraints[inferredWidth]?.dimension?.labelPosition, SIMD2(60, -20))

        // An aligned dimension is new: driven, so nothing moves.
        let aligned = try await created(session, "DIM #\(bottom)")
        document = await session.snapshot().document
        let d = try XCTUnwrap(document.modelSpace.constraints[aligned])
        XCTAssertEqual(d.kind, .distance)
        XCTAssertEqual(d.dimension?.isDriving, false)
        XCTAssertEqual(d.dimension?.value ?? 0, 120, accuracy: 1e-9)

        // A second DIM of the same is linked to it.
        let again = await run(session, "DIM A #\(bottom)")
        XCTAssertTrue(again.createdIDs.isEmpty)
        await refused(session, "DIM AN #\(bottom)")
    }

    func testDimKinds() async throws {
        let session = CADSession()
        let circle = try await created(session, "CIRCLE 0,0 10")
        let arc = try await created(session, "ARC C 0,0 30,0 0,30")
        let a = try await created(session, "LINE 50,0 @40,0")
        let b = try await created(session, "LINE 50,0 @30<60")
        let diameter = try await created(session, "DIM #\(circle)")
        let radius = try await created(session, "DIM #\(arc)")
        let angle = try await created(session, "DIM #\(a) #\(b) AT 70,10")
        let vertical = try await created(session, "DIM L #\(b) AT 100,10")
        let document = await session.snapshot().document
        XCTAssertEqual(document.modelSpace.constraints[diameter]?.kind, .diameter)
        XCTAssertEqual(document.modelSpace.constraints[radius]?.kind, .radius)
        XCTAssertEqual(document.modelSpace.constraints[angle]?.kind, .angle)
        XCTAssertEqual(document.modelSpace.constraints[vertical]?.kind, .verticalDistance,
                       "a label beside the line measures across Y")

        let graphics = await session.snapshot().dimensionGraphics(style: .drafting)
        XCTAssertEqual(graphics.map { $0.constraint }, [diameter, radius, angle, vertical])
        let texts = graphics.map { $0.text }
        XCTAssertEqual(texts[0], "(Ø20)")
        XCTAssertEqual(texts[1], "(R30)")
        XCTAssertEqual(texts[2], "(60°)")
        XCTAssertEqual(texts[3], "(25.98)")
        for g in graphics {
            XCTAssertFalse(g.segments.isEmpty)
            XCTAssertFalse(g.label.strokes.isEmpty)
        }
        let batch = await session.snapshot().dimensionBatch(style: .drafting)
        XCTAssertEqual(batch.dimensions.count, 4)
        XCTAssertTrue(batch.runs.isEmpty)
        XCTAssertEqual(batch.triangles.count % 3, 0)
        XCTAssertFalse(batch.triangles.isEmpty)
        try await roundTrip(session)
    }

    func testDimensionLayoutOfALine() {
        // A label on the line is moved out of it; the extension lines and the text stay clear of the line.
        let g = CAD.DimensionLayout.graphic(.aligned(SIMD2(0, 0), SIMD2(100, 0)),
                                            kind: .distance,
                                            value: 100,
                                            label: SIMD2(50, 0),
                                            style: .drafting)
        XCTAssertEqual(g.text, "100")
        XCTAssertEqual(g.arrows.count, 2)
        let lowest = g.segments.flatMap { [$0.start.y, $0.end.y] }.min() ?? 0
        let highest = g.segments.flatMap { [$0.start.y, $0.end.y] }.max() ?? 0
        XCTAssertTrue(highest <= 0 || lowest >= 0, "the dimension is on one side of the line")
        XCTAssertGreaterThanOrEqual(max(abs(lowest), abs(highest)), 5 - 1e-9)

        // An explicit label above: the dimension line is at its height.
        let above = CAD.DimensionLayout.graphic(.horizontal(SIMD2(0, 0), SIMD2(100, 30)),
                                                kind: .horizontalDistance,
                                                value: 100,
                                                label: SIMD2(50, 50),
                                                style: .drafting)
        XCTAssertTrue(above.segments.contains { $0.start.y == 50 && $0.end.y == 50 })
    }

    func testDimensionsFollowHiddenLayers() async throws {
        let session = CADSession()
        let line = try await created(session, "LINE 0,0 @50,0")
        await run(session, "DCON A #\(line) 50")
        var graphics = await session.snapshot().dimensionGraphics()
        XCTAssertEqual(graphics.count, 1)
        XCTAssertEqual(graphics.first?.isDriving, true)
        XCTAssertEqual(graphics.first?.text, "50")
        await run(session, "LAYER OFF 0")
        graphics = await session.snapshot().dimensionGraphics()
        XCTAssertTrue(graphics.isEmpty)
    }

    func testPickDimension() async throws {
        let session = CADSession()
        let line = try await created(session, "LINE 0,0 @100,0")
        let dim = try await created(session, "DIM #\(line) AT 50,-20")
        let snapshot = await session.snapshot()
        let graphic = try XCTUnwrap(snapshot.dimensionGraphics(style: .drafting).first)
        XCTAssertEqual(snapshot.pickDimension(at: graphic.labelPosition, pixelSize: 0.1, style: .drafting), dim)
        XCTAssertNil(snapshot.pickDimension(at: SIMD2(50, 40), pixelSize: 0.1, style: .drafting))
    }

    // MARK: live dimensions

    func testLiveDimensionsOfALine() async throws {
        let session = CADSession()
        let preview = await session.preview("LINE 0,0 30,40", pixelSize: 0.1)
        XCTAssertTrue(preview.succeeded)
        let roles = preview.liveDimensions.map { $0.role }
        XCTAssertEqual(roles, [.length, .angle])
        XCTAssertEqual(preview.liveDimensions[0].typedValue, 50, accuracy: 1e-9)
        XCTAssertEqual(preview.liveDimensions[0].graphic.text, "50")
        XCTAssertEqual(preview.liveDimensions[1].typedValue, atan2(40, 30) * 180 / .pi, accuracy: 1e-9)
        XCTAssertEqual(preview.liveDimensionBatch.dimensions.map { $0.role }, [.length, .angle])

        // Several segments: the one being drawn is the last.
        let more = await session.preview("LINE 0,0 30,40 @20,0", pixelSize: 0.1)
        XCTAssertEqual(more.liveDimensions.first?.typedValue ?? 0, 20, accuracy: 1e-9)
        XCTAssertEqual(more.liveDimensions.last?.typedValue ?? 1, 0, accuracy: 1e-9)

        // A preview changes nothing.
        let document = await session.snapshot().document
        XCTAssertTrue(document.modelSpace.entities.isEmpty)
    }

    func testLiveDimensionsOfShapes() async throws {
        let session = CADSession()
        var preview = await session.preview("REC 0,0 120,80")
        XCTAssertEqual(preview.liveDimensions.map { $0.role }, [.width, .height])
        XCTAssertEqual(preview.liveDimensions.map { $0.typedValue }, [120, 80])

        preview = await session.preview("CIRCLE 0,0 25")
        XCTAssertEqual(preview.liveDimensions.map { $0.role }, [.radius])
        XCTAssertEqual(preview.liveDimensions.first?.graphic.text, "R25")
        preview = await session.preview("CIRCLE 0,0 D 50")
        XCTAssertEqual(preview.liveDimensions.map { $0.role }, [.diameter])
        XCTAssertEqual(preview.liveDimensions.first?.graphic.text, "Ø50")

        preview = await session.preview("ARC C 0,0 40,0 0,40")
        XCTAssertEqual(preview.liveDimensions.map { $0.role }, [.radius, .sweep])
        XCTAssertEqual(preview.liveDimensions.last?.typedValue ?? 0, 90, accuracy: 1e-9)

        preview = await session.preview("POL 6 0,0 I 30")
        XCTAssertEqual(preview.liveDimensions.first?.typedValue ?? 0, 30, accuracy: 1e-9)

        preview = await session.preview("SLOT C 0,0 60,0 20")
        XCTAssertEqual(preview.liveDimensions.map { $0.role }, [.length, .width])
        XCTAssertEqual(preview.liveDimensions.map { $0.typedValue }, [60, 20])

        preview = await session.preview("PL 0,0 @40,0 @0,30")
        XCTAssertEqual(preview.liveDimensions.first?.typedValue ?? 0, 30, accuracy: 1e-9)

        preview = await session.preview("ERASE #1")
        XCTAssertTrue(preview.liveDimensions.isEmpty)
    }

    func testLiveDimensionsInInches() async throws {
        let session = CADSession(document: CAD.Document(units: .inch))
        let preview = await session.preview("LINE 0,0 2,0")
        XCTAssertEqual(preview.liveDimensions.first?.typedValue ?? 0, 2, accuracy: 1e-9)
        XCTAssertEqual(preview.liveDimensions.first?.graphic.text, "2")
    }

    func testLiveDimensionsAtTheViewZoom() async throws {
        let session = CADSession()
        let fine = await session.preview("LINE 0,0 40,0", pixelSize: 0.05, dimensionPixelSize: 0.5)
        let coarse = await session.preview("LINE 0,0 40,0", pixelSize: 0.05)
        let fineOffset = abs(fine.liveDimensions.first?.labelPosition.y ?? 0)
        let coarseOffset = abs(coarse.liveDimensions.first?.labelPosition.y ?? 0)
        XCTAssertEqual(fineOffset, coarseOffset * 10, accuracy: 1e-9)
        XCTAssertEqual(fine.liveDimensionBatch.pixelSize, 0.5)
    }

    func testObjectDimensions() async throws {
        let session = CADSession()
        let context = CAD.LiveDimensionContext(style: .standard, pixelSize: 0.2)
        let line = try await created(session, "LINE 0,0 40,0")
        _ = try await created(session, "CIRCLE 100,0 10")
        _ = try await created(session, "ARC C 0,100 20,100 0,120")
        _ = try await created(session, "TEXT 0,-50 Hello")
        var snapshot = await session.snapshot()
        var dimensions = snapshot.document.objectDimensions(context: context)
        XCTAssertEqual(dimensions.map { $0.role }, [.length, .diameter, .radius])
        XCTAssertEqual(dimensions.map { $0.graphic.text }, ["40", "Ø20", "R20"])
        XCTAssertEqual(snapshot.objectDimensionBatch(context: context).dimensions.count, 3)
        XCTAssertEqual(snapshot.document.objectDimensions(of: [line], context: context).count, 1)

        // A size that a dimension constraint shows is not shown twice
        await run(session, "DCON A #\(line) 40")
        snapshot = await session.snapshot()
        dimensions = snapshot.document.objectDimensions(context: context)
        XCTAssertEqual(dimensions.map { $0.role }, [.diameter, .radius])
    }
}
