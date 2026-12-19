//
//  DemoIntersections.swift
//  StratumCAD
//
//  Curve intersection demos (step 6.1). Intersections are a library query, not a command, so each demo
//  draws its pairs of curves with ordinary commands (LINE, CIRCLE, ARC), asks the library where each pair
//  meets (`CAD.Primitive.intersections(with:)`) and marks the answer with one POINT command. The panel on
//  the canvas lists the answer for every pair. Pairs are laid out in a grid, three to a row.
//

import Foundation
import StratumCAD

class DemoIntersections: Demo {

    /// A curve that can be drawn with a command and handed to the library as a primitive.
    private enum Shape {
        case line(SIMD2<Double>, SIMD2<Double>)
        case circle(center: SIMD2<Double>, radius: Double)
        /// Counter-clockwise from the start angle to the end angle, in degrees.
        case arc(center: SIMD2<Double>, radius: Double, from: Double, to: Double)

        func moved(by offset: SIMD2<Double>) -> Shape {
            switch self {
            case let .line(a, b): return .line(a + offset, b + offset)
            case let .circle(c, r): return .circle(center: c + offset, radius: r)
            case let .arc(c, r, a, b): return .arc(center: c + offset, radius: r, from: a, to: b)
            }
        }

        var command: String {
            switch self {
            case let .line(a, b):
                return "LINE \(Demo.format(a)) \(Demo.format(b))"
            case let .circle(c, r):
                return "CIRCLE \(Demo.format(c)) \(Demo.format(r))"
            case let .arc(c, r, a, b):
                return "ARC C \(Demo.format(c)) \(Demo.format(r)) \(Demo.format(a)) \(Demo.format(b))"
            }
        }

        var primitive: CAD.Primitive {
            switch self {
            case let .line(a, b):
                return .line(start: a, end: b)
            case let .circle(c, r):
                return .circle(center: c, radius: r)
            case let .arc(c, r, a, b):
                let start = a * Double.pi / 180
                let sweep = CAD.ccwSweep(from: start, to: b * Double.pi / 180)
                return .arc(center: c, radius: r, startAngle: start, sweep: sweep)
            }
        }
    }

    private struct Pair {
        let name: String
        let first: Shape
        let second: Shape
    }

    /// One demo from pairs of curves: draws them, asks the library, marks the answers.
    private func result(_ pairs: [Pair], shows: String) -> Demo.DemoResult {
        var commands: [String] = []
        var rows: [DemoInfo.Row] = []
        var marks: [SIMD2<Double>] = []

        for (index, pair) in pairs.enumerated() {
            let offset = SIMD2<Double>(Double(index % 3) * 100, -Double(index / 3) * 90)
            let a = pair.first.moved(by: offset)
            let b = pair.second.moved(by: offset)
            commands.append(a.command)
            commands.append(b.command)

            let found = a.primitive.intersections(with: b.primitive)
            rows.append(DemoInfo.Row("\(index + 1). \(pair.name)", DemoIntersections.describe(found)))
            if let found {
                for hit in found.points {
                    marks.append(hit.point)
                }
                for overlap in found.overlaps {
                    marks.append(overlap.start)
                    if overlap.end != overlap.start {
                        marks.append(overlap.end)
                    }
                }
            }
        }
        if !marks.isEmpty {
            commands.append("POINT " + marks.map { Demo.format($0) }.joined(separator: " "))
        }

        let demo = DemoInfo.Block(title: "Demo", rows: [
            DemoInfo.Row("Commands", "\(commands.count)"),
            DemoInfo.Row("Shows", shows)
        ])
        return Demo.DemoResult(commands: commands,
                               info: DemoInfo(blocks: [demo, DemoInfo.Block(title: "Intersections", rows: rows)]))
    }

    private static func describe(_ found: CAD.IntersectionSet?) -> String {
        guard let found else {
            return "not covered"
        }
        if found.isEmpty {
            return "none"
        }
        var parts: [String] = []
        for hit in found.points {
            parts.append((hit.isTangent ? "tangent " : "") + Demo.format(hit.point))
        }
        for overlap in found.overlaps {
            if overlap.start == overlap.end {
                parts.append("whole circle")
            } else {
                parts.append("overlap \(Demo.format(overlap.start)) to \(Demo.format(overlap.end))")
            }
        }
        return parts.joined(separator: "  ")
    }

    /// Crossing, touching at an end, missing by a little, parallel, and lying over each other.
    func demoLines() -> Demo.DemoResult {
        result([
            Pair(name: "crossing",
                 first: .line(SIMD2(0, 0), SIMD2(60, 40)),
                 second: .line(SIMD2(0, 40), SIMD2(60, 0))),
            Pair(name: "T junction",
                 first: .line(SIMD2(0, 20), SIMD2(60, 20)),
                 second: .line(SIMD2(30, 0), SIMD2(30, 20))),
            Pair(name: "shared corner",
                 first: .line(SIMD2(0, 0), SIMD2(40, 0)),
                 second: .line(SIMD2(40, 0), SIMD2(40, 40))),
            Pair(name: "stops 2 short",
                 first: .line(SIMD2(0, 0), SIMD2(28, 0)),
                 second: .line(SIMD2(30, -20), SIMD2(30, 20))),
            Pair(name: "parallel",
                 first: .line(SIMD2(0, 0), SIMD2(60, 0)),
                 second: .line(SIMD2(0, 10), SIMD2(60, 10))),
            Pair(name: "end to end",
                 first: .line(SIMD2(0, 0), SIMD2(30, 0)),
                 second: .line(SIMD2(30, 0), SIMD2(60, 0))),
            Pair(name: "overlapping",
                 first: .line(SIMD2(0, 0), SIMD2(40, 0)),
                 second: .line(SIMD2(20, 0), SIMD2(60, 0)))
        ], shows: "line and line: crossing, touching, a near miss, parallel and collinear lines (hits are marked)")
    }

    /// A line through a circle, grazing it, missing it and ending inside it.
    func demoLineAndCircle() -> Demo.DemoResult {
        let circle = Shape.circle(center: SIMD2(30, 20), radius: 20)
        return result([
            Pair(name: "through the circle", first: .line(SIMD2(0, 20), SIMD2(60, 20)), second: circle),
            Pair(name: "tangent", first: .line(SIMD2(0, 40), SIMD2(60, 40)), second: circle),
            Pair(name: "misses by 5", first: .line(SIMD2(0, 45), SIMD2(60, 45)), second: circle),
            Pair(name: "ends at the center", first: .line(SIMD2(0, 20), SIMD2(30, 20)), second: circle),
            Pair(name: "stops 2 short", first: .line(SIMD2(0, 20), SIMD2(8, 20)), second: circle),
            Pair(name: "tilted", first: .line(SIMD2(5, 0), SIMD2(55, 40)), second: circle)
        ], shows: "line and circle: two hits, one tangent hit, a miss, one hit when the line ends inside, a near miss")
    }

    /// Two circles crossing, touching from outside and inside, apart, nested and the same.
    func demoCircles() -> Demo.DemoResult {
        result([
            Pair(name: "crossing",
                 first: .circle(center: SIMD2(20, 20), radius: 20),
                 second: .circle(center: SIMD2(45, 20), radius: 20)),
            Pair(name: "touch outside",
                 first: .circle(center: SIMD2(20, 20), radius: 20),
                 second: .circle(center: SIMD2(60, 20), radius: 20)),
            Pair(name: "touch inside",
                 first: .circle(center: SIMD2(30, 30), radius: 30),
                 second: .circle(center: SIMD2(20, 30), radius: 20)),
            Pair(name: "nested",
                 first: .circle(center: SIMD2(30, 30), radius: 30),
                 second: .circle(center: SIMD2(35, 30), radius: 10)),
            Pair(name: "apart",
                 first: .circle(center: SIMD2(20, 20), radius: 15),
                 second: .circle(center: SIMD2(60, 20), radius: 15)),
            Pair(name: "same circle",
                 first: .circle(center: SIMD2(30, 30), radius: 25),
                 second: .circle(center: SIMD2(30, 30), radius: 25))
        ], shows: "circle and circle: two hits, tangent from outside and inside, nested, apart and identical")
    }

    /// Arcs only count where they are: a hit on the circle but outside the arc is not a hit.
    func demoArcs() -> Demo.DemoResult {
        let upperHalf = Shape.arc(center: SIMD2(30, 0), radius: 30, from: 0, to: 180)
        return result([
            Pair(name: "line through arc", first: upperHalf, second: .line(SIMD2(0, 15), SIMD2(60, 15))),
            Pair(name: "line past the arc", first: upperHalf, second: .line(SIMD2(0, -15), SIMD2(60, -15))),
            Pair(name: "tangent line", first: upperHalf, second: .line(SIMD2(0, 30), SIMD2(60, 30))),
            Pair(name: "arc and circle",
                 first: .arc(center: SIMD2(20, 20), radius: 20, from: 0, to: 90),
                 second: .circle(center: SIMD2(40, 20), radius: 20)),
            Pair(name: "arc and arc",
                 first: .arc(center: SIMD2(20, 0), radius: 20, from: 0, to: 180),
                 second: .arc(center: SIMD2(40, 0), radius: 20, from: 0, to: 180)),
            Pair(name: "arcs overlapping",
                 first: .arc(center: SIMD2(30, 0), radius: 30, from: 0, to: 120),
                 second: .arc(center: SIMD2(30, 0), radius: 30, from: 60, to: 180)),
            Pair(name: "arcs end to end",
                 first: .arc(center: SIMD2(30, 0), radius: 30, from: 0, to: 90),
                 second: .arc(center: SIMD2(30, 0), radius: 30, from: 90, to: 180)),
            Pair(name: "arc and its circle",
                 first: .arc(center: SIMD2(30, 0), radius: 30, from: 30, to: 150),
                 second: .circle(center: SIMD2(30, 0), radius: 30))
        ], shows: "arc with line, circle and arc: hits outside the arc are dropped; shared stretches are overlaps")
    }
}
