//
//  DemoPolygons.swift
//  StratumCAD
//
//  POLYGON demos (step 5.4). Each one is a list of complete commands, exactly what an app would send
//  to `CADSession.execute`. A polygon makes one point and one line per side. IDs are handed out in a
//  fixed order (layer 0 is #1, then the points of a command, then its lines).
//

import Foundation
import StratumCAD

class DemoPolygons: Demo {

    private func result(_ commands: [String], shows: String) -> Demo.DemoResult {
        Demo.DemoResult(commands: commands, info: DemoInfo(shows: shows, commandCount: commands.count))
    }

    /// The same circle and radius: inscribed puts the corners on the circle, circumscribed puts the
    /// middle of each side on it.
    func demoInscribedAndCircumscribed() -> Demo.DemoResult {
        result([
            "CIRCLE 0,0 30",
            "POLYGON 6 0,0 I 30",
            "POL 6 0,0 C 30"
        ], shows: "I: corners on the circle. C: sides touch the circle. Alias POL")
    }

    /// With a typed radius, one side is horizontal at the bottom.
    func demoSides() -> Demo.DemoResult {
        let commands = (3...8).map { n -> String in
            let column = Double(n - 3) - 2.5
            let center = SIMD2(column * 36, 0)
            return "POLYGON \(n) \(Demo.format(center)) I 15"
        }
        return result(commands, shows: "3 to 8 sides, inscribed in circles of the same radius; one side is horizontal")
    }

    /// A point as the radius sets the rotation: it is the first corner for I, and the middle of
    /// the first side for C.
    func demoRadiusPoint() -> Demo.DemoResult {
        result([
            "POINT 0,0 0,40 40,0",
            "POL 5 0,0 I 0,40",
            "POL 5 0,0 C 40,0"
        ], shows: "the radius as a point: a corner (I) or the middle of a side (C), which sets the rotation")
    }

    /// A relative radius point is measured from the center.
    func demoRotated() -> Demo.DemoResult {
        let commands = [0.0, 15.0, 30.0, 45.0, 60.0].map { angle in
            "POL 4 0,0 I @40<\(Demo.format(angle))"
        }
        return result(commands, shows: "five squares, each rotated by the angle of its radius point (@40<angle)")
    }

    /// The line makes points #2 and #3 and line #4. The polygon's first corner is the line's end point.
    func demoSharedCorner() -> Demo.DemoResult {
        result([
            "LINE 0,0 40,0",
            "POL 6 0,0 I #4.end",
            "POL 3 #4.end I @25<180"
        ], shows: "references such as #4.end: an inscribed corner on an existing point is shared")
    }

    func demoInches() -> Demo.DemoResult {
        result([
            "POL 8 0,0 I 1in",
            "POL 8 0,0 C 1in"
        ], shows: "inch input: an octagon in and about a circle of radius 1 in")
    }

    /// Each polygon is one command, so one U removes all of its sides.
    func demoUndoRedo() -> Demo.DemoResult {
        result([
            "POL 6 0,0 I 40",
            "POL 6 0,0 C 25",
            "POL 3 0,0 I 15",
            "U",
            "U",
            "REDO"
        ], shows: "U removes a whole polygon; REDO brings it back")
    }

    /// The failed commands change nothing. The message points at the faulty token.
    func demoBadInput() -> Demo.DemoResult {
        result([
            "POL 6 0,0 I 30",
            "POL 2 0,0 I 30",
            "POL 1025 0,0 I 30",
            "POL 4.5 0,0 I 30",
            "POL 6 0,0 30",
            "POL 6 0,0 I 0",
            "POL 6 0,0 I",
            "POL 6 0,0 C 0,0",
            "POL 1000 0,0 I 0.1"
        ], shows: "a bad command is refused with a message and leaves the document unchanged")
    }
}
