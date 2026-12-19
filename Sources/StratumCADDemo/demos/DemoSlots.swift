//
//  DemoSlots.swift
//  StratumCAD
//
//  SLOT demos (step 5.6). Each one is a list of complete commands, exactly what an app would send to
//  `CADSession.execute`. A slot makes four corner points, two arc centers, two lines, two arcs and one
//  closed path record. IDs are handed out in a fixed order (layer 0 is #1, then the points of a
//  command, its segments and its path).
//

import Foundation
import StratumCAD

class DemoSlots: Demo {

    private func result(_ commands: [String], shows: String) -> Demo.DemoResult {
        Demo.DemoResult(commands: commands, info: DemoInfo(shows: shows, commandCount: commands.count))
    }

    /// The two points are the centers of the end arcs. The slot is one width longer than they are apart.
    func demoCenterToCenter() -> Demo.DemoResult {
        result([
            "POINT 0,0 60,0",
            "SLOT C 0,0 60,0 20"
        ], shows: "center to center: the points are the arc centers (marked), then the width")
    }

    /// The two points are the outermost ends, so the slot is exactly that long.
    func demoOverall() -> Demo.DemoResult {
        result([
            "POINT -10,0 70,0",
            "SLOT O -10,0 70,0 20"
        ], shows: "overall: the points are the farthest ends of the slot (marked), then the width")
    }

    /// The same two points and width: center to center is one width longer than overall.
    func demoBothTypes() -> Demo.DemoResult {
        result([
            "POINT 0,0 60,0",
            "SLOT 0,0 60,0 20",
            "SLOT Overall 0,-50 60,-50 20"
        ], shows: "the same points and width: center to center is longer by one width. Without a type word, SLOT is center to center")
    }

    /// The second point can be relative and polar.
    func demoAngled() -> Demo.DemoResult {
        let commands = [0.0, 30.0, 60.0, 90.0, 120.0, 150.0].map { angle in
            "SLOT 0,0 @50<\(Demo.format(angle)) 8"
        }
        return result(commands, shows: "six slots from the same center, rotated by the angle of their second point (@50<angle)")
    }

    /// Slots of different widths along the same axis.
    func demoWidths() -> Demo.DemoResult {
        result([
            "SLOT C 0,40 80,40 30",
            "SLOT C 0,0 80,0 20",
            "SLOT C 0,-30 80,-30 10",
            "SLOT O 0,-50 80,-50 4"
        ], shows: "widths 30, 20, 10 and 4; the last one is an overall slot")
    }

    /// Circles make points #2 and #4 and circles #3 and #5. The slot's end arcs are centered on those
    /// points, so it shares them.
    func demoSharedCenters() -> Demo.DemoResult {
        result([
            "CIRCLE 0,0 10",
            "CIRCLE 60,0 10",
            "SLOT C #3.center #5.center 20"
        ], shows: "references such as #3.center: the slot's end arcs are concentric with two circles and share their centers")
    }

    func demoInches() -> Demo.DemoResult {
        result([
            "SLOT C 0,0 2in,0 0.5in",
            "SLOT O 0,-1in 2in,-1in 0.5in"
        ], shows: "inch input: slots 0.5 in wide")
    }

    /// Each slot is one command, so one U removes all of its lines, arcs and its path.
    func demoUndoRedo() -> Demo.DemoResult {
        result([
            "SLOT C 0,0 60,0 20",
            "SLOT C 0,30 60,30 10",
            "CIRCLE 30,-30 10",
            "U",
            "U",
            "REDO"
        ], shows: "U removes a whole slot; REDO brings it back")
    }

    /// The failed commands change nothing. The message points at the faulty token.
    func demoBadInput() -> Demo.DemoResult {
        result([
            "SLOT C 0,0 60,0 20",
            "SLOT",
            "SLOT C 0,0",
            "SLOT C 0,0 60,0",
            "SLOT C 0,0 0,0 20",
            "SLOT C 0,0 60,0 0",
            "SLOT C 0,0 60,0 -5",
            "SLOT O 0,0 10,0 20",
            "SLOT O 0,0 20,0 20",
            "SLOT X 0,0 60,0 20",
            "SLOT C 0,0 60,0 20 5",
            "SLOT C #2 #2 20"
        ], shows: "a bad command is refused with a message and leaves the document unchanged")
    }
}
