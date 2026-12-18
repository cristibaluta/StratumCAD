import XCTest
@testable import CADModel

final class TablesTests: XCTestCase {
    func testNewDocumentHasLayerZero() {
        let doc = CAD.Document()
        XCTAssertEqual(doc.tables.layers[doc.tables.layerZeroID]?.name, "0")
        XCTAssertEqual(doc.tables.layerID(named: "0"), doc.tables.layerZeroID)
        XCTAssertTrue(doc.validate().isEmpty)
    }

    func testLayerZeroCannotBeRemoved() {
        var doc = CAD.Document()
        let zero = doc.tables.layerZeroID
        XCTAssertThrowsError(try doc.removeLayer(zero)) {
            XCTAssertEqual(($0 as? CAD.ModelError)?.code, .cannotRemoveLayerZero)
        }
        XCTAssertNotNil(doc.tables.layers[zero])
    }

    func testAddAndRemoveLayer() throws {
        var doc = CAD.Document()
        let id = try doc.addLayer(CAD.Layer(name: "Cut", color: .index(1)))
        XCTAssertEqual(doc.tables.layers[id]?.name, "Cut")
        try doc.removeLayer(id)
        XCTAssertNil(doc.tables.layers[id])
    }

    func testRemovedLayerIDIsNotReused() throws {
        var doc = CAD.Document()
        let a = try doc.addLayer(CAD.Layer(name: "A"))
        try doc.removeLayer(a)
        let b = try doc.addLayer(CAD.Layer(name: "A"))
        XCTAssertNotEqual(a, b)
    }

    func testDuplicateLayerNameIgnoresCase() throws {
        var doc = CAD.Document()
        try doc.addLayer(CAD.Layer(name: "Cut"))
        XCTAssertThrowsError(try doc.addLayer(CAD.Layer(name: "CUT"))) {
            XCTAssertEqual(($0 as? CAD.ModelError)?.code, .duplicateName)
        }
        XCTAssertThrowsError(try doc.addLayer(CAD.Layer(name: "0")))
    }

    func testFailedAddLeavesDocumentUnchanged() {
        var doc = CAD.Document()
        let before = doc
        XCTAssertThrowsError(try doc.addLayer(CAD.Layer(name: "  ")))
        XCTAssertThrowsError(try doc.addLayer(CAD.Layer(name: "X", color: .index(999))))
        XCTAssertThrowsError(try doc.addLayer(CAD.Layer(name: "X", linetype: 12345)))
        XCTAssertThrowsError(try doc.addLayer(CAD.Layer(name: "X", lineweight: -1)))
        XCTAssertEqual(doc, before)
    }

    func testLayerInUseCannotBeRemoved() throws {
        var doc = CAD.Document()
        let layer = try doc.addLayer(CAD.Layer(name: "Cut"))
        let a = doc.addPoint([0, 0]), b = doc.addPoint([1, 0])
        let line = try doc.addEntity(.line(start: a, end: b), layer: layer)
        XCTAssertThrowsError(try doc.removeLayer(layer)) {
            let e = $0 as? CAD.ModelError
            XCTAssertEqual(e?.code, .layerInUse)
            XCTAssertTrue(e?.message.contains("#\(line)") ?? false)
        }
    }

    func testLinetypes() throws {
        var doc = CAD.Document()
        let dashed = try doc.addLinetype(CAD.Linetype(name: "DASHED", pattern: [5, -2]))
        XCTAssertEqual(doc.tables.linetypeID(named: "dashed"), dashed)
        XCTAssertThrowsError(try doc.addLinetype(CAD.Linetype(name: "Dashed")))
        let layer = try doc.addLayer(CAD.Layer(name: "Hidden", linetype: dashed))
        XCTAssertEqual(doc.tables.layers[layer]?.linetype, dashed)
    }
}
