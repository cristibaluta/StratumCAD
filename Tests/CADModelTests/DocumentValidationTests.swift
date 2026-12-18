import XCTest
@testable import CADModel

final class DocumentValidationTests: XCTestCase {
    func testEmptyDocumentIsValid() {
        let doc = CAD.Document()
        XCTAssertEqual(doc.validate(), [])
        XCTAssertNoThrow(try doc.checkValid())
        XCTAssertEqual(doc.header.schemaVersion, CAD.currentSchemaVersion)
        XCTAssertEqual(doc.header.units, .millimetre)
        XCTAssertEqual(doc.header.tolerances, .standard)
    }

    func testDanglingReferenceIsRejectedAndNamed() throws {
        var doc = CAD.Document()
        let a = doc.addPoint([0, 0]), b = doc.addPoint([1, 0])
        let line = try doc.addEntity(.line(start: a, end: b))
        // Break the document from the inside (as a hand-edited or damaged file would).
        doc.modelSpace.points[b] = nil
        let issues = doc.validate()
        XCTAssertEqual(issues.count, 1)
        XCTAssertEqual(issues[0].code, .danglingReference)
        XCTAssertEqual(issues[0].object, line)
        XCTAssertTrue(issues[0].description.contains("#\(line)"))
        XCTAssertThrowsError(try doc.checkValid())
    }

    func testDanglingLayerAndLinetype() throws {
        var doc = CAD.Document()
        let a = doc.addPoint([0, 0]), b = doc.addPoint([1, 0])
        let e = try doc.addEntity(.line(start: a, end: b))
        doc.modelSpace.entities[e]?.layer = 777
        doc.modelSpace.entities[e]?.linetype = 778
        XCTAssertEqual(doc.validate().first?.code, .unknownLayer)
        XCTAssertEqual(doc.validate().first?.object, e)
    }

    func testDanglingConstraintAndPath() throws {
        var doc = CAD.Document()
        let a = doc.addPoint([0, 0]), b = doc.addPoint([1, 0]), c = doc.addPoint([1, 1])
        let l1 = try doc.addEntity(.line(start: a, end: b)), l2 = try doc.addEntity(.line(start: b, end: c))
        let path = try doc.addPath(segments: [l1, l2], isClosed: false)
        let con = try doc.addConstraint(CAD.Constraint(.perpendicular, refs: [l1, l2]))
        doc.modelSpace.entities[l2] = nil
        let issues = doc.validate()
        XCTAssertTrue(issues.contains { $0.object == path && $0.code == .danglingReference })
        XCTAssertTrue(issues.contains { $0.object == con && $0.code == .danglingReference })
    }

    func testDuplicateAndUnissuedIDs() throws {
        var doc = CAD.Document()
        let a = doc.addPoint([0, 0])
        doc.modelSpace.entities[a] = CAD.Entity(curve: .point(a), layer: doc.tables.layerZeroID)   // same ID as the point
        XCTAssertTrue(doc.validate().contains { $0.code == .duplicateID && $0.object == a })

        var doc2 = CAD.Document()
        doc2.modelSpace.points[500] = CAD.Point([0, 0])           // never issued
        XCTAssertTrue(doc2.validate().contains { $0.code == .invalidID && $0.object == 500 })
    }

    func testMissingLayerZero() {
        var doc = CAD.Document()
        doc.tables.layers[doc.tables.layerZeroID] = nil
        XCTAssertTrue(doc.validate().contains { $0.code == .missingLayerZero })
    }

    func testInvalidCurveInLoadedData() throws {
        var doc = CAD.Document()
        let c = doc.addPoint([0, 0])
        let e = try doc.addEntity(.circle(center: c, radius: 5))
        doc.modelSpace.entities[e]?.curve = .circle(center: c, radius: -5)
        XCTAssertEqual(doc.validate().first?.code, .invalidCurve)
    }

    func testCopyKeepsIDCounter() throws {
        var doc = CAD.Document()
        _ = doc.addPoint([0, 0])
        var copy = doc
        let id = copy.addPoint([1, 1])
        XCTAssertEqual(doc.ids.nextID, id)          // original did not move
        XCTAssertEqual(doc.addPoint([2, 2]), id)    // and would issue the same ID independently
    }

    func testReferenceDocumentIsValid() throws {
        // A small realistic drawing: closed rectangle path with constraints, a circle, parameters.
        var doc = CAD.Document()
        let cut = try doc.addLayer(CAD.Layer(name: "Cut", color: .index(1)))
        let p = [doc.addPoint([0, 0]), doc.addPoint([120, 0]), doc.addPoint([120, 80]), doc.addPoint([0, 80])]
        let l = try (0..<4).map { try doc.addEntity(.line(start: p[$0], end: p[($0 + 1) % 4]), layer: cut) }
        try doc.addPath(segments: l, isClosed: true)
        try doc.addConstraint(CAD.Constraint(.horizontal, refs: [l[0]]))
        try doc.addConstraint(CAD.Constraint(.vertical, refs: [l[1]]))
        try doc.addConstraint(CAD.Constraint(.distance, refs: [p[0], p[1]], dimension: .init(value: 120)))
        try doc.addConstraint(CAD.Constraint(.fixed, refs: [p[0]]))
        let hole = doc.addPoint([60, 40])
        try doc.addEntity(.circle(center: hole, radius: 8), layer: cut)
        try doc.addParameter(CAD.Parameter(name: "stock_w", expression: "120 mm"))
        XCTAssertEqual(doc.validate(), [])
    }
}
