//
//  DemoRectangles.swift
//  StratumCAD
//
//  RECTANG demos (step 5.3). Each one is a list of complete commands, exactly what an app would send
//  to `CADSession.execute`. A rectangle makes four points and four lines, so the first one is
//  #2 to #5 for the points and #6 to #9 for the lines (layer 0 is #1).
//

import Foundation
import StratumCAD

class DemoRectangles: Demo {

    private func result(_ commands: [String], shows: String) -> Demo.DemoResult {
        Demo.DemoResult(commands: commands, info: DemoInfo(shows: shows, commandCount: commands.count))
    }

    func demoTwoCorners() -> Demo.DemoResult {
        result([
            "RECTANG -40,-25 40,25",
            "REC -20,-10 @40,20"
        ], shows: "two opposite corners, absolute and relative; the alias REC")
    }

    /// Width goes along X and height along Y; a negative size goes the other way.
    func demoWidthAndHeight() -> Demo.DemoResult {
        result([
            "REC 0,0 D 60 40",
            "REC 0,0 D -30 -20",
            "REC 0,0 Dimensions -15 10"
        ], shows: "one corner with a typed width and height; negative sizes flip the direction")
    }

    /// The line makes points #2 and #3 and line #4. The rectangle uses them as two opposite
    /// corners, so it shares them and the line becomes its diagonal.
    func demoSharedCorners() -> Demo.DemoResult {
        result([
            "LINE -40,-20 40,20",
            "REC #4.start #4.end"
        ], shows: "references such as #4.start: a rectangle on existing points, no new points for them")
    }

    func demoInches() -> Demo.DemoResult {
        result([
            "REC -1in,-0.5in 1in,0.5in",
            "REC 0,0 D 1in 25mm"
        ], shows: "inch input: a 2 in by 1 in rectangle, and a corner with 1 in by 25 mm")
    }

    func demoNested() -> Demo.DemoResult {
        let commands = [50.0, 40.0, 30.0, 20.0, 10.0].map { r in
            "REC \(Demo.format(-r)),\(Demo.format(-r)) \(Demo.format(r)),\(Demo.format(r))"
        }
        return result(commands, shows: "five nested squares, five commands, five undo steps")
    }

    /// Each rectangle is one command, so one U removes all four of its lines.
    func demoUndoRedo() -> Demo.DemoResult {
        result([
            "REC -40,-25 40,25",
            "REC -20,-10 @40,20",
            "CIRCLE 0,0 15",
            "U",
            "U",
            "REDO"
        ], shows: "U removes a whole rectangle; REDO brings it back")
    }

    /// The failed commands change nothing. The message points at the faulty token.
    func demoBadInput() -> Demo.DemoResult {
        result([
            "REC -30,-20 30,20",
            "REC 0,0 0,50",
            "REC 0,0 50,0",
            "REC 0,0 D 0 5",
            "REC 0,0 D 10",
            "REC 0,0",
            "REC @5,5 10,10"
        ], shows: "a bad command is refused with a message and leaves the document unchanged")
    }
}
