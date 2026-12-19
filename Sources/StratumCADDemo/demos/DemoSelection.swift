//
//  DemoSelection.swift
//  StratumCAD
//
//  Selection demos (step 6.3). Selecting is a library query, not a command, so each demo draws its shapes
//  with ordinary commands and lists selection rectangles. After the commands have run, the workspace asks
//  `session.select(dragFrom:to:)` for each one. A box dragged from left to right is a window (blue outline:
//  objects fully inside), from right to left a crossing selection (green dashed outline: objects that touch).
//  The objects each box selected are drawn in the colour of the box, and the panel lists them. The Select
//  tool in the canvas panel does the same live, and combines the results (replace, add, remove, toggle).
//

import Foundation
import StratumCAD

class DemoSelection: Demo {

    private func result(_ commands: [String], boxes: [Demo.SelectionBox], shows: String) -> Demo.DemoResult {
        Demo.DemoResult(commands: commands,
                        info: DemoInfo(shows: shows, commandCount: commands.count),
                        boxes: boxes)
    }

    private static func at(_ x: Double, _ y: Double, _ offset: SIMD2<Double>) -> String {
        Demo.format(SIMD2(x, y) + offset)
    }

    /// Four lines, a circle, a line, an arc, a point and a spline, with their lower left corner at `offset`.
    private func scene(at offset: SIMD2<Double>) -> [String] {
        let o = offset
        return [
            "REC \(DemoSelection.at(0, 0, o)) \(DemoSelection.at(30, 20, o))",
            "CIRCLE \(DemoSelection.at(45, 10, o)) 8",
            "LINE \(DemoSelection.at(10, 35, o)) \(DemoSelection.at(50, 35, o))",
            "ARC C \(DemoSelection.at(20, 50, o)) 8 0 180",
            "POINT \(DemoSelection.at(55, 30, o))",
            "SPLINE \(DemoSelection.at(0, 28, o)) \(DemoSelection.at(20, 42, o)) \(DemoSelection.at(40, 28, o))"
        ]
    }

    /// The same drawing twice: the left one with a window, the right one with a crossing box over the same part.
    func demoWindowAndCrossing() -> Demo.DemoResult {
        let right = SIMD2<Double>(80, 0)
        return result(scene(at: .zero) + scene(at: right), boxes: [
            Demo.SelectionBox(name: "window", from: SIMD2(-2, -2), to: SIMD2(38, 22)),
            Demo.SelectionBox(name: "crossing", from: SIMD2(38, 22) + right, to: SIMD2(-2, -2) + right)
        ], shows: "the same rectangle dragged two ways: left to right takes only what is fully inside, right to left also takes what it touches")
    }

    /// The hard cases: a line on a side, a curve that misses a corner, a circle around the box, a line through it.
    func demoEdgeCases() -> Demo.DemoResult {
        func edgeScene(_ o: SIMD2<Double>) -> [String] {
            [
                "LINE \(DemoSelection.at(-10, 10, o)) \(DemoSelection.at(30, 10, o))",
                "LINE \(DemoSelection.at(5, 5, o)) \(DemoSelection.at(15, 5, o))",
                "CIRCLE \(DemoSelection.at(10, 10, o)) 25",
                "LINE \(DemoSelection.at(0, 20, o)) \(DemoSelection.at(20, 20, o))",
                "CIRCLE \(DemoSelection.at(32, 32, o)) 12",
                "POINT \(DemoSelection.at(10, 15, o))",
                "POINT \(DemoSelection.at(25, 10, o))",
                "SPLINE \(DemoSelection.at(-10, -5, o)) \(DemoSelection.at(10, 10, o)) \(DemoSelection.at(30, 25, o))"
            ]
        }
        let right = SIMD2<Double>(100, 0)
        return result(edgeScene(.zero) + edgeScene(right), boxes: [
            Demo.SelectionBox(name: "window", from: SIMD2(0, 0), to: SIMD2(20, 20)),
            Demo.SelectionBox(name: "crossing", from: SIMD2(20, 20) + right, to: SIMD2(0, 0) + right)
        ], shows: "a window needs the whole object inside (a line on a side counts); crossing needs a touch: a circle around the box and a circle whose bounding box only meets a corner are not touched")
    }

    /// A grid of small circles with a diagonal line through it.
    func demoCrowded() -> Demo.DemoResult {
        var commands: [String] = []
        for row in 0..<4 {
            for column in 0..<6 {
                commands.append("CIRCLE \(Demo.format(Double(column) * 10)),\(Demo.format(Double(row) * 10)) 3")
            }
        }
        commands.append("LINE -5,-5 65,35")
        return result(commands, boxes: [
            Demo.SelectionBox(name: "window, 2 by 2", from: SIMD2(-5, -5), to: SIMD2(15, 15)),
            Demo.SelectionBox(name: "crossing, a row", from: SIMD2(66, 9), to: SIMD2(-6, 11)),
            Demo.SelectionBox(name: "window, nothing whole", from: SIMD2(31, 21), to: SIMD2(39, 29)),
            Demo.SelectionBox(name: "crossing, one circle", from: SIMD2(39, -2), to: SIMD2(34, 2))
        ], shows: "24 circles and a line: a window takes whole circles only, a thin crossing box takes every circle it cuts and the line")
    }
}
