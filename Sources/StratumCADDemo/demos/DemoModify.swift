//
//  DemoModify.swift
//  StratumCAD
//
//  Modify demos (step 7.1): MOVE and COPY. The transcripts fix the IDs by the order of the commands: layer 0
//  is #1, so a RECTANG makes the corners #2 to #5 and the lines #6 to #9, and the next object starts at #10.
//  The last demo asks the library what clicks mean (step 6.5) and previews the commands that use them: the
//  moved or copied geometry in orange, drawn over the original, which the preview does not touch.
//

import Foundation
import StratumCAD

class DemoModify: Demo {

    private func result(_ commands: [String], clicks: [Demo.ClickProbe] = [], shows: String) -> Demo.DemoResult {
        Demo.DemoResult(commands: commands,
                        info: DemoInfo(shows: shows, commandCount: commands.count),
                        clicks: clicks)
    }

    /// A circle, then a whole rectangle. The rectangle's lines share their corners, so they move together.
    func demoMove() -> Demo.DemoResult {
        result([
            "REC 0,0 40,30",                  // corners #2 to #5, lines #6 to #9
            "CIRCLE 60,15 10",                // center #10, circle #11
            "MOVE #11 60,15 @0,40",           // the circle, from its center, up 40
            "MOVE #6 #7 #8 #9 0,0 @-30,-50"   // the four lines, 30 left and 50 down
        ], shows: "MOVE takes the objects, a base point and a second point; the four lines of the rectangle move together and keep their shared corners; @-30,-50 is measured from the base point")
    }

    /// A path moves whole when one of its segments is named.
    func demoMovePath() -> Demo.DemoResult {
        result([
            "PL 0,0 @40,0 @0,30",             // points #2 to #4, segments #5 and #6, path #7
            "SLOT C 20,-30 70,-30 8",         // a slot below it
            "MOVE #5 0,0 @60,40"              // one segment named: the whole polyline moves
        ], shows: "naming one segment of a polyline moves the whole polyline, with its path record; the slot stays")
    }

    /// Points that something else uses are copied, so the moved objects come away without stretching the rest.
    func demoMoveShared() -> Demo.DemoResult {
        result([
            "LINE 0,0 60,0",                  // points #2 and #3, line #4
            "LINE #4.end @0,40",              // new point #5, line #6 (shares #3 with #4)
            "LINE #6.end @-60,0",             // new point #7, line #8 (shares #5 with #6)
            "MOVE #6 0,0 @30,10"              // both ends of #6 are used by other lines
        ], shows: "line #6 shares both its ends with the other two lines; MOVE gives it copies of those points instead of dragging the other lines, so it comes away and the other two stay as they were")
    }

    /// Undo restores the points and the shared corners.
    func demoMoveUndo() -> Demo.DemoResult {
        result([
            "LINE 0,0 60,0",
            "LINE #4.end @0,40",
            "LINE #6.end @-60,0",
            "MOVE #6 0,0 @30,10",
            "MOVE #4 #8 0,0 @0,-20",
            "U",
            "U",
            "REDO"
        ], shows: "each MOVE is one undo step; the two U bring the three lines back to where they were, joined again, and REDO moves #6 again")
    }

    /// One copy, several copies, and a path.
    func demoCopy() -> Demo.DemoResult {
        result([
            "REC 0,0 40,30",                  // corners #2 to #5, lines #6 to #9
            "CIRCLE 20,15 8",                 // center #10, circle #11
            "PL 0,-40 @30,0 @0,-20",          // points #12 to #14, segments #15 and #16, path #17
            "COPY #6 #7 #8 #9 #11 0,0 @60,0 @120,0",
            "COPY #15 0,0 @0,-60"
        ], shows: "COPY #6 #7 #8 #9 #11 0,0 @60,0 @120,0 makes two copies of the rectangle and the circle, 60 and 120 to the right: both second points are measured from the base point; naming one segment of the polyline copies the whole polyline, path record included")
    }

    /// The copies have points of their own, even where the original shares points with an object that is not copied.
    func demoCopyShared() -> Demo.DemoResult {
        result([
            "LINE 0,0 60,0",                  // points #2 and #3, line #4
            "LINE #4.end @0,40",              // new point #5, line #6 (shares #3 with #4)
            "COPY #6 0,0 @40,0",              // a copy of #6 alone: its own two points
            "MOVE #4 0,0 @0,-10"              // #4 moves; #6 and the copy are not joined to it any more
        ], shows: "the copy of line #6 has points of its own and is not joined to line #4 at the corner; moving #4 afterwards leaves #6 and the copy where they are, because #4's end was copied, not shared")
    }

    /// Three clicks, each turned into text by the library and used in a command that is previewed.
    func demoClickToModify() -> Demo.DemoResult {
        result([
            "REC 0,0 40,30",
            "CIRCLE 60,15 10"
        ], clicks: [
            Demo.ClickProbe(name: "click the circle, move it", point: SIMD2(60, 25.2), command: "MOVE {} 60,15 @0,40",
                            target: .object, aperture: CAD.defaultPickAperture),
            Demo.ClickProbe(name: "click a side, copy it", point: SIMD2(20, 0.5), command: "COPY {} 0,0 @0,-50",
                            target: .object, aperture: CAD.defaultPickAperture),
            Demo.ClickProbe(name: "snap to the center, move from there", point: SIMD2(60.5, 15.4),
                            command: "MOVE #11 {} @-80,0")
        ], shows: "the object click becomes #11, the snap becomes #11.center; each goes into a MOVE or COPY that is previewed, not run")
    }
}
