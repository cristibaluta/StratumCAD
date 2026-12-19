//
//  DemoPolylines.swift
//  StratumCAD
//
//  PLINE demos (step 5.5). Each one is a list of complete commands, exactly what an app would send to
//  `CADSession.execute`. A polyline makes one point per vertex, one point per arc center, one line or
//  arc entity per segment and one path record. IDs are handed out in a fixed order (layer 0 is #1, then
//  the points of a command, the centers of its arcs, its segments and its path), which is why a later
//  command can refer to `#4.end` and the like.
//

import Foundation
import StratumCAD

class DemoPolylines: Demo {

    private func result(_ commands: [String], shows: String) -> Demo.DemoResult {
        Demo.DemoResult(commands: commands, info: DemoInfo(shows: shows, commandCount: commands.count))
    }

    /// The same three segments, once open and once closed with C (a fourth segment back to the start).
    func demoOpenAndClosed() -> Demo.DemoResult {
        result([
            "PLINE -60,0 @40,0 @0,30 @-20,20",
            "PL 20,0 @40,0 @0,30 @-20,20 C"
        ], shows: "an open polyline and a closed one; both are one path record, so one object")
    }

    /// Relative and polar points are measured from the previous point of the same command.
    func demoRelativeAndPolar() -> Demo.DemoResult {
        result([
            "PL 0,0 @50,0 @30<120 @40<200 @0,-25",
            "PL -60,-40 @25<30 @25<-30 @25<30 @25<-30"
        ], shows: "absolute, relative and polar points in one polyline")
    }

    /// In arc mode (A) a plain point makes an arc that is tangent to the previous segment. L goes back
    /// to straight segments.
    func demoTangentArcs() -> Demo.DemoResult {
        result([
            "PL 0,0 @40,0 A @30,30 L @0,30",
            "PL -60,0 A @30,20 @30,-20 @30,20 @30,-20"
        ], shows: "A: arcs tangent to the previous segment, L: back to lines; the second one is a wave of four arcs")
    }

    /// Four lines and four arcs, all joined without a corner. The last A before C closes with an arc
    /// that is tangent to the last line.
    func demoRoundedRectangle() -> Demo.DemoResult {
        result([
            "PL 10,0 70,0 A 80,10 L 80,40 A 70,50 L 10,50 A 0,40 L 0,10 A C"
        ], shows: "a rounded rectangle: lines and tangent arcs, closed with an arc in arc mode")
    }

    /// S gives a second point on the arc, then the end. The first polyline closes in arc mode with an
    /// arc tangent to the last one, which finishes the circle; the second closes with a line.
    func demoThroughAPoint() -> Demo.DemoResult {
        result([
            "PL -100,0 A S -60,30 -20,0 C",
            "PL 20,0 A S 60,-30 100,0 L C"
        ], shows: "S: an arc through a second point. C after an arc closes with a tangent arc (a circle), after L with a line")
    }

    /// CE gives a center, counter-clockwise from the current point. The end only sets the direction.
    func demoCenter() -> Demo.DemoResult {
        result([
            "PL 0,0 A CE 0,20 20,20 L @0,30",
            "PL -50,0 A CE -30,0 -10,0",
            "POINT 0,20 -30,0"
        ], shows: "CE: an arc around a center, counter-clockwise; the end point only sets where it stops")
    }

    /// A is an included angle (negative is clockwise), R a radius (negative is the longer arc), D the
    /// direction the arc leaves in. Each is followed by the end point.
    func demoAngleRadiusDirection() -> Demo.DemoResult {
        result([
            "PL -80,0 A A 90 -40,40",
            "PL -20,0 A R 40 20,40",
            "PL 40,0 A R -40 80,40",
            "PL -80,-70 A D 90 -110,-40"
        ], shows: "A: included angle, R: radius (negative is the long arc), D: direction the arc leaves in")
    }

    /// A line and two polylines that start or end on its points. The point is shared, not copied.
    func demoSharedPoints() -> Demo.DemoResult {
        result([
            "LINE 0,0 40,0",
            "PL #4.end @0,30 A @-30,30",
            "PL #4.start @0,30"
        ], shows: "references such as #4.end: a polyline starts on an existing point and shares it")
    }

    func demoInches() -> Demo.DemoResult {
        result([
            "PL 0,0 1in,0 A 1.5in,0.5in L @0,1in",
            "PL 0,-0.5in @1in,0 @0,-0.5in C"
        ], shows: "inch input: lengths in the polyline are inches")
    }

    /// Each polyline is one command, so one U removes all of its segments and its path.
    func demoUndoRedo() -> Demo.DemoResult {
        result([
            "PL 0,0 @50,0 @0,30",
            "PL 0,0 A S 25,25 50,0 L C",
            "CIRCLE 25,0 10",
            "U",
            "U",
            "REDO"
        ], shows: "U removes a whole polyline with its path; REDO brings it back")
    }

    /// The failed commands change nothing. The message points at the faulty token.
    func demoBadInput() -> Demo.DemoResult {
        result([
            "PL 0,0 @40,0 @0,30",
            "PL",
            "PL 0,0",
            "PL 0,0 0,0",
            "PL 0,0 40,0 40,0",
            "PL 0,0 40,0 C",
            "PL 0,0 40,0 0,0 C",
            "PL #2 @40,0 @0,30 #2",
            "PL 0,0 40,0 X",
            "PL 0,0 A",
            "PL 0,0 A 40,0",
            "PL 0,0 A S 10,10 20,20",
            "PL 0,0 A CE 0,0 10,10",
            "PL 0,0 A CE 0,10 0,-5",
            "PL 0,0 A A 0 10,10",
            "PL 0,0 A A 360 10,10",
            "PL 0,0 A R 5 40,0",
            "PL 0,0 A D 0 40,0",
            "PL 0,0 40,0 A C"
        ], shows: "a bad command is refused with a message and leaves the document unchanged")
    }
}
