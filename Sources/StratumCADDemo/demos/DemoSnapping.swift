//
//  DemoSnapping.swift
//  StratumCAD
//
//  Snap demos (step 6.4). Snapping is a library query, not a command, so each demo draws its shapes with
//  ordinary commands and lists snap probes: a cursor position, the point being drawn from (for tangent and
//  perpendicular), and optionally the kinds that are on. After the commands have run, the workspace asks
//  `session.snap(at:...)` for each probe. The canvas draws a ring of the snap distance around the cursor
//  (yellow when something was found, red when not), the marker of the snap found, and a line to it; the
//  panel lists the kind and the reference that a command could use. The Snap tool in the canvas panel
//  does the same live under the mouse.
//

import Foundation
import StratumCAD

class DemoSnapping: Demo {

    private func result(_ commands: [String], snaps: [Demo.SnapProbe], shows: String) -> Demo.DemoResult {
        Demo.DemoResult(commands: commands,
                        info: DemoInfo(shows: shows, commandCount: commands.count),
                        snaps: snaps)
    }

    /// Ends, middles and centers, each with a cursor a little off.
    func demoEndsMiddlesCenters() -> Demo.DemoResult {
        result([
            "LINE 0,0 @60,0",
            "CIRCLE 90,20 15",
            "ARC C 30,40 15 0 180",
            "SPLINE 0,70 20,85 50,75 80,85",
            "POINT 100,60"
        ], snaps: [
            Demo.SnapProbe(name: "near a line end", point: SIMD2(0.5, 0.7)),
            Demo.SnapProbe(name: "near a line middle", point: SIMD2(30.4, 1)),
            Demo.SnapProbe(name: "near a circle center", point: SIMD2(90.5, 20.5)),
            Demo.SnapProbe(name: "on a circle, no end", point: SIMD2(105.4, 20.5)),
            Demo.SnapProbe(name: "near an arc end", point: SIMD2(45.4, 40.3)),
            Demo.SnapProbe(name: "near an arc middle", point: SIMD2(30.2, 54.5)),
            Demo.SnapProbe(name: "near an arc center", point: SIMD2(29.6, 40.5)),
            Demo.SnapProbe(name: "near a spline end", point: SIMD2(0.3, 70.4)),
            Demo.SnapProbe(name: "near a fit point", point: SIMD2(20.4, 84.6)),
            Demo.SnapProbe(name: "near a point object", point: SIMD2(100.5, 60.5))
        ], shows: "the marker kind and reference for each snap: endpoint (#1.start), midpoint (#1.mid), center (#2.center), the end of an open spline, and a POINT object; a fit point in the middle of a spline is only a nearest snap")
    }

    /// When several snaps are within reach, the kind that comes first in the priority order wins.
    func demoPriority() -> Demo.DemoResult {
        result([
            "LINE 0,0 40,0",
            "LINE 40,0 40,30",
            "LINE 60,0 100,30",
            "LINE 60,30 100,0",
            "LINE 120,0 160,30",
            "LINE 130,30 170,0"
        ], snaps: [
            Demo.SnapProbe(name: "corner: end beats nearest", point: SIMD2(40.3, 0.4)),
            Demo.SnapProbe(name: "X center: middle wins", point: SIMD2(80.4, 15.3)),
            Demo.SnapProbe(name: "X center, middle off", point: SIMD2(80.4, 15.3),
                           kinds: [.intersection, .nearest]),
            Demo.SnapProbe(name: "X center, only nearest", point: SIMD2(80.4, 15.3), kinds: [.nearest]),
            Demo.SnapProbe(name: "off-center crossing", point: SIMD2(145.3, 18.9)),
            Demo.SnapProbe(name: "near a middle", point: SIMD2(140.2, 15.2)),
            Demo.SnapProbe(name: "only along a line", point: SIMD2(125, 3.9)),
            Demo.SnapProbe(name: "nothing near", point: SIMD2(20, 20))
        ], shows: "endpoint, midpoint, center, intersection, tangent, perpendicular, nearest: the first kind in reach wins, even when a later kind is closer; the running snaps can be limited")
    }

    /// The snaps that need the point being drawn from.
    func demoTangentPerpendicular() -> Demo.DemoResult {
        let fromRight = SIMD2<Double>(100, 30)
        return result([
            "CIRCLE 40,30 20",
            "LINE 100,60 160,60",
            "ARC C 40,-40 20 0 180"
        ], snaps: [
            Demo.SnapProbe(name: "tangent, upper", point: SIMD2(33.5, 48.5), from: fromRight),
            Demo.SnapProbe(name: "tangent, lower", point: SIMD2(33.4, 11.5), from: fromRight),
            Demo.SnapProbe(name: "same spot, no origin", point: SIMD2(33.5, 48.5)),
            Demo.SnapProbe(name: "circle, perpendicular", point: SIMD2(60.4, 30.3), from: fromRight),
            Demo.SnapProbe(name: "line, perpendicular", point: SIMD2(120.3, 60.4), from: SIMD2(120, 90)),
            Demo.SnapProbe(name: "foot beyond the line", point: SIMD2(159.5, 60.5), from: SIMD2(180, 90)),
            Demo.SnapProbe(name: "arc, foot on the arc", point: SIMD2(22.3, -31.2), from: SIMD2(100, -70)),
            Demo.SnapProbe(name: "arc, foot off the arc", point: SIMD2(57.9, -48.7), from: SIMD2(100, -70))
        ], shows: "from a point: the two tangent points of a circle, the foot of a perpendicular on a line (only on the segment), a circle and an arc (only where the arc is); without the origin they do not exist")
    }
}
