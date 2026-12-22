//
//  DemoDragging.swift
//  StratumCAD
//
//  Dragging with live solving (step 9.7). `DRAG #4.end x,y` pulls a point toward a place and the solver moves
//  what the constraints tie to it as little as it can; `DRAG #4 base second` pulls a whole object. While the
//  mouse moves, the app previews the same text with the cursor, which is the live solve (the Drag tool of the
//  title bar does that). Each demo ends with a DRAG, so the result shows where things went.
//

import Foundation
import StratumCAD

class DemoDragging: Demo {

    private func result(_ commands: [String], shows: String) -> Demo.DemoResult {
        Demo.DemoResult(commands: commands,
                        info: DemoInfo(shows: shows, commandCount: commands.count))
    }

    /// Without constraints a dragged point goes where it is pulled, with the objects that share it.
    func demoSharedPoint() -> Demo.DemoResult {
        result([
            "L 0,0 100,0 100,60",                 // points #2 #3 #4, lines #5 #6
            "DRAG #3 130,25"                      // the corner, with both lines
        ], shows: "a dragged corner takes both lines that share it")
    }

    /// A fully sized shape only moves.
    func demoSizedRectangle() -> Demo.DemoResult {
        result([
            "INFER ON",
            "INFER ORIGIN OFF",
            "REC 20,20 @120,80",                  // corners #2 to #5, lines #6 to #9, sides and sizes #10 to #15
            "DRAG #4 200,150"                     // the far corner
        ], shows: "a rectangle with its sizes moves whole when a corner is dragged")
    }

    /// Without sizes the same rectangle stretches, keeping its sides level and upright.
    func demoStretch() -> Demo.DemoResult {
        result([
            "INFER ON",
            "INFER DIMENSIONS OFF",
            "REC 0,0 @120,80",                    // the corner at 0,0 is fixed
            "DRAG #4 180,130"
        ], shows: "with a fixed corner and no sizes, dragging the far corner stretches the rectangle; its sides stay level and upright")
    }

    /// A point that cannot get there stops at the nearest place it may be.
    func demoOutOfReach() -> Demo.DemoResult {
        result([
            "L 0,0 100,0",                        // #4
            "GC FIX #4.start",                    // #5
            "DCON A #4 100",                      // #6
            "DRAG #4.end 150,150"                 // stops on the circle of radius 100, at 45 degrees
        ], shows: "the end of a fixed line of length 100 is pulled to 150,150 and stops on its circle, at 70.71,70.71")
    }

    /// A four-bar linkage: the ground is fixed and the bars keep their lengths.
    func demoLinkage() -> Demo.DemoResult {
        result([
            "L 0,0 30,50 120,60 140,0",           // points #2 to #5, bars #6 #7 #8
            "GC FIX #2",                          // #9
            "GC FIX #5",                          // #10
            "DCON A #6",                          // #11, the lengths as drawn
            "DCON A #7",                          // #12
            "DCON A #8",                          // #13
            "DRAG #3 -10,55"                      // the crank turns as far as the bars let it
        ], shows: "dragging the crank of a four-bar linkage turns it as far toward the cursor as the bars allow; the coupler and rocker follow with their lengths kept")
    }

    /// A whole object, with what is joined to it.
    func demoObject() -> Demo.DemoResult {
        result([
            "L 0,0 100,0",                        // #4
            "L 100,0 100,50",                     // #7
            "GC H #4",                            // #8
            "GC C #4.end #7.start",               // #9
            "GC FIX #7.end",                      // #10
            "DRAG #4 50,0 @0,20"                  // the line, level, 20 up; #7 gets shorter to stay joined
        ], shows: "DRAG of a whole line keeps it level; the line joined to it gets shorter to stay joined, since its far end is fixed")
    }
}
