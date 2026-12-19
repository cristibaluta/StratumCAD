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

    // MARK: - Step 7.2: ROTATE, SCALE, MIRROR

    /// The rectangle turns as one piece, because its lines share their corners; the circle goes round the origin.
    func demoRotate() -> Demo.DemoResult {
        result([
            "REC 0,0 40,30",                  // corners #2 to #5, lines #6 to #9
            "CIRCLE 60,15 10",                // center #10, circle #11
            "ROTATE #6 #7 #8 #9 0,0 30",      // the four lines, 30 degrees counter-clockwise about the origin
            "ROTATE #11 0,0 90"               // the circle's center goes from 60,15 to -15,60
        ], shows: "ROTATE takes the objects, a base point and an angle in degrees, positive counter-clockwise; the four lines turn together and keep their shared corners; a circle turned about a point away from its center moves around it")
    }

    /// A path turns whole when one of its segments is named; a base point can be a point of an object.
    func demoRotatePath() -> Demo.DemoResult {
        result([
            "PL 0,0 @40,0 @0,30",             // points #2 to #4, segments #5 and #6, path #7
            "LINE 50,0 90,0",                 // points #8 and #9, line #10
            "ROTATE #5 0,0 45",               // one segment named: the whole polyline turns
            "ROTATE #10 #10.start -90"        // the line turns clockwise about its own start point
        ], shows: "naming one segment of a polyline turns the whole polyline, with its path record; #10.start as the base point keeps the start of the line where it is while its end swings round")
    }

    /// Points that something else uses are copied, so the turned line comes away without stretching the rest.
    func demoRotateShared() -> Demo.DemoResult {
        result([
            "LINE 0,0 60,0",                  // points #2 and #3, line #4
            "LINE #4.end @0,40",              // new point #5, line #6 (shares #3 with #4)
            "LINE #6.end @-60,0",             // new point #7, line #8 (shares #5 with #6)
            "ROTATE #6 #4.end 30"             // about the corner that #6 shares with #4
        ], shows: "line #6 shares both its ends with the other two lines; ROTATE gives it copies of those points instead of dragging the other lines, so it turns away from the corner and the other two stay as they were")
    }

    /// Distances from the base point change; the base point itself stays. A circle changes its radius.
    func demoScale() -> Demo.DemoResult {
        result([
            "REC 0,0 40,30",                  // corners #2 to #5, lines #6 to #9
            "CIRCLE 80,15 10",                // center #10, circle #11
            "SCALE #6 #7 #8 #9 0,0 1.5",      // the rectangle grows from its corner at the origin
            "SCALE #11 #11.center 0.5"        // the circle shrinks around its own center
        ], shows: "SCALE takes the objects, a base point that stays where it is, and a factor above zero; the rectangle becomes 60 by 45 from the origin; the circle's radius goes from 10 to 5 around its center, which does not move")
    }

    /// A path and a circle, doubled from different base points.
    func demoScalePath() -> Demo.DemoResult {
        result([
            "PL 0,0 @40,0 @0,30",             // points #2 to #4, segments #5 and #6, path #7
            "CIRCLE 110,30 10",               // center #8, circle #9
            "SCALE #5 0,0 2",                 // the polyline doubles from its start
            "SCALE #9 #9.center 2"            // the circle doubles around its center
        ], shows: "naming one segment scales the whole polyline from the base point; the circle's radius is stored as a number, so SCALE changes it along with the position of its center")
    }

    /// Mirror images with points of their own; the mirror line is an object of the drawing, named by its end points.
    func demoMirror() -> Demo.DemoResult {
        result([
            "LINE -10,-20 -10,60",            // the mirror line: points #2 and #3, line #4
            "REC 0,0 40,30",                  // corners #5 to #8, lines #9 to #12
            "CIRCLE 20,15 8",                 // center #13, circle #14
            "MIRROR #9 #10 #11 #12 #14 #4.start #4.end"
        ], shows: "MIRROR takes the objects and the two points of the mirror line, here the ends of line #4; the originals stay and the mirror images are new objects with points of their own")
    }

    /// A reflection turns every arc round: the copy keeps start and end, but runs the other way.
    func demoMirrorArcs() -> Demo.DemoResult {
        result([
            "PL 0,0 @40,0 A @30,30",          // points #2 to #4, arc center #5, line #6, arc #7, path #8
            "LINE -10,-10 70,-10",            // the mirror line: points #9 and #10, line #11
            "MIRROR #6 #11.start #11.end"     // one segment named: the whole polyline is mirrored
        ], shows: "the polyline is mirrored whole, path record included; its arc keeps its start and end points but runs the other way round, so the image curves down instead of up")
    }

    /// With E the objects themselves are reflected, and no new objects are made.
    func demoMirrorErase() -> Demo.DemoResult {
        result([
            "LINE -10,-20 -10,60",            // the mirror line: points #2 and #3, line #4
            "REC 0,0 40,30",                  // corners #5 to #8, lines #9 to #12
            "PL 10,40 @30,0 A @20,-20",       // points #13 to #15, arc center #16, line #17, arc #18, path #19
            "MIRROR #9 #10 #11 #12 #17 #4.start #4.end E"
        ], shows: "MIRROR with E at the end reflects the objects where they are instead of leaving the originals: the rectangle and the polyline go to the other side of line #4 and nothing is added")
    }

    /// Each command is one undo step.
    func demoTransformUndo() -> Demo.DemoResult {
        result([
            "LINE -30,-20 -30,60",            // the mirror line: points #2 and #3, line #4
            "REC 0,0 40,30",                  // corners #5 to #8, lines #9 to #12
            "ROTATE #9 #10 #11 #12 0,0 30",
            "SCALE #9 #10 #11 #12 0,0 1.5",
            "MIRROR #9 #10 #11 #12 #4.start #4.end",
            "U",
            "U",
            "U",
            "REDO"
        ], shows: "ROTATE, SCALE and MIRROR are one undo step each; the three U take back the mirror image, the scaling and the turn, and REDO turns the rectangle again")
    }

    /// The failed commands change nothing. The message points at the faulty token.
    func demoBadTransforms() -> Demo.DemoResult {
        result([
            "LINE 0,0 60,0",                  // points #2 and #3, line #4
            "ROTATE #4 0,0",                  // no angle
            "ROTATE #4 0,0 360",              // a whole turn changes nothing
            "ROTATE #2 0,0 30",               // #2 is a point, not an object
            "SCALE #4 0,0 0",                 // the factor must be above zero
            "SCALE #4 0,0 -2",
            "SCALE #4 0,0 1",                 // nothing would change
            "MIRROR #4 0,0",                  // a mirror line needs two points
            "MIRROR #4 5,5 5,5",              // the two points are the same
            "MIRROR #4 0,0 0,50 X"            // X is not an option
        ], shows: "each failed command is refused with the faulty token marked and changes nothing; only the line from the first command is in the document")
    }

    // MARK: - Step 7.3: OFFSET

    /// The side point decides which side the copy goes to, and an offset can be offset again.
    func demoOffsetLine() -> Demo.DemoResult {
        result([
            "LINE 0,0 60,0",                  // points #2 and #3, line #4
            "OFFSET 10 #4 30,5",              // above the line: points #5 and #6, line #7
            "OFFSET 10 #4 30,-5",             // below it: points #8 and #9, line #10
            "OFFSET 25 #7 30,60"              // the first offset, offset again, upwards
        ], shows: "OFFSET takes the distance, one object and a point on the side to offset to: the copies of line #4 go above and below it, depending on the point; each copy has points of its own, so #7 can be offset again")
    }

    /// The center stays; the radius grows outside and shrinks inside.
    func demoOffsetCircle() -> Demo.DemoResult {
        result([
            "CIRCLE 0,0 20",                  // center #2, circle #3
            "OFFSET 8 #3 40,0",               // outside: center #4, circle #5, radius 28
            "OFFSET 8 #3 5,0",                // inside: center #6, circle #7, radius 12
            "OFFSET 8 #7 0,0"                 // inside the inner one: radius 4
        ], shows: "a point outside the circle gives a larger one (28), a point inside a smaller one (12, then 4); all the circles share their center position but not their center point")
    }

    /// Arcs are concentric copies; inside makes the radius smaller.
    func demoOffsetArc() -> Demo.DemoResult {
        result([
            "ARC 0,0 20,20 40,0",             // start #2, center #3 (20,0), end #4, arc #5
            "OFFSET 10 #5 20,5",              // between the arc and its center: radius 10
            "OFFSET 10 #5 20,35"              // outside: radius 30
        ], shows: "an arc's offset is an arc around the same center, with the same angles: radius 10 on the side of the center, radius 30 on the other")
    }

    /// Corners are mitred: the offset segments are cut back or extended to meet.
    func demoOffsetPath() -> Demo.DemoResult {
        result([
            "PL 0,0 @60,0 @0,40 @-30,0",      // points #2 to #5, segments #6 to #8, path #9
            "OFFSET 10 #6 30,10",             // inside the bend: the segments are cut back to meet
            "OFFSET 10 #6 30,-5"              // outside the bend: they are extended to meet
        ], shows: "naming one segment offsets the whole polyline; at the corners the offset segments are cut back (inside) or extended (outside) to where they meet, and the copy is a new polyline with its own path record")
    }

    /// A closed path gives a closed path.
    func demoOffsetClosed() -> Demo.DemoResult {
        result([
            "PL 0,0 @60,0 @0,40 @-60,0 C",    // points #2 to #5, segments #6 to #9, path #10
            "OFFSET 8 #6 30,20",              // inwards
            "OFFSET 8 #6 30,-30"              // outwards
        ], shows: "a closed polyline offsets to a closed polyline, smaller for a point inside it and larger for one outside; the four corners are mitred")
    }

    /// Where the path is smooth, the offset stays smooth: lines stay tangent to the arcs.
    func demoOffsetTangentArcs() -> Demo.DemoResult {
        result([
            "PL 0,0 @40,0 A @30,30 L @0,30",  // points #2 to #5, arc center #6, segments #7 to #9, path #10
            "OFFSET 10 #7 20,10",             // on the inside of the bend: the arc gets smaller
            "OFFSET 10 #7 30,-10"             // on the outside: the arc gets larger
        ], shows: "the offset of a line, an arc and a line that are tangent keeps them tangent: the arc keeps its center and changes its radius (30 to 20 inside, 40 outside) and the ends meet without a corner")
    }

    /// A slot's offset is again a slot.
    func demoOffsetSlot() -> Demo.DemoResult {
        result([
            "SLOT C 0,0 60,0 20",             // corners #2 to #5, centers #6 and #7, segments #8 to #11, path #12
            "OFFSET 5 #8 30,0",               // inwards: a slot 10 wide
            "OFFSET 5 #8 30,30"               // outwards: a slot 30 wide
        ], shows: "the offset of a slot is a slot with the same centers: 5 inwards makes the width 10 and the end radius 5, 5 outwards makes the width 30 and the radius 15")
    }

    /// Each OFFSET is one undo step.
    func demoOffsetUndo() -> Demo.DemoResult {
        result([
            "LINE 0,0 60,0",                  // points #2 and #3, line #4
            "OFFSET 10 #4 30,5",
            "OFFSET 20 #4 30,5",
            "U",
            "U",
            "REDO"
        ], shows: "each OFFSET is one undo step with its points; the two U take back both copies, and REDO brings back the first one")
    }

    /// The failed commands change nothing. The message points at the faulty token.
    func demoBadOffset() -> Demo.DemoResult {
        result([
            "LINE 0,0 60,0",                  // points #2 and #3, line #4
            "CIRCLE 0,30 10",                 // center #5, circle #6
            "SPLINE 0,60 20,80 40,60",        // points #7 to #9, spline #10
            "PL 100,0 @40,0 @0,20 @-40,0 C",  // points #11 to #14, segments #15 to #18, path #19
            "OFFSET 0 #4 10,10",              // the distance must be above zero
            "OFFSET #4 5 10,10",              // the distance comes first
            "OFFSET 5 #4 30,0",               // the point is on the line
            "OFFSET 5 #4 90,0",               // the point is in line with it
            "OFFSET 5 #2 10,10",              // #2 is a point
            "OFFSET 10 #6 0,30",              // the circle would vanish
            "OFFSET 5 #10 20,90",             // a spline has no exact offset
            "OFFSET 15 #15 120,10"            // the 20 high rectangle would fold back
        ], shows: "each failed command is refused with the faulty token marked and changes nothing; only the four objects drawn first are in the document")
    }

    // MARK: - Step 7.4: TRIM and EXTEND

    /// The point says which part goes; it is bounded by the nearest edge, so an end part is cut off at the edge.
    func demoTrimEnds() -> Demo.DemoResult {
        result([
            "LINE 0,0 100,0",                 // points #2 and #3, line #4
            "LINE 30,-20 30,20",              // points #5 and #6, line #7: the first edge
            "LINE 70,-20 70,20",              // points #8 and #9, line #10: the second edge
            "TRIM #7 #10 #4 10,0",            // the start goes: a new end point #11 on the first edge, #2 is gone
            "TRIM #7 #10 #4 90,0"             // the end goes: a new end point #12 on the second edge, #3 is gone
        ], shows: "TRIM takes the edges, the object and a point: the part of line #4 nearest to the point goes, as far as the first edge on that side; after both commands #4 runs from one edge to the other, with new end points on them")
    }

    /// A part between two edges goes, and the object is split in two.
    func demoTrimMiddle() -> Demo.DemoResult {
        result([
            "LINE 0,0 100,0",                 // points #2 and #3, line #4
            "LINE 30,-20 30,20",              // points #5 and #6, line #7
            "LINE 70,-20 70,20",              // points #8 and #9, line #10
            "TRIM #7 #10 #4 50,0"             // new points #11 and #12, and the new line #13
        ], shows: "the part of line #4 between the two edges goes: #4 keeps the first piece, ending at a new point on the first edge, and the second piece is the new line #13, which keeps the old end point")
    }

    /// With no edges named, every other drawn object is an edge.
    func demoTrimAllEdges() -> Demo.DemoResult {
        result([
            "REC 0,0 60,40",                  // corners #2 to #5, lines #6 to #9
            "LINE -20,20 80,20",              // points #10 and #11, line #12
            "TRIM #12 70,20",                 // the part beyond the right side goes: new point #13
            "TRIM #12 -10,20"                 // and the part beyond the left side: new point #14
        ], shows: "TRIM #12 70,20 names no edges, so the four sides of the rectangle are the edges; the line is cut back to the sides, and what is left is the part inside the rectangle")
    }

    /// A point that another object shares stays with that object.
    func demoTrimShared() -> Demo.DemoResult {
        result([
            "REC 0,0 60,40",                  // corners #2 to #5, lines #6 to #9: #7 is the right side
            "LINE -20,20 80,20",              // points #10 and #11, line #12
            "TRIM #12 #7 60,5"                // the lower half of the right side goes: new point #13
        ], shows: "the right side #7 loses its lower half, and its lower corner #3 is also the end of the bottom side, so the corner stays where it is for the bottom side and #7 gets a new end point on the line")
    }

    /// A circle needs two crossings, and what is left is an arc. A second trim splits the arc.
    func demoTrimCircle() -> Demo.DemoResult {
        result([
            "CIRCLE 0,0 30",                  // center #2, circle #3
            "LINE -40,-10 40,-10",            // points #4 and #5, line #6
            "LINE -40,10 40,10",              // points #7 and #8, line #9
            "TRIM #6 #9 #3 -35,0",            // the cap on the left goes: #3 is now an arc (new points #10 and #11)
            "TRIM #6 #9 #3 35,0"              // the cap on the right goes: new points #12 and #13, new arc #14
        ], shows: "the circle is cut where the two lines cross it: the cap on the left goes and the circle becomes an arc; trimming the cap on the right splits that arc, so the circle ends up as two arcs, one above and one below the lines")
    }

    /// An arc loses its end part, with a new end point on the edge.
    func demoTrimArc() -> Demo.DemoResult {
        result([
            "ARC 0,0 20,20 40,0",             // start #2, center #3 (20,0), end #4, arc #5
            "LINE 20,-10 20,30",              // points #6 and #7, line #8
            "TRIM #8 #5 5,5"                  // the part left of the line goes: new point #9 at the top of the arc
        ], shows: "the vertical line crosses the arc at its top; the part of the arc on the side of the point goes and the arc keeps its center and its direction, now starting at a new point on the line")
    }

    /// A line grows at the end nearest to the point until it meets an edge.
    func demoExtendLine() -> Demo.DemoResult {
        result([
            "LINE 0,0 40,0",                  // points #2 and #3, line #4
            "LINE -30,-30 -30,30",            // points #5 and #6, line #7: the edge on the left
            "LINE 70,-30 70,30",              // points #8 and #9, line #10: the edge on the right
            "EXTEND #7 #10 #4 -5,0",          // the start is nearest: a new point #11 on the left edge
            "EXTEND #7 #10 #4 45,0"           // the end is nearest: a new point #12 on the right edge
        ], shows: "EXTEND takes the edges, the object and a point near the end that grows; line #4 goes on in a straight line to the first edge it meets, once at each end")
    }

    /// An arc goes on round its own circle.
    func demoExtendArc() -> Demo.DemoResult {
        result([
            "ARC 0,0 20,20 40,0",             // start #2, center #3 (20,0), end #4, arc #5
            "LINE -20,-10 60,-10",            // points #6 and #7, line #8: the edge below the arc
            "EXTEND #8 #5 45,0",              // the end runs on round the circle: new point #9
            "EXTEND #8 #5 -5,0"               // the start runs on the other way: new point #10
        ], shows: "the half circle goes on round its circle at both ends until it meets the line; the center and the direction stay, and the new ends are on the line")
    }

    /// With no edges named, every other drawn object is an edge, and one the end already touches is passed over.
    func demoExtendShared() -> Demo.DemoResult {
        result([
            "LINE 0,0 60,0",                  // points #2 and #3, line #4
            "LINE #4.end @0,40",              // new point #5, line #6 (shares #3 with #4)
            "LINE 90,-20 90,60",              // points #7 and #8, line #9
            "EXTEND #4 60,0"                  // new point #10 on #9; #3 stays, because #6 uses it
        ], shows: "the end of line #4 already touches line #6, which is passed over, so #4 runs on to line #9; the old end #3 is the lower end of #6, so it stays there and #4 gets a new end point")
    }

    /// Each TRIM and EXTEND is one undo step.
    func demoTrimExtendUndo() -> Demo.DemoResult {
        result([
            "LINE 0,0 100,0",                 // points #2 and #3, line #4
            "LINE 30,-20 30,20",              // points #5 and #6, line #7
            "LINE 60,-20 60,20",              // points #8 and #9, line #10
            "TRIM #7 #10 #4 45,0",            // new points #11 and #12, new line #13
            "EXTEND #10 #4 25,0",             // the first piece runs on to the second edge: new point #14
            "U",
            "U",
            "REDO"
        ], shows: "the TRIM splits the line and the EXTEND joins the first piece to the second edge again; the two U take back both, with their points, and REDO makes the split again")
    }

    /// The failed commands change nothing. The message points at the faulty token.
    func demoBadTrimExtend() -> Demo.DemoResult {
        result([
            "LINE 0,0 60,0",                  // points #2 and #3, line #4
            "LINE 30,-10 30,10",              // points #5 and #6, line #7
            "CIRCLE 0,40 10",                 // center #8, circle #9
            "SPLINE 0,60 20,80 40,60",        // points #10 to #12, spline #13
            "PL 100,0 @40,0 @0,20 @-40,0 C",  // points #14 to #17, segments #18 to #21, path #22
            "TRIM #4",                        // no point
            "TRIM #4 #7",                     // #7 is read as the point, and it is not one
            "TRIM #2 #4 10,0",                // #2 is a point, not an edge
            "TRIM #13 #4 10,0",               // a spline cannot be an edge
            "TRIM #4 #13 5,60",               // a spline cannot be trimmed
            "TRIM #4 #18 120,0",              // a segment of a polyline
            "TRIM #9 #4 10,0",                // the circle does not reach the line
            "TRIM #7 #9 10,40",               // a circle needs two crossings
            "EXTEND #7 #4 55,0",              // nothing beyond the end of the line
            "EXTEND #7 #9 0,40"               // a circle has no ends
        ], shows: "each failed command is refused with the faulty token marked and changes nothing; only the five objects drawn first are in the document")
    }

    // MARK: - Step 7.5: FILLET and CHAMFER

    /// The points say which parts of the lines stay; the arc is tangent to both.
    func demoFillet() -> Demo.DemoResult {
        result([
            "LINE 0,0 60,0",                  // points #2 and #3, line #4
            "LINE #4.end @0,40",              // new point #5, line #6 (shares #3 with #4)
            "FILLET 10 #4 20,0 #6 60,30"      // points #7 and #8, center #9, arc #10; the corner #3 is gone
        ], shows: "FILLET takes the radius, then each line with a point on the part that stays; both lines are cut back 10 from the corner and the arc #10 joins them, tangent to both, with its center at 50,10; the old corner point is not used any more, so it is removed")
    }

    /// Two corners of a rectangle, one command each.
    func demoFilletRectangle() -> Demo.DemoResult {
        result([
            "REC 0,0 60,40",                  // corners #2 to #5, lines #6 to #9
            "FILLET 8 #6 10,0 #7 60,10",      // the corner at 60,0: points #10 to #12, arc #13
            "FILLET 8 #7 60,30 #8 50,40"      // the corner at 60,40: points #14 to #16, arc #17
        ], shows: "the right side #7 is shortened at both ends; each FILLET reads the lines as they are, so the second one works on the side that the first one already cut back")
    }

    /// Lines that do not meet are extended, and lines that cross are cut back, to where the arc touches them.
    func demoFilletExtend() -> Demo.DemoResult {
        result([
            "LINE 0,0 40,0",                  // points #2 and #3, line #4: stops 20 short of the other line
            "LINE 60,-30 60,20",              // points #5 and #6, line #7: crosses the first line's extension
            "FILLET 10 #4 10,0 #7 60,-20"     // points #8 to #10, arc #11
        ], shows: "the horizontal line is extended from 40 to 50 and the vertical line is cut back from 20 to -10, so that the arc of radius 10 touches both; the points show which parts stay")
    }

    /// A radius of 0 makes no arc: the lines meet in a sharp corner.
    func demoFilletSharp() -> Demo.DemoResult {
        result([
            "LINE 0,0 40,0",                  // points #2 and #3, line #4
            "LINE 50,-20 50,20",              // points #5 and #6, line #7
            "FILLET 0 #4 10,0 #7 50,10"       // one new point #8, shared by both lines
        ], shows: "radius 0 makes no arc: the horizontal line is extended and the vertical line is cut back, and both end at the same new point at 50,0")
    }

    /// One distance for both lines, then two distances.
    func demoChamfer() -> Demo.DemoResult {
        result([
            "REC 0,0 60,40",                  // corners #2 to #5, lines #6 to #9
            "CHAMFER 8 #6 10,0 #7 60,10",     // 8 along each line: points #10 and #11, line #12
            "CHAMFER 12 6 #7 60,30 #8 50,40"  // 12 along #7, 6 along #8: points #13 and #14, line #15
        ], shows: "CHAMFER takes one distance for both lines or two (the first for the first line), then each line with a point on the part that stays; the corner at 60,0 is cut 8 by 8 and the corner at 60,40 is cut 12 along the right side and 6 along the top")
    }

    /// Each FILLET and CHAMFER is one undo step.
    func demoFilletChamferUndo() -> Demo.DemoResult {
        result([
            "REC 0,0 60,40",                  // corners #2 to #5, lines #6 to #9
            "FILLET 8 #6 10,0 #7 60,10",      // points #10 to #12, arc #13
            "CHAMFER 8 #7 60,30 #8 50,40",    // points #14 and #15, line #16
            "U",
            "U",
            "REDO"
        ], shows: "the two U take back the chamfer and the fillet with their points, and the rectangle is whole again with its corners; REDO rounds the first corner again")
    }

    /// The failed commands change nothing. The message points at the faulty token.
    func demoBadFilletChamfer() -> Demo.DemoResult {
        result([
            "LINE 0,0 60,0",                  // points #2 and #3, line #4
            "LINE 0,10 60,10",                // points #5 and #6, line #7
            "LINE #4.start @0,40",            // new point #8, line #9 (shares #2 with #4)
            "CIRCLE 100,0 10",                // center #10, circle #11
            "PL 200,0 @40,0 @0,20 @-40,0 C",  // points #12 to #15, segments #16 to #19, path #20
            "FILLET -1 #4 10,0 #9 0,30",      // the radius cannot be negative
            "FILLET 5 #4 10,0",               // the second line is missing
            "FILLET 5 #4 10,0 #4 50,0",       // the same line twice
            "FILLET 5 #4 10,0 #7 50,10",      // parallel lines have no corner
            "FILLET 5 #4 10,0 #11 100,10",    // a circle is not a line
            "FILLET 5 #4 10,0 #16 220,0",     // a segment of a polyline
            "FILLET 5 #4 0,0 #9 0,30",        // the point is on the corner
            "FILLET 100 #4 30,0 #9 0,20",     // #9 is only 40 long
            "CHAMFER 70 #4 30,0 #9 0,20",     // #4 is only 60 long
            "CHAMFER 5 3 2 #4 10,0 #9 0,20"   // a third distance
        ], shows: "each failed command is refused with the faulty token marked and changes nothing; only the five objects drawn first are in the document")
    }
}
