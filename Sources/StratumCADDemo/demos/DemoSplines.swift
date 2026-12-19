//
//  DemoSplines.swift
//  StratumCAD
//
//  SPLINE demos. Each one is a list of complete commands, exactly what an app would send to
//  `CADSession.execute`. A spline is one entity that lists its fit points; the new fit points of a
//  command get the next IDs in the order they were typed, then the spline (layer 0 is #1). That is why
//  a later command can refer to `#6.mid` and the like.
//

import Foundation
import StratumCAD

class DemoSplines: Demo {

    private func result(_ commands: [String], shows: String) -> Demo.DemoResult {
        Demo.DemoResult(commands: commands, info: DemoInfo(shows: shows, commandCount: commands.count))
    }

    /// The curve passes through every fit point. POINT marks them (as separate point objects).
    func demoOpen() -> Demo.DemoResult {
        result([
            "POINT 0,0 20,30 50,10 80,40 110,0",
            "SPLINE 0,0 20,30 50,10 80,40 110,0"
        ], shows: "an open spline through five fit points (marked): the curve passes through each one")
    }

    /// Close makes the last point join back to the first, with no corner there.
    func demoClosed() -> Demo.DemoResult {
        result([
            "POINT 0,40 35,25 40,-15 0,-30 -40,-10 -35,25",
            "SPL 0,40 35,25 40,-15 0,-30 -40,-10 -35,25 C"
        ], shows: "a closed spline: Close joins the last point to the first and the curve stays smooth there")
    }

    /// Two points give a straight line, three a single bend.
    func demoFewPoints() -> Demo.DemoResult {
        result([
            "SPL 0,40 60,40",
            "SPL 0,20 30,40 60,20",
            "SPL 0,0 30,20 60,0 C"
        ], shows: "two points make a straight spline; three points make one bend; three points closed make a rounded triangle")
    }

    /// Relative points are measured from the point before them.
    func demoRelativeAndPolar() -> Demo.DemoResult {
        result([
            "SPL 0,0 @25,25 @25,-25 @25,25 @25,-25",
            "SPL 0,-40 @30<30 @30<-30 @30<30 @30<-30"
        ], shows: "@x,y and @distance<angle: each point is measured from the one before it")
    }

    /// The spacing of the points does not make the curve loop or overshoot.
    func demoUnevenSpacing() -> Demo.DemoResult {
        result([
            "POINT 0,0 3,2 6,0 9,2 12,0 70,25 130,0",
            "SPLINE 0,0 3,2 6,0 9,2 12,0 70,25 130,0"
        ], shows: "points that are close together and then far apart: the curve stays tight on the left and does not loop")
    }

    /// A zigzag of the same points with the spline and with straight lines, to compare.
    func demoComparedWithLines() -> Demo.DemoResult {
        result([
            "LINE 0,0 25,30 50,0 75,30 100,0",
            "SPLINE 0,-10 25,-40 50,-10 75,-40 100,-10"
        ], shows: "the same zigzag as a LINE (top) and as a SPLINE (bottom)")
    }

    /// Eight petals: sixteen fit points, alternately far from and near the center.
    func demoFlower() -> Demo.DemoResult {
        var text = "SPLINE"
        for k in 0..<16 {
            let angle = Double(k) * Double.pi / 8
            let radius = k % 2 == 0 ? 40.0 : 18.0
            let point = SIMD2(radius * cos(angle), radius * sin(angle))
            text += " " + Demo.format(point)
        }
        text += " C"
        return result([text], shows: "one closed spline through sixteen fit points, alternately at radius 40 and 18")
    }

    /// The first point is the end of a line, so the two share it; a line then starts on the spline's end.
    func demoSharedPoints() -> Demo.DemoResult {
        result([
            "LINE 0,0 40,0",
            "SPLINE #4.end @25,25 @25,-25 @25,25",
            "LINE #8.end @30,0"
        ], shows: "#4.end and #8.end are references: the spline shares the line's end point, and the next line shares the spline's")
    }

    /// Circles make points #2 and #4 and circles #3 and #5, so the spline is hooked to both centers.
    func demoCircleCenters() -> Demo.DemoResult {
        result([
            "CIRCLE 0,0 8",
            "CIRCLE 90,0 8",
            "SPLINE #3.center 25,30 65,-30 #5.center"
        ], shows: "a spline from the center of one circle to the center of another, sharing both center points")
    }

    /// A spline has start, mid and end references. Mid is halfway along the parameter, not along the length.
    func demoReferences() -> Demo.DemoResult {
        result([
            "SPLINE 0,0 30,40 60,-20 90,20",
            "POINT #6.start #6.mid #6.end"
        ], shows: "#6.start, #6.mid and #6.end on the spline, marked with points")
    }

    func demoInches() -> Demo.DemoResult {
        result([
            "SPLINE 0,0 1in,1in 2in,0 3in,1in 4in,0"
        ], shows: "inch input: the fit points are in inches")
    }

    /// Each spline is one command, so one U removes the spline with all of its fit points.
    func demoUndoRedo() -> Demo.DemoResult {
        result([
            "SPLINE 0,0 20,30 50,10 80,40",
            "SPLINE 0,-20 30,-40 60,-20 C",
            "CIRCLE 100,0 15",
            "U",
            "U",
            "REDO"
        ], shows: "U removes a whole spline; REDO brings it back")
    }

    /// The failed commands change nothing. The message points at the faulty token.
    func demoBadInput() -> Demo.DemoResult {
        result([
            "SPLINE 0,0 20,30 50,10",
            "SPLINE",
            "SPLINE 0,0",
            "SPLINE 0,0 0,0",
            "SPLINE 0,0 20,20 20,20",
            "SPLINE 0,0 20,20 C",
            "SPLINE 0,0 20,20 40,0 0,0 C",
            "SPLINE @10,10 20,20",
            "SPLINE 0,0 20,20 X",
            "SPLINE #99.end 20,20",
            "SPLINE 0,0 20,20 C 5"
        ], shows: "a bad command is refused with a message and leaves the document unchanged")
    }
}
