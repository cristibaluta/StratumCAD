import XCTest
import StratumCAD

/// Step 9.5: constraints inferred from typed values and snaps, shown in the preview and switchable.
final class InferenceTests: XCTestCase {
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

    func kinds(_ result: CommandResult) -> [CAD.Constraint.Kind] {
        result.inferred.map { $0.constraint.kind }
    }

    func ends(_ document: CAD.Document, _ line: CAD.ID) -> (SIMD2<Double>, SIMD2<Double>) {
        guard case let .line(s, e)? = document.modelSpace.entities[line]?.curve,
              let a = document.position(of: s), let b = document.position(of: e) else {
            return (SIMD2(.nan, .nan), SIMD2(.nan, .nan))
        }
        return (a, b)
    }

    let eps = 1e-6

    func inferring() -> CADSession {
        CADSession(inference: .on)
    }

    // MARK: done when

    func testRectangleWithTypedSizesIsFullyConstrained() async throws {
        let session = inferring()
        let result = await run(session, "REC 0,0 @120,80")
        XCTAssertEqual(result.createdIDs, [6, 7, 8, 9])
        XCTAssertEqual(kinds(result), [.fixed, .horizontal, .vertical, .horizontal, .vertical,
                                       .horizontalDistance, .verticalDistance])
        XCTAssertEqual(result.inferred.map(\.id), [10, 11, 12, 13, 14, 15, 16])
        XCTAssertEqual(result.inferred[0].constraint.refs, [2])
        XCTAssertEqual(result.inferred[5].constraint.dimension?.value, 120)
        XCTAssertEqual(result.inferred[6].constraint.dimension?.value, 80)
        XCTAssertTrue(texts(result).contains("Inferred: #10 fixed, #11 horizontal"), texts(result))
        XCTAssertTrue(texts(result).contains("#15 horizontal distance 120, #16 vertical distance 80"), texts(result))

        let analysis = await session.constraintAnalysis()
        XCTAssertEqual(analysis.degreesOfFreedom, 0)

        // The inferred dimensions drive: editing one resizes the rectangle, the fixed corner stays.
        await run(session, "DCON EDIT #15 150")
        let d = await session.snapshot().document
        XCTAssertEqual(ends(d, 6).0.x, 0, accuracy: eps)
        XCTAssertEqual(ends(d, 6).0.y, 0, accuracy: eps)
        XCTAssertEqual(ends(d, 6).1.x, 150, accuracy: eps)
        XCTAssertEqual(ends(d, 8).0.x, 150, accuracy: eps)
        XCTAssertEqual(ends(d, 8).0.y, 80, accuracy: eps)
    }

    func testRectangleForms() async throws {
        let session = inferring()
        var result = await run(session, "REC 0,0 D 120 80")
        XCTAssertEqual(kinds(result).count, 7)
        // Absolute corners away from the origin only place the rectangle: its sides stay square.
        result = await run(session, "REC 200,10 260,50")
        XCTAssertEqual(kinds(result), [.horizontal, .vertical, .horizontal, .vertical])
        // A negative size keeps its sign.
        result = await run(session, "REC 300,0 D -30 20")
        XCTAssertEqual(result.inferred.last?.constraint.dimension?.value, 20)
        XCTAssertEqual(result.inferred[result.inferred.count - 2].constraint.dimension?.value, -30)
    }

    // MARK: preview and switches

    func testPreviewShowsTheInferredConstraints() async throws {
        let session = inferring()
        let preview = await session.preview("REC 0,0 @120,80")
        XCTAssertTrue(preview.succeeded)
        XCTAssertEqual(preview.inferred.map(\.id), [10, 11, 12, 13, 14, 15, 16])
        XCTAssertEqual(preview.inferred.map(\.source), [.origin, .alignment, .alignment, .alignment, .alignment,
                                                        .dimension, .dimension])
        XCTAssertTrue(preview.messages.contains { $0.text.hasPrefix("Inferred:") })
        let d = await session.snapshot().document
        XCTAssertTrue(d.modelSpace.constraints.isEmpty)
    }

    func testInferenceCanBeSwitchedOff() async throws {
        let session = CADSession()
        var result = await run(session, "REC 0,0 @120,80")
        XCTAssertTrue(result.inferred.isEmpty, "off by default")

        result = await run(session, "INFER ON")
        XCTAssertEqual(texts(result), "Inference on: snaps, dimensions, origin, alignment within 1°")
        await run(session, "INFER DIMENSIONS OFF")
        result = await run(session, "REC 200,0 @120,80")
        XCTAssertEqual(kinds(result), [.horizontal, .vertical, .horizontal, .vertical])
        await run(session, "INFER D ON")
        await run(session, "INFER ALIGNMENT OFF")
        await run(session, "INFER ORIGIN OFF")
        result = await run(session, "REC 0,200 @120,80")
        XCTAssertEqual(kinds(result), [.horizontalDistance, .verticalDistance])
        result = await run(session, "INFER OFF")
        XCTAssertEqual(texts(result), "Inference off (when on: snaps, dimensions)")
        result = await run(session, "INFER")
        XCTAssertEqual(texts(result), "Inference off (when on: snaps, dimensions)")
        result = await run(session, "REC 400,0 @120,80")
        XCTAssertTrue(result.inferred.isEmpty)

        await session.setInference(.on)
        let options = await session.inferenceOptions
        XCTAssertEqual(options, .on)
        for bad in ["INFER MAYBE", "INFER SNAPS", "INFER TOLERANCE 20", "INFER ON OFF"] {
            let refused = await session.execute(bad)
            XCTAssertFalse(refused.succeeded, bad)
        }
        // Settings are not undo steps.
        let revision = await session.snapshot().revision
        await run(session, "INFER OFF")
        let after = await session.snapshot().revision
        XCTAssertEqual(revision, after)
    }

    // MARK: LINE

    func testLineTypedValues() async throws {
        let session = inferring()
        let result = await run(session, "L 0,0 @100,0 @0,50")      // points #2 #3 #4, lines #5 #6
        XCTAssertEqual(kinds(result), [.fixed, .horizontalDistance, .horizontal, .vertical, .verticalDistance])
        XCTAssertEqual(result.inferred[1].constraint.refs, [5])
        XCTAssertEqual(result.inferred[4].constraint.refs, [6])

        let polar = await run(session, "L 200,0 @100<30")
        XCTAssertEqual(kinds(polar), [.distance])
        let up = await run(session, "L 300,0 @50<90")
        XCTAssertEqual(kinds(up), [.distance, .vertical])
        let both = await run(session, "L 400,0 @50,30")
        XCTAssertEqual(kinds(both), [.horizontalDistance, .verticalDistance])
    }

    func testNearlyHorizontalLines() async throws {
        let session = inferring()
        let near = await run(session, "L 10,10 110,11")
        XCTAssertEqual(kinds(near), [.horizontal])
        XCTAssertEqual(near.inferred.first?.source, .alignment)
        var d = await session.snapshot().document
        let line = try XCTUnwrap(near.createdIDs.first)
        XCTAssertEqual(ends(d, line).0.y, 10.5, accuracy: eps)
        XCTAssertEqual(ends(d, line).1.y, 10.5, accuracy: eps)

        let far = await run(session, "L 10,50 110,55")
        XCTAssertTrue(far.inferred.isEmpty)
        await run(session, "INFER TOLERANCE 3")
        let wider = await run(session, "L 10,90 110,95")
        XCTAssertEqual(kinds(wider), [.horizontal])
        let vertical = await run(session, "L 200,0 201,100")
        XCTAssertEqual(kinds(vertical), [.vertical])
        d = await session.snapshot().document
        XCTAssertTrue(d.validate().isEmpty)
    }

    func testMidpointSnap() async throws {
        let session = inferring()
        await run(session, "INFER ORIGIN OFF")
        await run(session, "L 0,0 100,0")                            // #4, and horizontal #5
        let result = await run(session, "L #4.mid @0,50")            // points #6 #7, line #8
        XCTAssertEqual(kinds(result), [.midpoint, .vertical, .verticalDistance])
        XCTAssertEqual(result.inferred[0].constraint.refs, [6, 4])
        XCTAssertEqual(result.inferred[0].source, .snap)
        await run(session, "INFER SNAPS OFF")
        let off = await run(session, "L #4.mid @0,-50")
        XCTAssertFalse(kinds(off).contains(.midpoint))
    }

    // MARK: CIRCLE, parameters

    func testCircle() async throws {
        let session = inferring()
        let r = await run(session, "C 0,0 10")
        XCTAssertEqual(kinds(r), [.fixed, .radius])
        let d = await run(session, "C 30,0 D 20")
        XCTAssertEqual(kinds(d), [.diameter])
        XCTAssertEqual(d.inferred.first?.constraint.dimension?.value, 20)
        let p = await run(session, "C 2P 50,0 60,0")
        XCTAssertTrue(p.inferred.isEmpty)
    }

    func testParametersAreLinked() async throws {
        let session = inferring()
        await run(session, "PAR SET w 120mm")
        await run(session, "PAR SET h 80mm")
        await run(session, "PAR SET hole_d 10mm")
        await run(session, "PARAM g 50mm")
        let rec = await run(session, "REC 0,0 D w h")
        XCTAssertEqual(rec.inferred[5].constraint.dimension?.expression, "w")
        XCTAssertEqual(rec.inferred[6].constraint.dimension?.expression, "h")
        let hole = await run(session, "C 60,40 hole_d/2")
        XCTAssertEqual(hole.inferred.last?.constraint.dimension?.expression, "hole_d/2")
        let other = await run(session, "REC 200,0 @w,h/2")
        XCTAssertEqual(other.inferred.last?.constraint.dimension?.expression, "h/2")
        let global = await run(session, "C 300,0 g")
        XCTAssertNil(global.inferred.last?.constraint.dimension?.expression)

        await run(session, "PAR SET w 200mm")
        let d = await session.snapshot().document
        let first = try XCTUnwrap(rec.createdIDs.first)
        XCTAssertEqual(ends(d, first).1.x, 200, accuracy: eps)
    }

    // MARK: refusals, undo

    func testInferenceNeverMakesACommandFail() async throws {
        let session = inferring()
        await run(session, "L 0,0 @100,0")                           // #4: fixed start, horizontal, 100
        let back = await run(session, "L #4.end #4.start")
        XCTAssertTrue(back.inferred.isEmpty, "a horizontal there would only repeat what is fixed")
        let analysis = await session.constraintAnalysis()
        XCTAssertEqual(analysis.degreesOfFreedom, 0)
    }

    func testUndoRemovesTheInferredConstraints() async throws {
        let session = inferring()
        await run(session, "REC 0,0 @120,80")
        await run(session, "UNDO")
        var d = await session.snapshot().document
        XCTAssertTrue(d.modelSpace.constraints.isEmpty)
        XCTAssertTrue(d.modelSpace.entities.isEmpty)
        await run(session, "REDO")
        d = await session.snapshot().document
        XCTAssertEqual(d.modelSpace.constraints.count, 7)
    }
}
