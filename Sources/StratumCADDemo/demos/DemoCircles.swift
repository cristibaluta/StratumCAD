//
//  DemoCircles.swift
//  StratumCAD
//
//  POINT and CIRCLE demos (step 5.1). Each one is a list of complete commands, exactly what an app
//  would send to `CADSession.execute`. IDs are handed out in a fixed order (layer 0 is #1, then the
//  points of a command, then its entities), which is why a later command can refer to `#3.center`
//  and the like.
//

import Foundation
import StratumCAD

class DemoCircles: Demo {

    private func result(_ commands: [String], shows: String) -> Demo.DemoResult {
        Demo.DemoResult(commands: commands, info: DemoInfo(shows: shows, commandCount: commands.count))
    }

    /// Standalone points are drawn as small crosses. Relative points are measured from the previous
    /// point of the same command.
    func demoPoints() -> Demo.DemoResult {
        result([
            "POINT 0,0",
            "PO -30,20 30,20",
            "POINT -30,-20 @60,0 @0,-10"
        ], shows: "POINT and its alias PO; several points in one command, one undo step")
    }

    func demoCenterRadius() -> Demo.DemoResult {
        result([
            "CIRCLE 0,0 40",
            "C 0,0 25",
            "C 60,0 12.5"
        ], shows: "center and radius, and the alias C")
    }

    func demoCenterDiameter() -> Demo.DemoResult {
        result([
            "CIRCLE 0,0 D 80",
            "CIRCLE 0,0 D 50",
            "CIRCLE 60,0 Diameter 25"
        ], shows: "center and diameter: the D option, then the diameter")
    }

    /// The two points are the ends of a diameter. They are drawn as POINT objects to show where
    /// they are; the circle itself keeps only its new center and radius.
    func demoTwoPoints() -> Demo.DemoResult {
        result([
            "POINT -40,0 40,0",
            "CIRCLE 2P -40,0 40,0",
            "POINT 0,50 30,10",
            "CIRCLE 2P 0,50 30,10"
        ], shows: "2P: the circle whose diameter runs between two points")
    }

    /// The circle through the three corners of the triangle (its circumscribed circle).
    func demoThreePoints() -> Demo.DemoResult {
        result([
            "LINE -30,-20 30,-20 0,35 C",
            "CIRCLE 3P -30,-20 30,-20 0,35",
            "POINT -50,40 -30,55 -10,45",
            "CIRCLE 3P -50,40 -30,55 -10,45"
        ], shows: "3P: the circle that passes through three points")
    }

    /// The first circle makes point #2 and circle #3. The next commands use `#3.center`, so the
    /// circles share that point instead of copying it: moving it later moves all of them.
    func demoSharedCenters() -> Demo.DemoResult {
        result([
            "CIRCLE 0,0 40",
            "CIRCLE #3.center 30",
            "CIRCLE #3.center D 20",
            "LINE #3.center @40<30"
        ], shows: "references such as #3.center: concentric circles share one center point")
    }

    func demoInches() -> Demo.DemoResult {
        result([
            "CIRCLE 0,0 1in",
            "CIRCLE 0,0 D 1in",
            "CIRCLE 0,0 20mm"
        ], shows: "inch input: radius 1 in (25.4 mm), diameter 1 in (12.7 mm radius) and a 20 mm radius")
    }

    /// Seven circles of the same radius: one in the middle and six on a circle of that radius.
    func demoFlower() -> Demo.DemoResult {
        let radius = 20.0
        var commands = ["CIRCLE 0,0 \(Demo.format(radius))"]
        for k in 0..<6 {
            let angle = Double(k) * Double.pi / 3
            let center = SIMD2(radius * cos(angle), radius * sin(angle))
            commands.append("CIRCLE \(Demo.format(center)) \(Demo.format(radius))")
        }
        return result(commands, shows: "seven circles, seven commands, seven undo steps; try U in the command field")
    }

    /// Each circle is one command, so one U removes one circle (and its center point).
    func demoUndoRedo() -> Demo.DemoResult {
        result([
            "CIRCLE 0,0 40",
            "CIRCLE 2P -20,0 20,0",
            "CIRCLE 3P -30,-20 30,-20 0,35",
            "POINT 0,0",
            "U",
            "U",
            "REDO"
        ], shows: "U removes a whole circle with its center; REDO brings it back")
    }

    /// The failed commands change nothing. The message points at the faulty token.
    func demoBadInput() -> Demo.DemoResult {
        result([
            "CIRCLE 0,0 20",
            "CIRCLE 0,0 0",
            "CIRCLE 0,0 -5",
            "CIRCLE 0,0",
            "CIRCLE 2P 5,5 5,5",
            "CIRCLE 3P 0,0 10,10 20,20",
            "POINT @5,5"
        ], shows: "a bad command is refused with a message and leaves the document unchanged")
    }
}
