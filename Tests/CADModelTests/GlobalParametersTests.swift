import XCTest
@testable import CADModel

final class GlobalParametersTests: XCTestCase {
    func code(_ body: () throws -> Void) -> CAD.ModelError.Code? {
        do {
            try body()
            return nil
        } catch {
            return (error as? CAD.ModelError)?.code
        }
    }

    func eval(_ text: String, names: [String: CAD.Quantity] = [:]) throws -> CAD.Quantity {
        try CAD.ParameterExpression.evaluate(text) { name in
            names[name]
        }
    }

    func expressionError(_ text: String) -> CAD.ExpressionError? {
        do {
            _ = try eval(text)
            return nil
        } catch {
            return error as? CAD.ExpressionError
        }
    }

    // MARK: expressions

    func testNumbersAndUnits() throws {
        XCTAssertEqual(try eval("300 mm"), CAD.Quantity(300, .length))
        XCTAssertEqual(try eval("300mm"), CAD.Quantity(300, .length))
        XCTAssertEqual(try eval("1in"), CAD.Quantity(25.4, .length))
        XCTAssertEqual(try eval("90deg"), CAD.Quantity(90, .angle))
        XCTAssertEqual(try eval("1.5"), CAD.Quantity(1.5, .scalar))
        XCTAssertEqual(try eval(".5"), CAD.Quantity(0.5, .scalar))
        XCTAssertEqual(try eval("1e3"), CAD.Quantity(1000, .scalar))
        XCTAssertEqual(try eval("pi").value, Double.pi, accuracy: 1e-12)
        let rad = try eval("1rad")
        XCTAssertEqual(rad.kind, .angle)
        XCTAssertEqual(rad.value, 180 / Double.pi, accuracy: 1e-9)
    }

    func testPrecedenceAndAssociativity() throws {
        XCTAssertEqual(try eval("2 + 3 * 4").value, 14)
        XCTAssertEqual(try eval("(2 + 3) * 4").value, 20)
        XCTAssertEqual(try eval("2 ^ 3 ^ 2").value, 512)
        XCTAssertEqual(try eval("-2 ^ 2").value, -4)
        XCTAssertEqual(try eval("2 ^ -1").value, 0.5)
        XCTAssertEqual(try eval("10 - 4 - 3").value, 3)
        XCTAssertEqual(try eval("8 / 4 / 2").value, 1)
    }

    func testKindsOfResults() throws {
        XCTAssertEqual(try eval("10mm / 4"), CAD.Quantity(2.5, .length))
        XCTAssertEqual(try eval("2 * 10mm"), CAD.Quantity(20, .length))
        XCTAssertEqual(try eval("10mm / 2mm"), CAD.Quantity(5, .scalar))
        XCTAssertEqual(try eval("-5mm"), CAD.Quantity(-5, .length))
        XCTAssertEqual(try eval("1in + 1mm"), CAD.Quantity(26.4, .length))
    }

    func testNamesAreLookedUpIgnoringNothingButTheLookup() throws {
        let names = ["w": CAD.Quantity(300, .length), "n": CAD.Quantity(3, .scalar)]
        XCTAssertEqual(try eval("w / n", names: names), CAD.Quantity(100, .length))
        XCTAssertEqual(try CAD.ParameterExpression.names(in: "W + w * margin - 2 * pi"), ["W", "margin", "pi"])
    }

    func testExpressionErrors() {
        XCTAssertNotNil(expressionError(""))
        XCTAssertNotNil(expressionError("   "))
        XCTAssertNotNil(expressionError("2 +"))
        XCTAssertNotNil(expressionError("(2"))
        XCTAssertNotNil(expressionError("2 3"))
        XCTAssertNotNil(expressionError("2 $ 3"))
        XCTAssertNotNil(expressionError("5xyz"))
        XCTAssertNotNil(expressionError("1 / 0"))
        XCTAssertNotNil(expressionError("5mm + 3"))              // a length and a plain number
        XCTAssertNotNil(expressionError("5mm + 3deg"))
        XCTAssertNotNil(expressionError("5mm * 2mm"))
        XCTAssertNotNil(expressionError("2 / 5mm"))
        XCTAssertNotNil(expressionError("5mm ^ 2"))
        XCTAssertNotNil(expressionError("10 ^ 1000"))
        XCTAssertNotNil(expressionError("unknown_name"))
    }

    func testErrorPointsAtTheProblem() {
        XCTAssertEqual(expressionError("5mm + 3")?.range, 4..<5)
        XCTAssertEqual(expressionError("1 + foo")?.range, 4..<7)
    }

    // MARK: the set

    func standardSet() throws -> CAD.GlobalParameters {
        var set = CAD.GlobalParameters()
        try set.set(CAD.Parameter(name: "stock_w", expression: "300 mm"))
        try set.set(CAD.Parameter(name: "margin", expression: "10 mm"))
        try set.set(CAD.Parameter(name: "pocket_w", expression: "stock_w - 2 * margin"))
        return set
    }

    func testParametersUseEachOther() throws {
        let set = try standardSet()
        XCTAssertEqual(set.value(of: "pocket_w"), CAD.Quantity(280, .length))
        XCTAssertEqual(set.value(of: "POCKET_W"), CAD.Quantity(280, .length))
        XCTAssertEqual(try set.evaluate("pocket_w / 2"), CAD.Quantity(140, .length))
        XCTAssertEqual(set.all.map { $0.name }, ["stock_w", "margin", "pocket_w"])
    }

    func testOrderOfAListDoesNotMatter() throws {
        let set = try CAD.GlobalParameters([
            CAD.Parameter(name: "pocket_w", expression: "stock_w - 2 * margin"),
            CAD.Parameter(name: "stock_w", expression: "300 mm"),
            CAD.Parameter(name: "margin", expression: "10 mm")
        ])
        XCTAssertEqual(set.value(of: "pocket_w"), CAD.Quantity(280, .length))
    }

    func testChangingAParameterUpdatesTheOnesThatUseIt() throws {
        var set = try standardSet()
        try set.set(CAD.Parameter(name: "stock_w", expression: "400 mm"))
        XCTAssertEqual(set.value(of: "pocket_w"), CAD.Quantity(380, .length))
        XCTAssertEqual(set.all.count, 3)
    }

    func testReplacingIgnoresCaseAndKeepsThePlace() throws {
        var set = try standardSet()
        try set.set(CAD.Parameter(name: "MARGIN", expression: "5 mm"))
        XCTAssertEqual(set.all.map { $0.name }, ["stock_w", "MARGIN", "pocket_w"])
        XCTAssertEqual(set.value(of: "pocket_w"), CAD.Quantity(290, .length))
    }

    func testAPlainNumberTakesTheUnitOfTheParameter() throws {
        var set = CAD.GlobalParameters()
        try set.set(CAD.Parameter(name: "depth", unit: .inch, expression: "2"))
        try set.set(CAD.Parameter(name: "tilt", unit: .radian, expression: "pi"))
        try set.set(CAD.Parameter(name: "count", unit: .unitless, expression: "6"))
        try set.set(CAD.Parameter(name: "turn", unit: .degree, expression: "90"))
        XCTAssertEqual(set.value(of: "depth"), CAD.Quantity(50.8, .length))
        XCTAssertEqual(set.value(of: "tilt")?.value ?? 0, 180, accuracy: 1e-9)
        XCTAssertEqual(set.value(of: "tilt")?.kind, .angle)
        XCTAssertEqual(set.value(of: "count"), CAD.Quantity(6, .scalar))
        XCTAssertEqual(set.value(of: "turn"), CAD.Quantity(90, .angle))
    }

    func testRejectionsLeaveTheSetAsItWas() throws {
        var set = try standardSet()
        let before = set

        XCTAssertEqual(code { try set.set(CAD.Parameter(name: "1a", expression: "1")) }, .invalidName)
        XCTAssertEqual(code { try set.set(CAD.Parameter(name: "a b", expression: "1")) }, .invalidName)
        XCTAssertEqual(code { try set.set(CAD.Parameter(name: "pi", expression: "1")) }, .invalidName)
        XCTAssertEqual(code { try set.set(CAD.Parameter(name: "mm", expression: "1")) }, .invalidName)
        XCTAssertEqual(code { try set.set(CAD.Parameter(name: "empty", expression: "  ")) }, .invalidValue)
        XCTAssertEqual(code { try set.set(CAD.Parameter(name: "bad", expression: "1 +")) }, .invalidExpression)
        XCTAssertEqual(code { try set.set(CAD.Parameter(name: "bad", expression: "nothing_here")) }, .invalidExpression)
        // An angle cannot be a length, and the other way round.
        XCTAssertEqual(code { try set.set(CAD.Parameter(name: "a", unit: .degree, expression: "5mm")) }, .invalidExpression)
        XCTAssertEqual(code { try set.set(CAD.Parameter(name: "l", unit: .millimetre, expression: "5deg")) }, .invalidExpression)
        XCTAssertEqual(code { try set.set(CAD.Parameter(name: "n", unit: .unitless, expression: "5mm")) }, .invalidExpression)
        // Making a parameter an angle breaks the one that adds lengths to it.
        XCTAssertEqual(code { try set.set(CAD.Parameter(name: "margin", unit: .degree, expression: "10")) },
                       .invalidExpression)

        XCTAssertEqual(set, before)
    }

    func testCyclesAreRejected() throws {
        var set = CAD.GlobalParameters()
        try set.set(CAD.Parameter(name: "a", expression: "1 mm"))
        try set.set(CAD.Parameter(name: "b", expression: "a * 2"))
        try set.set(CAD.Parameter(name: "c", expression: "b + 1 mm"))
        let before = set

        XCTAssertEqual(code { try set.set(CAD.Parameter(name: "a", expression: "c")) }, .parameterCycle)
        XCTAssertEqual(code { try set.set(CAD.Parameter(name: "a", expression: "a")) }, .parameterCycle)
        XCTAssertEqual(set, before)

        XCTAssertEqual(code {
            _ = try CAD.GlobalParameters([CAD.Parameter(name: "x", expression: "y"),
                                          CAD.Parameter(name: "y", expression: "x")])
        }, .parameterCycle)
    }

    func testDuplicateNamesInAListAreRejected() {
        XCTAssertEqual(code {
            _ = try CAD.GlobalParameters([CAD.Parameter(name: "x", expression: "1"),
                                          CAD.Parameter(name: "X", expression: "2")])
        }, .duplicateName)
    }

    func testRemovingAndDependents() throws {
        var set = try standardSet()
        XCTAssertEqual(set.dependents(of: "stock_w"), ["pocket_w"])
        XCTAssertEqual(set.dependents(of: "MARGIN"), ["pocket_w"])
        XCTAssertEqual(set.dependents(of: "pocket_w"), [])

        XCTAssertEqual(code { try set.remove(named: "margin") }, .parameterInUse)
        XCTAssertEqual(code { try set.remove(named: "nope") }, .danglingReference)
        XCTAssertEqual(set.all.count, 3)

        let removed = try set.remove(named: "pocket_w")
        XCTAssertEqual(removed.name, "pocket_w")
        XCTAssertNil(set.value(of: "pocket_w"))
        try set.remove(named: "margin")
        XCTAssertEqual(set.all.map { $0.name }, ["stock_w"])
    }

    func testKnownNames() throws {
        let set = try standardSet()
        XCTAssertTrue(set.isKnownName("margin"))
        XCTAssertTrue(set.isKnownName("PI"))
        XCTAssertFalse(set.isKnownName("nope"))
    }
}
