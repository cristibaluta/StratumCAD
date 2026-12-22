//
//  DemoDrawingParameters.swift
//  StratumCAD
//
//  Drawing parameter demos (step 9.4): PARAMETERS (PAR). The parameters belong to the drawing and are
//  saved in its file. Dimensions made with them (`DCON A #6 stock_w`) keep the expression, so changing a
//  parameter changes the dimensions that use it, directly or through other parameters, and the solver
//  moves the geometry, all in one undo step. Run `PAR LIST` in the commands field to see the values.
//

import Foundation
import StratumCAD

class DemoDrawingParameters: Demo {

    private func result(_ commands: [String], shows: String) -> Demo.DemoResult {
        Demo.DemoResult(commands: commands,
                        info: DemoInfo(shows: shows, commandCount: commands.count))
    }

    /// A plate with a pocket, sized by parameters; the pocket is worked out from the plate and its margin.
    func demoPlate() -> Demo.DemoResult {
        result([
            "PAR SET stock_w 120mm",
            "PAR SET stock_h 80mm",
            "PAR SET margin 10mm",
            "PAR SET pocket_w (stock_w - 2 * margin)",
            "PAR SET pocket_h (stock_h - 2 * margin)",
            "REC 0,0 100,70",                     // corners #2 to #5, lines #6 to #9
            "GC H #6",
            "GC V #7",
            "GC H #8",
            "GC V #9",
            "GC FIX #6.start",
            "DCON A #6 stock_w",
            "DCON A #7 stock_h",
            "REC 15,15 90,60",                    // corners #17 to #20, lines #21 to #24
            "GC H #21",
            "GC V #22",
            "GC H #23",
            "GC V #24",
            "DCON A #21 pocket_w",
            "DCON A #22 pocket_h",
            "DCON H #6.start #21.start margin",
            "DCON V #6.start #21.start margin",
            "PAR SET stock_w 160mm",
            "PAR SET margin 15mm"
        ], shows: "the plate and its pocket follow the parameters; widening the stock to 160 widens the pocket, and a margin of 15 shrinks the pocket and moves it in")
    }

    /// An arm whose length and angle are parameters.
    func demoArm() -> Demo.DemoResult {
        result([
            "PAR SET arm 60mm",
            "PAR SET tilt 30deg",
            "LINE 0,0 100,0",                     // #4
            "LINE 0,0 50,40",                     // #7
            "GC FIX #4",
            "GC C #4.start #7.start",
            "DCON A #7 arm",
            "DCON AN #4 #7 tilt",
            "PAR SET tilt 75deg",
            "PAR SET arm (arm * 1.5)"
        ], shows: "the angle and length of an arm come from tilt and arm; changing tilt to 75° swings the arm, and arm*1.5 is refused because arm would depend on itself")
    }

    /// Two equal holes spaced by a multiple of their diameter.
    func demoHoles() -> Demo.DemoResult {
        result([
            "PAR SET hole_d 10mm",
            "PAR SET pitch (hole_d * 4)",
            "CIRCLE 0,0 5",                       // center #2, circle #3
            "CIRCLE 30,2 5",                      // center #4, circle #5
            "GC FIX #2",
            "GC H #2 #4",
            "DCON D #3 hole_d",
            "DCON D #5 hole_d",
            "DCON H #2 #4 pitch",
            "PAR SET hole_d 16mm"
        ], shows: "two holes of diameter hole_d, pitch = 4 × hole_d apart; setting hole_d to 16 makes both holes bigger and the pitch 64")
    }

    /// Refused parameter commands: nothing changes, and the message says why.
    func demoBadInput() -> Demo.DemoResult {
        result([
            "PARAM g 5mm",
            "PAR SET a 10mm",
            "PAR SET b a*2",
            "LINE 0,0 100,0",                     // #4
            "DCON A #4 b",
            "PAR SET a b/2",
            "PAR SET c g*2",
            "DCON A #4 a+g",
            "PAR DELETE a",
            "PAR DELETE b",
            "PAR SET a -60mm",
            "PAR SET a 5deg",
            "PAR SET 2x 5mm",
            "PAR LIST"
        ], shows: "a circle of parameters, a global parameter in the drawing's parameters, deleting parameters that are in use, and values the dimension cannot take are refused; PAR LIST shows what is left")
    }
}
