//
//  DemoReferences.swift
//  StratumCAD
//
//  Reference demos (step 6.5). A click becomes command text: a click near a snap is `#12.end`, `#12.mid` or
//  `#12.center`, a click on an object is `#12`, and a snap that names nothing (an intersection) or a free
//  click is a pair of coordinates. The first demo draws its shapes with ordinary commands and lists clicks:
//  after the commands have run, the workspace asks `session.pointReference(at:)` or
//  `session.objectReference(at:)` for each, puts the answer into a command and previews it (new geometry in
//  orange, objects the command would erase in red) without running it. The other demos run ERASE, which
//  takes references, as an ordinary transcript. IDs are fixed by the order of the commands: layer 0 is #1,
//  so the first LINE makes the points #2 and #3 and the line #4. The Snap and Pick tools in the canvas panel
//  show the same text live ("Command text").
//

import Foundation
import StratumCAD

class DemoReferences: Demo {

    private func result(_ commands: [String], clicks: [Demo.ClickProbe] = [], shows: String) -> Demo.DemoResult {
        Demo.DemoResult(commands: commands,
                        info: DemoInfo(shows: shows, commandCount: commands.count),
                        clicks: clicks)
    }

    /// Eight clicks, each turned into command text and used in a command that is previewed.
    func demoClicks() -> Demo.DemoResult {
        result([
            "LINE 0,0 @60,0",
            "CIRCLE 100,20 15",
            "ARC C 30,40 15 0 180",
            "LINE 70,50 110,-10"
        ], clicks: [
            Demo.ClickProbe(name: "near a line end", point: SIMD2(0.5, 0.6), command: "LINE {} @30<45"),
            Demo.ClickProbe(name: "near a line middle", point: SIMD2(30.4, 0.7), command: "CIRCLE {} 8"),
            Demo.ClickProbe(name: "near a circle center", point: SIMD2(100.6, 20.5), command: "LINE {} @-40,30"),
            Demo.ClickProbe(name: "near an arc end", point: SIMD2(45.4, 40.5), command: "LINE {} @20,0"),
            Demo.ClickProbe(name: "where a line crosses the circle", point: SIMD2(100.4, 5.4), command: "POINT {}"),
            Demo.ClickProbe(name: "empty space", point: SIMD2(140, 60), command: "LINE {} @20,0"),
            Demo.ClickProbe(name: "on the circle: an object", point: SIMD2(100, 35.8), command: "ERASE {}",
                            target: .object, aperture: CAD.defaultPickAperture),
            Demo.ClickProbe(name: "on the line: an object", point: SIMD2(15, 0.6), command: "ERASE {}",
                            target: .object, aperture: CAD.defaultPickAperture)
        ], shows: "a click becomes #12.end, #12.mid, #12.center or #12 and goes into a command that shares the point; an intersection and empty space become coordinates; ERASE previews the object it would remove in red")
    }

    /// ERASE with references. Erasing one of two lines that meet leaves the shared corner on the other line.
    func demoErase() -> Demo.DemoResult {
        result([
            "LINE 0,0 60,0",             // #4
            "LINE #4.end @0,40",         // #6, shares the point #3 with #4
            "CIRCLE 100,20 15",          // #8
            "PL 120,0 @40,0 @0,30",      // segments #12 and #13, path #14
            "ERASE #4 #8",
            "ERASE #12"
        ], shows: "ERASE #4 #8 removes a line and a circle: the circle's center goes, the line's far end goes, and the corner #3 stays because line #6 still uses it. ERASE #12 names one segment of a polyline and removes the whole polyline")
    }

    /// A rectangle is four separate lines; a slot is one path.
    func demoEraseSegment() -> Demo.DemoResult {
        result([
            "REC 0,0 40,30",             // corners #2 to #5, lines #6 to #9
            "SLOT C 70,15 110,15 12",    // corners #10 to #13, centers #14 and #15, segments #16 to #19, path #20
            "ERASE #6",
            "ERASE #17"
        ], shows: "ERASE #6 removes one side of the rectangle, which has no path record, and keeps its corners; ERASE #17 names one segment of the slot and removes the whole slot")
    }

    /// One undo step per ERASE. Undo brings back the objects, their points and their path.
    func demoUndoRedo() -> Demo.DemoResult {
        result([
            "LINE 0,0 60,0",
            "LINE #4.end @0,40",
            "CIRCLE 100,20 15",
            "PL 120,0 @40,0 @0,30",
            "ERASE #4 #8",
            "ERASE #13",
            "U",
            "U",
            "REDO"
        ], shows: "each ERASE is one undo step: the two U bring everything back (points, polyline and all), REDO erases the line and the circle again")
    }

    /// The failed commands change nothing. The message points at the faulty token.
    func demoBadReferences() -> Demo.DemoResult {
        result([
            "LINE 0,0 60,0",
            "ERASE",
            "ERASE #99",
            "ERASE #4.end",
            "ERASE #2",
            "ERASE #1",
            "ERASE 10,20",
            "ERASE #4 #99",
            "POINT #4.center",
            "POINT #4.top",
            "POINT #",
            "LINE #4.mid #4.end",
            "ERASE #4 #4"
        ], shows: "a bad reference is refused with a message that points at it; nothing is erased when one of the references is wrong; naming an object twice erases it once")
    }

    /// Points that other objects use stay; a point goes with the last object that uses it.
    func demoSharedPoints() -> Demo.DemoResult {
        result([
            "LINE 0,0 60,0",             // points #2 and #3, line #4
            "CIRCLE #4.end 15",          // circle #5, centered on the point #3
            "SPLINE #4.start 20,30 40,20", // fit points #2, #6, #7, spline #8
            "POINT #4.end",              // point object #9 on #3
            "ERASE #4",
            "ERASE #5",
            "ERASE #9",
            "ERASE #8"
        ], shows: "ERASE #4 keeps both ends (the spline uses #2, the circle and the point object use #3); ERASE #5 keeps #3 for the point object; ERASE #9 frees #3; ERASE #8 takes the spline and its fit points: the document ends with no points")
    }

    /// The same drawing, with the erases undone: every object and every shared point is back.
    func demoSharedPointsUndo() -> Demo.DemoResult {
        result([
            "LINE 0,0 60,0",
            "CIRCLE #4.end 15",
            "SPLINE #4.start 20,30 40,20",
            "POINT #4.end",
            "ERASE #4 #5 #8 #9",
            "U",
            "REDO",
            "U"
        ], shows: "one ERASE takes all four objects and every point; U brings back the objects and their points, REDO erases them again, the last U restores the drawing")
    }
}
