import XCTest
@testable import CADModel

final class EntityTests: XCTestCase {
    func code(_ body: () throws -> Void) -> CAD.ModelError.Code? {
        do {
            try body()
            return nil
        } catch {
            return (error as? CAD.ModelError)?.code
        }
    }

    // 1.2
    func testLineSharesPoints() throws {
        var doc = CAD.Document()
        let a = doc.addPoint([0, 0]), b = doc.addPoint([100, 0]), c = doc.addPoint([100, 50])
        let l1 = try doc.addEntity(.line(start: a, end: b))
        let l2 = try doc.addEntity(.line(start: b, end: c))
        XCTAssertEqual(doc.modelSpace.points.count, 3)
        XCTAssertEqual(doc.modelSpace.entities[l1]?.curve, .line(start: a, end: b))
        XCTAssertEqual(doc.modelSpace.entities[l2]?.curve.pointIDs, [b, c])
        XCTAssertTrue(doc.validate().isEmpty)
    }

    func testEntityCommonProperties() throws {
        var doc = CAD.Document()
        let a = doc.addPoint([0, 0]), b = doc.addPoint([1, 0])
        var e = CAD.Entity(curve: .line(start: a, end: b), layer: doc.tables.layerZeroID)
        XCTAssertEqual(e.color, .byLayer)
        XCTAssertTrue(e.isVisible)
        XCTAssertFalse(e.isConstruction)
        e.isConstruction = true
        e.lineweight = 0.5
        e.color = .trueColor(red: 255, green: 0, blue: 0)
        e.xdata["app"] = .object(["note": .string("hi")])
        let id = try doc.addEntity(e)
        XCTAssertEqual(doc.modelSpace.entities[id], e)
    }

    func testIDsAreNeverReusedAcrossKinds() throws {
        var doc = CAD.Document()
        let a = doc.addPoint([0, 0]), b = doc.addPoint([1, 0])
        let e = try doc.addEntity(.line(start: a, end: b))
        XCTAssertEqual(Set([doc.tables.layerZeroID, a, b, e]).count, 4)
    }

    func testEntityRejections() {
        var doc = CAD.Document()
        let a = doc.addPoint([0, 0]), b = doc.addPoint([1, 0])
        let zero = doc.tables.layerZeroID
        XCTAssertEqual(code { try doc.addEntity(.line(start: a, end: 999)) }, .danglingReference)
        XCTAssertEqual(code { try doc.addEntity(CAD.Entity(curve: .line(start: a, end: b), layer: 999)) },
                       .unknownLayer)
        XCTAssertEqual(code { try doc.addEntity(CAD.Entity(curve: .line(start: a, end: b), layer: zero, linetype: 999)) },
                       .unknownLinetype)
        XCTAssertEqual(code { try doc.addEntity(CAD.Entity(curve: .line(start: a, end: b), layer: zero, lineweight: .nan)) },
                       .invalidValue)
        XCTAssertEqual(doc.modelSpace.entities.count, 0)
    }

    // 1.3
    func testLineValidity() {
        var doc = CAD.Document()
        let a = doc.addPoint([0, 0]), same = doc.addPoint([0.0001, 0]), b = doc.addPoint([5, 0])
        XCTAssertEqual(code { try doc.addEntity(.line(start: a, end: a)) }, .invalidCurve)
        XCTAssertEqual(code { try doc.addEntity(.line(start: a, end: same)) }, .invalidCurve)   // within join tolerance
        XCTAssertNil(code { try doc.addEntity(.line(start: a, end: b)) })
    }

    func testCircleValidity() {
        var doc = CAD.Document()
        let c = doc.addPoint([0, 0])
        for r in [0.0, -1, .nan, .infinity] {
            XCTAssertEqual(code { try doc.addEntity(.circle(center: c, radius: r)) }, .invalidCurve, "radius \(r)")
        }
        XCTAssertNil(code { try doc.addEntity(.circle(center: c, radius: 5)) })
    }

    func testArcValidity() throws {
        var doc = CAD.Document()
        let c = doc.addPoint([0, 0]), s = doc.addPoint([10, 0]), e = doc.addPoint([0, 10])
        let bad = doc.addPoint([0, 11])
        let ok = try doc.addEntity(.arc(center: c, start: s, end: e, ccw: true))
        XCTAssertNotNil(doc.modelSpace.entities[ok])
        XCTAssertEqual(code { try doc.addEntity(.arc(center: c, start: s, end: bad, ccw: true)) }, .invalidCurve)
        XCTAssertEqual(code { try doc.addEntity(.arc(center: c, start: s, end: s, ccw: true)) }, .invalidCurve)
        XCTAssertEqual(code { try doc.addEntity(.arc(center: c, start: c, end: e, ccw: true)) }, .invalidCurve)
        let near = doc.addPoint([0, 10.0005])                     // within join tolerance: accepted
        XCTAssertNil(code { try doc.addEntity(.arc(center: c, start: s, end: near, ccw: false)) })
    }

    func testInvalidCurveMessageIsClear() {
        var doc = CAD.Document()
        let c = doc.addPoint([0, 0])
        do {
            try doc.addEntity(.circle(center: c, radius: -2))
            XCTFail()
        } catch {
            XCTAssertTrue("\(error)".contains("radius must be positive"))
        }
    }

    func testPointAndRawCurves() throws {
        var doc = CAD.Document()
        let p = doc.addPoint([3, 3])
        _ = try doc.addEntity(.point(p))
        let raw = try doc.addEntity(.raw(CAD.RawRecord(type: "HATCH", data: ["pattern": .string("ANSI31")])))
        XCTAssertEqual(doc.modelSpace.entities[raw]?.curve.pointIDs, [])
        XCTAssertTrue(doc.validate().isEmpty)
    }

    // 1.5 curve to geometry
    func testCurveToPrimitive() throws {
        var doc = CAD.Document()
        let c = doc.addPoint([0, 0]), s = doc.addPoint([1, 0]), e = doc.addPoint([0, 1])
        let pos: (CAD.ID) -> SIMD2<Double>? = { doc.position(of: $0) }
        let ccw = try XCTUnwrap(CAD.Curve.arc(center: c, start: s, end: e, ccw: true).primitive(position: pos))
        XCTAssertEqual(ccw.length, .pi / 2, accuracy: 1e-12)
        let cw = try XCTUnwrap(CAD.Curve.arc(center: c, start: s, end: e, ccw: false).primitive(position: pos))
        XCTAssertEqual(cw.length, 1.5 * .pi, accuracy: 1e-12)          // the long way round
        XCTAssertEqual(cw.point(at: 0).x, 1, accuracy: 1e-12)
        XCTAssertEqual(cw.point(at: 1).y, 1, accuracy: 1e-12)
        XCTAssertNil(CAD.Curve.line(start: c, end: 999).primitive(position: pos))
        XCTAssertNil(CAD.Curve.raw(CAD.RawRecord(type: "X")).primitive(position: pos))
    }
}
