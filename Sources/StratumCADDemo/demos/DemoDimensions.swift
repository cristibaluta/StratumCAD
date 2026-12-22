//
//  DemoDimensions.swift
//  StratumCAD
//
//  Dimensional constraint demos (step 9.3): DIMCONSTRAINT (DCON). A driving dimension sets a size and the
//  solver moves the geometry to match it; DCON EDIT gives it a new value and the geometry follows. A driven
//  dimension only reports the size. Dimensions are not drawn yet; their effect is, and the command list
//  shows the values.
//

import Foundation
import StratumCAD

class DemoDimensions: Demo {

    private func result(_ commands: [String], shows: String) -> Demo.DemoResult {
        Demo.DemoResult(commands: commands,
                        info: DemoInfo(shows: shows, commandCount: commands.count))
    }

    /// A loose rectangle sized by two dimensions, then resized by editing them.
    func demoPlate() -> Demo.DemoResult {
        result([
            "REC 0,0 100,40",                     // corners #2 to #5, lines #6 (bottom) to #9 (left)
            "GC H #6",                            // #10
            "GC V #7",                            // #11
            "GC H #8",                            // #12
            "GC V #9",                            // #13
            "GC FIX #6.start",                    // #14
            "DCON ALIGNED #6 120",                // #15
            "DCON A #7 60",                       // #16
            "DCON EDIT #15 150",
            "DCON EDIT #16 45"
        ], shows: "a rectangle held square and fixed at one corner gets a width of 120 and a height of 60; editing the dimensions to 150 and 45 moves the sides")
    }

    /// The angle between two lines that share a corner.
    func demoAngle() -> Demo.DemoResult {
        result([
            "LINE 0,0 100,0",                     // #4
            "LINE 0,0 60,50",                     // #7
            "GC C #4.start #7.start",             // #8
            "GC FIX #4",                          // #9
            "DCON ANGULAR #4 #7 30",              // #10
            "DCON A #7 80",                       // #11
            "DCON EDIT #10 60"
        ], shows: "ANGULAR turns the second line to 30° from the fixed first one and ALIGNED sets its length; editing the angle to 60° swings it round")
    }

    /// Circle sizes and the distance between their centers.
    func demoCircles() -> Demo.DemoResult {
        result([
            "CIRCLE 0,0 10",                      // center #2, circle #3
            "CIRCLE 60,5 15",                     // center #4, circle #5
            "DCON RADIUS #3 20",                  // #6
            "DCON DIAMETER #5 50",                // #7
            "GC FIX #2",                          // #8
            "GC H #2 #4",                         // #9
            "DCON H #2 #4 80",                    // #10
            "DCON EDIT #6 12",
            "DCON EDIT #10 100"
        ], shows: "RADIUS and DIAMETER size two circles and a HORIZONTAL distance spaces their centers; editing the radius and the spacing moves them")
    }

    /// A driven dimension follows the geometry and never moves it.
    func demoDriven() -> Demo.DemoResult {
        result([
            "LINE 0,0 100,0",                     // #4
            "GC FIX #4.start",                    // #5
            "GC H #4",                            // #6
            "DCON A #4 DRIVEN AT 50,10",          // #7
            "DCON H #4 70",                       // #8
            "DCON EDIT #8 140",
            "DCON EDIT #8 DRIVEN",
            "DCON EDIT #7 90 DRIVING"
        ], shows: "a DRIVEN length reports 100, then 70 and 140 as a driving dimension changes the line; then the two swap roles and the aligned one drives the length to 90")
    }

    /// Values given with units, parameters and expressions.
    func demoValues() -> Demo.DemoResult {
        result([
            "PARAM w 120mm",
            "REC 0,0 100,40",                     // corners #2 to #5, lines #6 to #9
            "GC H #6",
            "GC V #7",
            "GC H #8",
            "GC V #9",
            "GC FIX #6.start",
            "DCON A #6 w",                        // #15
            "DCON A #7 w/3",                      // #16
            "DCON EDIT #15 6in"
        ], shows: "the width comes from the parameter w, the height from the expression w/3 (40), then the width is edited to 6 inches (152.4 mm)")
    }

    /// Refused dimensions: nothing changes, and the message says why.
    func demoBadInput() -> Demo.DemoResult {
        result([
            "LINE 0,0 100,0",                     // #4
            "CIRCLE 0,40 10",                     // center #5, circle #6
            "DCON A #4 100",                      // #7
            "DCON R #6 10",                       // #8
            "DCON A #4",                          // refused: repeats #7
            "DCON D #6 30",                       // refused: conflicts with #8
            "DCON R #4 5",
            "DCON AN #4 #6 30",
            "DCON A #4 0",
            "DCON A #4 50 DRIVEN",
            "DCON EDIT #4 50",
            "DCON EDIT #7 DRIVEN",
            "DCON EDIT #7 60"
        ], shows: "a dimension that repeats or conflicts with another is refused, naming it; wrong references, a zero length, a value with DRIVEN and editing a line are refused; a driven dimension takes no value")
    }
}
