import XCTest
@testable import CADModel

final class ConstraintParameterTests: XCTestCase {
    func code(_ body: () throws -> Void) -> CAD.ModelError.Code? {
        do {
            try body()
            return nil
        } catch {
            return (error as? CAD.ModelError)?.code
        }
    }

    func lineDoc() throws -> (doc: CAD.Document, line: CAD.ID, a: CAD.ID, b: CAD.ID) {
        var doc = CAD.Document()
        let a = doc.addPoint([0, 0]), b = doc.addPoint([100, 0])
        let line = try doc.addEntity(.line(start: a, end: b))
        return (doc, line, a, b)
    }

    // 1.6
    func testHorizontalConstraintStoredAndReadBack() throws {
        var (doc, line, _, _) = try lineDoc()
        let id = try doc.addConstraint(CAD.Constraint(.horizontal, refs: [line]))
        XCTAssertEqual(doc.modelSpace.constraints[id], CAD.Constraint(.horizontal, refs: [line]))
    }

    func testDistanceDimensionStoredAndReadBack() throws {
        var (doc, _, a, b) = try lineDoc()
        let dim = CAD.Constraint.Dimension(value: 100,
                                           expression: "stock_w / 3",
                                           isDriving: false,
                                           labelPosition: [50, 10])
        let id = try doc.addConstraint(CAD.Constraint(.distance, refs: [a, b], dimension: dim))
        let back = try XCTUnwrap(doc.modelSpace.constraints[id])
        XCTAssertEqual(back.dimension, dim)
        XCTAssertEqual(back.dimension?.labelPosition, [50, 10])
        XCTAssertEqual(back.dimension?.isDriving, false)
    }

    func testEveryKindHasConsistentArity() {
        for kind in CAD.Constraint.Kind.allCases {
            XCTAssertFalse(kind.allowedRefCounts.isEmpty, "\(kind)")
        }
        XCTAssertTrue(CAD.Constraint.Kind.radius.isDimension)
        XCTAssertFalse(CAD.Constraint.Kind.tangent.isDimension)
    }

    func testConstraintShapeRejections() throws {
        var (doc, line, a, b) = try lineDoc()
        XCTAssertEqual(code { try doc.addConstraint(CAD.Constraint(.coincident, refs: [a])) }, .invalidConstraint)
        XCTAssertEqual(code { try doc.addConstraint(CAD.Constraint(.coincident, refs: [a, a])) }, .invalidConstraint)
        XCTAssertEqual(code { try doc.addConstraint(CAD.Constraint(.distance, refs: [a, b])) }, .invalidConstraint)   // no value
        XCTAssertEqual(code { try doc.addConstraint(CAD.Constraint(.horizontal, refs: [line], dimension: .init(value: 1))) },
                       .invalidConstraint)   // value on non-dimension
        XCTAssertEqual(code { try doc.addConstraint(CAD.Constraint(.radius, refs: [line], dimension: .init(value: -3))) },
                       .invalidValue)
        XCTAssertEqual(code { try doc.addConstraint(CAD.Constraint(.distance, refs: [a, b], dimension: .init(value: .nan))) },
                       .invalidValue)
        XCTAssertEqual(code { try doc.addConstraint(CAD.Constraint(.distance,
                                                                   refs: [a, b],
                                                                   dimension: .init(value: 1, expression: "  "))) },
                       .invalidValue)
        XCTAssertEqual(doc.modelSpace.constraints.count, 0)
    }

    func testDanglingConstraintReference() throws {
        var (doc, line, _, _) = try lineDoc()
        XCTAssertEqual(code { try doc.addConstraint(CAD.Constraint(.parallel, refs: [line, 4242])) },
                       .danglingReference)
    }

    // 1.7
    func testParametersStoredAndDuplicatesRejected() throws {
        var doc = CAD.Document()
        try doc.addParameter(CAD.Parameter(name: "stock_w", expression: "300 mm"))
        try doc.addParameter(CAD.Parameter(name: "pocket_w", expression: "stock_w - 2 * margin"))
        XCTAssertEqual(doc.parameters.all.map(\.name), ["stock_w", "pocket_w"])
        XCTAssertEqual(doc.parameters.parameter(named: "STOCK_W")?.expression, "300 mm")
        XCTAssertEqual(code { try doc.addParameter(CAD.Parameter(name: "stock_w", expression: "1")) }, .duplicateName)
        XCTAssertEqual(code { try doc.addParameter(CAD.Parameter(name: "Stock_W", expression: "1")) }, .duplicateName)
        XCTAssertEqual(doc.parameters.all.count, 2)
    }

    func testParameterNameRules() {
        var doc = CAD.Document()
        for bad in ["", "1abc", "a b", "a-b", "a.b", "é"] {
            XCTAssertEqual(code { try doc.addParameter(CAD.Parameter(name: bad, expression: "1")) }, .invalidName, bad)
        }
        for good in ["a", "_x", "w2", "Pocket_W"] {
            XCTAssertNil(code { try doc.addParameter(CAD.Parameter(name: good, expression: "1")) }, good)
        }
        XCTAssertEqual(code { try doc.addParameter(CAD.Parameter(name: "empty", expression: " ")) }, .invalidValue)
    }

    // 9.4
    func testValidationEvaluatesParameters() throws {
        var doc = CAD.Document()
        try doc.addParameter(CAD.Parameter(name: "a", expression: "b + 1mm"))
        try doc.addParameter(CAD.Parameter(name: "b", expression: "a"))
        XCTAssertEqual(doc.validate().first?.code, .parameterCycle)

        var other = CAD.Document()
        try other.addParameter(CAD.Parameter(name: "w", expression: "100 mm"))
        let p = other.addPoint([0, 0])
        let q = other.addPoint([100, 0])
        let dim = try other.addConstraint(CAD.Constraint(.distance, refs: [p, q],
                                                         dimension: .init(value: 100, expression: "w")))
        XCTAssertEqual(other.validate(), [])
        XCTAssertEqual(try other.dimensionValue(of: "w / 4", for: .distance, values: other.parameterValues()), 25)
        XCTAssertEqual(other.dimensions(using: "W"), [dim])
        other.modelSpace.constraints[dim]?.dimension?.expression = "w + nothing"
        XCTAssertEqual(other.validate().first?.code, .invalidExpression)
        other.modelSpace.constraints[dim]?.dimension?.expression = "45deg"
        XCTAssertEqual(other.validate().first?.object, dim)
    }

    func testParameterUnits() throws {
        var doc = CAD.Document()
        try doc.addParameter(CAD.Parameter(name: "angle1", unit: .degree, expression: "45"))
        XCTAssertEqual(doc.parameters.parameter(named: "angle1")?.unit, .degree)
    }
}
