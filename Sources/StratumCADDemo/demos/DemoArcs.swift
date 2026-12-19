//
//  DemoArcs.swift
//  StratumCAD
//
//  ARC demos (step 5.2). Each one is a list of complete commands, exactly what an app would send to
//  `CADSession.execute`. IDs are handed out in a fixed order (layer 0 is #1, then the points of a
//  command, then its entities), which is why a later command can refer to `#4.start` and the like.
//

import Foundation
import StratumCAD

class DemoArcs: Demo {

    private func result(_ commands: [String], shows: String) -> Demo.DemoResult {
        Demo.DemoResult(commands: commands, info: DemoInfo(shows: shows, commandCount: commands.count))
    }

    /// The arc runs from the first to the last point through the middle one, in whichever direction
    /// that is: the first arc turns clockwise, the second counter-clockwise.
    func demoThreePoints() -> Demo.DemoResult {
        result([
            "POINT -40,0 0,40 40,0",
            "ARC -40,0 0,40 40,0",
            "A -30,-10 0,-35 30,-10"
        ], shows: "three points: start, a point on the arc, end; the alias A")
    }

    /// Counter-clockwise from the start to the end. The end point only gives the direction.
    func demoStartCenterEnd() -> Demo.DemoResult {
        result([
            "ARC 40,0 C 0,0 0,40",
            "ARC 30,0 C 0,0 -30,0",
            "ARC 20,0 C 0,0 20,-1",
            "POINT 0,0"
        ], shows: "start, center, end: counter-clockwise, and the end only sets the direction")
    }

    /// Center first, then the radius and two angles in degrees (counter-clockwise from +X). The arc runs
    /// counter-clockwise from the start angle to the end angle, so 200 to 20 is a half circle that
    /// wraps through 0. With A the second angle is an included angle, negative for clockwise.
    func demoCenterRadiusAngles() -> Demo.DemoResult {
        result([
            "POINT 0,0",
            "ARC C 0,0 40 30 120",
            "ARC C 0,0 30 200 20",
            "ARC C 0,0 20 0 A -90",
            "ARC C 0,0 50 -60 A 45"
        ], shows: "center, radius, start angle, end angle (or A and an included angle)")
    }

    /// The included angle is positive counter-clockwise and negative clockwise.
    func demoIncludedAngle() -> Demo.DemoResult {
        result([
            "POINT 0,0",
            "ARC 40,0 C 0,0 A 90",
            "ARC 30,0 C 0,0 A -135",
            "ARC C 0,0 20,0 A 270"
        ], shows: "start, center, included angle; the sign sets the direction")
    }

    /// Center first, then the start point and the end point (counter-clockwise).
    func demoCenterFirst() -> Demo.DemoResult {
        result([
            "POINT 0,0",
            "ARC C 0,0 40,0 0,40",
            "ARC C 0,0 30,0 -30,0",
            "ARC C 0,0 20,0 20,-1"
        ], shows: "center, start, end: the same arcs as start, center, end, typed in the other order")
    }

    /// The same chord with different included angles: positive turns counter-clockwise, so the arc
    /// bulges below the chord; negative bulges above it.
    func demoStartEndAngle() -> Demo.DemoResult {
        result([
            "POINT -40,0 40,0",
            "ARC -40,0 E 40,0 A 90",
            "ARC -40,0 E 40,0 A -90",
            "ARC -40,0 E 40,0 A 200"
        ], shows: "start, end, included angle: the radius and center are worked out")
    }

    /// Always counter-clockwise: a positive radius gives the short way round, a negative one the long way.
    func demoStartEndRadius() -> Demo.DemoResult {
        result([
            "POINT -30,0 30,0",
            "ARC -30,0 E 30,0 R 40",
            "ARC -30,0 E 30,0 R -40",
            "ARC 30,0 E -30,0 R 35"
        ], shows: "start, end, radius: positive is the short arc, negative the long one, both counter-clockwise")
    }

    /// The line makes points #2 and #3 and line #4. The arc starts and ends on them, so a half
    /// round closes the line without copying its end points.
    func demoSharedEndpoints() -> Demo.DemoResult {
        result([
            "LINE -40,0 40,0",
            "ARC #4.start 0,30 #4.end",
            "ARC #4.end 0,-30 #4.start"
        ], shows: "references such as #4.end: arcs share the end points of a line")
    }

    /// With a reference as the end, the point has to be on the circle already, because it cannot move.
    func demoCenterFromReferences() -> Demo.DemoResult {
        result([
            "LINE 0,0 40,0",
            "ARC #4.end C #4.start 0,40",
            "LINE #4.start @40<90"
        ], shows: "start and center taken from a line: the arc is a quarter turn around its first point")
    }

    /// Two lines and two arcs that share their four end points.
    func demoSlot() -> Demo.DemoResult {
        result([
            "LINE -30,-10 30,-10",
            "LINE 30,10 -30,10",
            "ARC #4.end 40,0 #7.start",
            "ARC #7.end -40,0 #4.start"
        ], shows: "a slot made of two lines and two arcs, joined at shared points")
    }

    func demoRainbow() -> Demo.DemoResult {
        let commands = [20.0, 30.0, 40.0, 50.0, 60.0].map { r in
            "ARC \(Demo.format(-r)),0 0,\(Demo.format(r)) \(Demo.format(r)),0"
        }
        return result(commands, shows: "five half circles, five commands, five undo steps")
    }

    func demoInches() -> Demo.DemoResult {
        result([
            "ARC -1in,0 0,1in 1in,0",
            "ARC 0.5in,0 C 0,0 0,1in"
        ], shows: "inch input: a half circle of radius 1 in and a quarter circle of radius 0.5 in")
    }

    /// Each arc is one command, so one U removes one arc with its three points.
    func demoUndoRedo() -> Demo.DemoResult {
        result([
            "ARC -40,0 0,40 40,0",
            "ARC 30,0 C 0,0 0,30",
            "CIRCLE 0,0 20",
            "U",
            "U",
            "REDO"
        ], shows: "U removes a whole arc; REDO brings it back")
    }

    /// The failed commands change nothing. The message points at the faulty token.
    func demoBadInput() -> Demo.DemoResult {
        result([
            "ARC -40,0 0,40 40,0",
            "ARC 0,0 10,10 20,20",
            "ARC 0,0 0,0 5,5",
            "ARC 10,0 C 10,0 0,5",
            "ARC 10,0 C 0,0 0,0",
            "ARC 10,0 C 0,0 20,0",
            "ARC 0,0 5,5",
            "ARC C 0,0 0 10 20",
            "ARC C 0,0 10 30 30",
            "ARC 10,0 C 0,0 A 360",
            "ARC 10,0 C 0,0 A 0",
            "ARC -10,0 E 10,0 R 5",
            "ARC -10,0 E 10,0"
        ], shows: "a bad command is refused with a message and leaves the document unchanged")
    }
}
