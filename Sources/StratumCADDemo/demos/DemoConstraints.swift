//
//  DemoConstraints.swift
//  StratumCAD
//
//  Geometric constraint demos (step 9.2): GEOMCONSTRAINT (GC). Each demo sketches loosely, then adds
//  constraints; after every command the solver moves the geometry as little as it can to satisfy them.
//  Constraints are not drawn yet; their effect is. Refused constraints (conflicting or redundant) are listed
//  in the command list with the constraints they clash with.
//

import Foundation
import StratumCAD

class DemoConstraints: Demo {

    private func result(_ commands: [String], shows: String) -> Demo.DemoResult {
        Demo.DemoResult(commands: commands,
                        info: DemoInfo(shows: shows, commandCount: commands.count))
    }

    /// A loose quadrilateral becomes a rectangle.
    func demoHorizontalVertical() -> Demo.DemoResult {
        result([
            "LINE 0,0 82,6 85,58 -3,50 C",        // points #2 to #5, lines #6 to #9
            "GC HORIZONTAL #6",
            "GC VERTICAL #7",
            "GC H #8",
            "GC V #9"
        ], shows: "HORIZONTAL and VERTICAL on the four sides of a loose quadrilateral: the corners move as little as they can and it becomes a rectangle")
    }

    /// Parallel, perpendicular and collinear lines.
    func demoParallelPerpendicular() -> Demo.DemoResult {
        result([
            "LINE 0,0 100,10",                    // #4
            "LINE 0,30 90,50",                    // #7
            "LINE 50,60 70,120",                  // #10
            "LINE 110,15 160,30",                 // #13
            "GC FIX #4",
            "GC PARALLEL #4 #7",
            "GC PERPENDICULAR #4 #10",
            "GC COLLINEAR #4 #13"
        ], shows: "with the first line fixed: the second becomes parallel to it, the third perpendicular, and the fourth lies on the same infinite line")
    }

    /// Circles tangent to a line and to each other.
    func demoTangent() -> Demo.DemoResult {
        result([
            "LINE -60,0 60,0",                    // #4
            "CIRCLE -30,18 12",                   // center #5, circle #6
            "CIRCLE 25,25 15",                    // center #7, circle #8
            "GC FIX #4",
            "GC TANGENT #4 #6",
            "GC T #4 #8",
            "GC T #6 #8"
        ], shows: "TANGENT between a fixed line and two circles, then between the circles: they sit on the line and touch each other")
    }

    /// Ends joined, a point on a circle, and circles sharing a center.
    func demoCoincidentConcentric() -> Demo.DemoResult {
        result([
            "LINE 0,0 50,0",                      // #4
            "LINE 54,5 90,30",                    // #7
            "CIRCLE 0,60 20",                     // center #8, circle #9
            "CIRCLE 6,55 8",                      // center #10, circle #11
            "GC COINCIDENT #4.end #7.start",
            "GC C #7.end #9",
            "GC CONCENTRIC #9 #11"
        ], shows: "COINCIDENT joins two line ends and puts the end of the second line on the big circle; CONCENTRIC gives the small circle the same center")
    }

    /// Two holes symmetric about a vertical axis and equal in size; a third on the middle of a line.
    func demoSymmetricEqualMidpoint() -> Demo.DemoResult {
        result([
            "LINE 0,-50 0,50",                    // axis #4
            "CIRCLE -30,10 8",                    // center #5, circle #6
            "CIRCLE 28,14 12",                    // center #7, circle #8
            "LINE -40,-30 45,-38",                // #11
            "CIRCLE 10,-20 4",                    // center #12, circle #13
            "GC V #4",
            "GC SYMMETRIC #6.center #8.center #4",
            "GC EQUAL #6 #8",
            "GC MIDPOINT #13.center #11"
        ], shows: "SYMMETRIC places two centers as mirror images about the axis, EQUAL gives the circles one radius, MIDPOINT puts the small circle's center on the middle of the line")
    }

    /// A fixed corner stays put when the shape is moved.
    func demoFix() -> Demo.DemoResult {
        result([
            "LINE 0,0 80,0",                      // #4
            "LINE #4.end 80,50",                  // point #5, line #6
            "GC FIX #4.start",
            "GC H #4",
            "GC V #6",
            "MOVE #4 #6 0,0 @30,20"
        ], shows: "FIX holds the first point: MOVE moves the rest, the fixed corner stays at 0,0 and the constraints keep the shape square")
    }

    /// Conflicting and redundant constraints are refused, naming the constraints concerned.
    func demoConflicts() -> Demo.DemoResult {
        result([
            "LINE 0,0 100,10",                    // #4
            "LINE 0,30 90,50",                    // #7
            "GC H #4",                            // #8
            "GC PA #4 #7",                        // #9
            "GC H #7",                            // refused: #8 and #9 already make it horizontal
            "GC P #4 #7",                         // refused: conflicts with #9
            "GC V #4",                            // refused: conflicts with #8
            "GC PA #4 #4",
            "GC H #4.mid #7.end",
            "GC T #4 #7"
        ], shows: "a redundant HORIZONTAL, then a PERPENDICULAR and a VERTICAL that conflict, are refused and nothing moves; the messages name the constraints; then bad references")
    }
}
