//
//  DemoModifyConstraints.swift
//  StratumCAD
//
//  What the modify commands do to constraints (step 9.6). MOVE and ROTATE take the constraints inside the
//  selection along and refuse a change that a constraint blocks, naming it, unless the command ends with
//  RELEASE. SCALE scales dimension values. COPY, ARRAY and MIRROR copy the internal constraints, and MIRROR S
//  holds the image symmetric. TRIM and EXTEND hold new ends on the edge, OFFSET is linked by one distance,
//  and FILLET and CHAMFER add tangency and a driving size.
//

import Foundation
import StratumCAD

class DemoModifyConstraints: Demo {

    private func result(_ commands: [String], shows: String) -> Demo.DemoResult {
        Demo.DemoResult(commands: commands,
                        info: DemoInfo(shows: shows, commandCount: commands.count))
    }

    /// A fixed point blocks a move until RELEASE removes it.
    func demoMoveAndRelease() -> Demo.DemoResult {
        result([
            "L 0,0 100,0",                        // points #2 #3, line #4
            "GC H #4",                            // #5
            "DCON A #4 100",                      // #6
            "GC FIX #4.start",                    // #7
            "MOVE #4 0,0 @20,30",                 // refused: #7 holds the line
            "MOVE #4 0,0 @20,30 RELEASE"          // #7 goes, #5 and #6 stay
        ], shows: "MOVE keeps the horizontal and the length of #4; the fixed start blocks the move and is named, and RELEASE removes it")
    }

    /// A quarter turn makes horizontal vertical; another angle breaks it.
    func demoRotate() -> Demo.DemoResult {
        result([
            "L 0,0 100,0",                        // #4
            "GC H #4",                            // #5
            "DCON H #4 100",                      // #6
            "RO #4 0,0 90",                       // #5 vertical, #6 vertical distance
            "RO #4 0,0 30",                       // refused: #5 would not hold
            "RO #4 0,0 30 RELEASE"
        ], shows: "a quarter turn makes the horizontal constraint vertical and the horizontal distance vertical; a turn by 30° is refused until RELEASE removes the constraint it breaks")
    }

    /// Lengths scale with the objects; a length that follows a parameter needs RELEASE.
    func demoScale() -> Demo.DemoResult {
        result([
            "PAR SET w 50mm",
            "L 0,0 100,0",                        // #4
            "DCON A #4 100",                      // #5
            "SC #4 0,0 2",                        // #5 becomes 200
            "L 0,20 50,20",                       // points #6 #7, line #8
            "DCON A #8 w",                        // #9, follows w
            "SC #8 0,20 3",                       // refused: #9 would lose w
            "SC #8 0,20 3 RELEASE"                // #9 becomes 150
        ], shows: "SCALE scales the length dimension with the line; one that follows the parameter w would become a number, so it needs RELEASE")
    }

    /// Copies keep the constraints of what they copy.
    func demoCopies() -> Demo.DemoResult {
        result([
            "L 10,0 50,0",                        // #4
            "GC H #4",                            // #5
            "DCON A #4 40",                       // #6
            "GC FIX #4.start",                    // #7
            "CO #4 0,0 @0,-30",                   // H and length copied, FIX not
            "AR #4 POLAR 0,0 4"                   // horizontal copies turn vertical
        ], shows: "COPY copies the horizontal and the length but not FIX; a polar array of 4 makes the copies at a quarter turn vertical")
    }

    /// A symmetric mirror image follows its original.
    func demoMirrorSymmetric() -> Demo.DemoResult {
        result([
            "L 0,-50 0,50",                       // the axis, #4
            "L 10,0 40,20",                       // points #5 #6, line #7
            "MI #7 #4.start #4.end S",            // image #10, symmetric #11 #12
            "GC FIX #4",
            "MOVE #7 0,0 @5,10"
        ], shows: "MIRROR S holds each point of the image symmetric to its original about the axis, so moving the original moves the image the mirrored way")
    }

    /// New ends stay on the edge.
    func demoTrimAndExtend() -> Demo.DemoResult {
        result([
            "L 0,0 100,0",                        // #4
            "L 50,-10 50,10",                     // the edge, #7
            "DCON A #4 100",                      // #8
            "TR #7 #4 80,0",                      // #8 goes; new end #9, held on #7 by #10
            "L 0,30 40,30",                       // #13
            "L 70,20 70,40",                      // the edge, #16
            "EX #16 #13 35,30",                   // the new end is held on #16
            "MOVE #16 0,0 @15,0"                  // the end follows the edge
        ], shows: "TRIM removes the length it cut and holds the new end on the edge; EXTEND holds the new end on its edge, so moving the edge stretches the line")
    }

    /// Fillet, chamfer and offset get a size to edit.
    func demoCornersAndOffset() -> Demo.DemoResult {
        result([
            "L 0,0 100,0",                        // #4
            "L 0,0 0,100",                        // #7
            "GC FIX #4.end",                      // #8
            "GC FIX #7.end",                      // #9
            "GC H #4",                            // #10
            "GC V #7",                            // #11
            "F 10 #4 50,0 #7 0,50",               // arc #15, tangents #16 #17, radius #18
            "DCON EDIT #18 25",
            "L 150,0 250,0",                      // #21
            "L 150,0 150,100",                    // #24
            "CHA 10 #21 200,0 #24 150,50",        // chamfer #27, size #28
            "L 0,150 100,150",                    // #31
            "GC FIX #31",                         // #32
            "O 10 #31 50,160",                    // copy #35, parallel #36, distance #37
            "DCON EDIT #37 30"
        ], shows: "FILLET adds tangency and a driving radius (edited to 25), CHAMFER a driving size, OFFSET a parallel copy with one distance (edited to 30)")
    }
}
