//
//  DemoInference.swift
//  StratumCAD
//
//  Inferred constraint demos (step 9.5). Each demo starts with `INFER ON`: inference is off by default
//  until the modify commands keep constraints (step 9.6). Typed sizes become driving dimensions, points
//  typed at 0,0 are fixed, snaps to `#12.mid` become MIDPOINT constraints, and lines that are (nearly)
//  horizontal or vertical are held that way. The command list shows what each command inferred.
//

import Foundation
import StratumCAD

class DemoInference: Demo {

    private func result(_ commands: [String], shows: String) -> Demo.DemoResult {
        Demo.DemoResult(commands: commands,
                        info: DemoInfo(shows: shows, commandCount: commands.count))
    }

    /// The example of the spec: a fully constrained rectangle from one command.
    func demoRectangle() -> Demo.DemoResult {
        result([
            "INFER ON",
            "REC 0,0 @120,80",                    // corners #2 to #5, lines #6 to #9, constraints #10 to #16
            "DCON EDIT #15 150",
            "DCON EDIT #16 50"
        ], shows: "REC 0,0 @120,80 gives square sides, a corner fixed at the origin and driving width and height; editing the inferred dimensions resizes it")
    }

    /// Typed relative and polar points, and lines drawn nearly straight.
    func demoLines() -> Demo.DemoResult {
        result([
            "INFER ON",
            "L 0,0 @100,0 @0,60",                 // fixed start, distance and horizontal, vertical and distance
            "L 10,80 110,81",                     // nearly horizontal: straightened
            "L 130,0 131,70",                     // nearly vertical: straightened
            "L 150,0 @80<30",                     // a polar length
            "L 150,40 190,75"                     // free: no constraint
        ], shows: "typed offsets become distances, a zero part makes a line horizontal or vertical, a line within 1° of an axis is straightened, a polar length is kept; a free line gets nothing")
    }

    /// A snap to the middle of a line stays there.
    func demoMidpointSnap() -> Demo.DemoResult {
        result([
            "INFER ON",
            "L 0,0 @120,0",                       // #4; fixed #5, distance #6, horizontal #7
            "L #4.mid @0,60",                     // points #8 #9, line #10; midpoint, vertical, distance
            "DCON EDIT #6 200"
        ], shows: "a line started at #4.mid stays on the middle: lengthening the base to 200 moves it to x = 100")
    }

    /// Sizes typed with parameters follow them.
    func demoParameters() -> Demo.DemoResult {
        result([
            "INFER ON",
            "PAR SET w 120mm",
            "PAR SET h 70mm",
            "PAR SET hole_d 12mm",
            "REC 0,0 D w h",
            "C 30,35 hole_d/2",
            "PAR SET w 180mm",
            "PAR SET hole_d 20mm"
        ], shows: "REC 0,0 D w h and a hole of hole_d/2 get dimensions linked to the parameters; changing w and hole_d resizes them")
    }

    /// Inference can be switched off, as a whole or kind by kind.
    func demoSwitches() -> Demo.DemoResult {
        result([
            "INFER ON",
            "INFER DIMENSIONS OFF",
            "REC 0,0 @120,80",
            "INFER D ON",
            "INFER ALIGNMENT OFF",
            "L 0,100 140,102",
            "INFER OFF",
            "REC 200,0 @50,50",
            "INFER",
            "INFER TOLERANCE 20"
        ], shows: "without dimensions the rectangle only keeps square sides; without alignment a nearly horizontal line stays as drawn; with inference off nothing is inferred; INFER alone shows the settings")
    }
}
