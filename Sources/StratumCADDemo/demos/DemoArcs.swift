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
            "ARC 0,0 5,5"
        ], shows: "a bad command is refused with a message and leaves the document unchanged")
    }
}
