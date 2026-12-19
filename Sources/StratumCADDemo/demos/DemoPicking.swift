//
//  DemoPicking.swift
//  StratumCAD
//
//  Picking demos (step 6.2). Picking is a library query, not a command, so each demo draws its shapes with
//  ordinary commands and lists probes: points to pick at, with a pick distance in screen pixels and the
//  model units per pixel of an imagined view. After the commands have run, the workspace asks
//  `session.pick(at:aperture:pixelSize:)` for every probe. The canvas draws each probe as a ring of the pick
//  distance (yellow when an object was found, red when not) with a line to the object it found, and the
//  panel lists the answers. The Pick tool in the top bar does the same live under the mouse.
//

import Foundation
import StratumCAD

class DemoPicking: Demo {

    private func result(_ commands: [String], probes: [Demo.Probe], shows: String) -> Demo.DemoResult {
        Demo.DemoResult(commands: commands,
                        info: DemoInfo(shows: shows, commandCount: commands.count),
                        probes: probes)
    }

    /// One of each kind of object, and points near each of them. Only the curve itself is picked.
    func demoNearestObject() -> Demo.DemoResult {
        result([
            "LINE 0,0 @60,0",
            "CIRCLE 30,30 15",
            "ARC C 90,30 15 0 180",
            "POINT 60,30",
            "SPLINE 0,45 20,60 40,50 60,65"
        ], probes: [
            Demo.Probe(name: "near the line", point: SIMD2(30, 2)),
            Demo.Probe(name: "near the circle", point: SIMD2(30, 16.5)),
            Demo.Probe(name: "near the point", point: SIMD2(60, 31.5)),
            Demo.Probe(name: "near the arc", point: SIMD2(90, 46.5)),
            Demo.Probe(name: "near the spline", point: SIMD2(40, 51)),
            Demo.Probe(name: "inside the circle", point: SIMD2(30, 30)),
            Demo.Probe(name: "where the arc is not", point: SIMD2(90, 15))
        ], shows: "the nearest object within 6 px: a line, circle, arc, point and spline; the inside of a circle and the missing half of an arc are not picked")
    }

    /// Nine parallel lines 2 mm apart and one diagonal, picked from a view where 6 px are 1.5 mm.
    func demoCrowdedLines() -> Demo.DemoResult {
        var commands: [String] = []
        for row in 0...8 {
            commands.append("LINE 0,\(row * 2) @80,0")
        }
        commands.append("LINE 0,16 80,0")
        let pixelSize = 0.25
        return result(commands, probes: [
            Demo.Probe(name: "1.2 above y 0", point: SIMD2(5, 1.2), pixelSize: pixelSize),
            Demo.Probe(name: "0.7 above y 4", point: SIMD2(20, 4.7), pixelSize: pixelSize),
            Demo.Probe(name: "halfway: the later line", point: SIMD2(40, 11), pixelSize: pixelSize),
            Demo.Probe(name: "0.1 from y 14", point: SIMD2(50, 13.9), pixelSize: pixelSize),
            Demo.Probe(name: "crossing", point: SIMD2(70, 2), pixelSize: pixelSize),
            Demo.Probe(name: "too far from all", point: SIMD2(60, 20), pixelSize: pixelSize)
        ], shows: "ten lines close together: the nearest wins, a point halfway between two goes to the later line, the crossing lists both")
    }

    /// The same distance in pixels reaches further when the view is zoomed out.
    func demoAperture() -> Demo.DemoResult {
        let center = SIMD2<Double>(0, 0)
        func spot(_ degrees: Double) -> SIMD2<Double> {
            let angle = degrees * Double.pi / 180
            return center + SIMD2(cos(angle), sin(angle)) * 22.9
        }
        return result([
            "CIRCLE 0,0 20"
        ], probes: [
            Demo.Probe(name: "2 px, 1 mm per px", point: spot(0), aperture: 2, pixelSize: 1),
            Demo.Probe(name: "4 px, 1 mm per px", point: spot(60), aperture: 4, pixelSize: 1),
            Demo.Probe(name: "4 px, 0.5 mm per px", point: spot(120), aperture: 4, pixelSize: 0.5),
            Demo.Probe(name: "4 px, 2 mm per px", point: spot(180), aperture: 4, pixelSize: 2),
            Demo.Probe(name: "6 px, 0.5 mm per px", point: spot(240), aperture: 6, pixelSize: 0.5),
            Demo.Probe(name: "inside, at the center", point: center, aperture: 6, pixelSize: 0.5)
        ], shows: "a circle and points 2.9 mm outside it: the pick distance in mm is pixels times mm per pixel, so zooming in makes picking more exact")
    }

    /// Equal distances: the object made last is on top and is picked first.
    func demoTies() -> Demo.DemoResult {
        let pixelSize = 0.5
        return result([
            "REC 0,0 40,30",
            "LINE 60,0 100,0",
            "LINE 80,0 120,0",
            "LINE 0,50 40,50",
            "POINT 20,50",
            "CIRCLE 80,45 10",
            "CIRCLE 80,45 12",
            "CIRCLE 80,45 14"
        ], probes: [
            Demo.Probe(name: "rectangle corner", point: SIMD2(0, 0), aperture: 4, pixelSize: pixelSize),
            Demo.Probe(name: "two overlapping lines", point: SIMD2(90, 0), aperture: 4, pixelSize: pixelSize),
            Demo.Probe(name: "point beside a line", point: SIMD2(20, 51), aperture: 4, pixelSize: pixelSize),
            Demo.Probe(name: "between two circles", point: SIMD2(91, 45), aperture: 4, pixelSize: pixelSize),
            Demo.Probe(name: "nearer to one circle", point: SIMD2(92.4, 45), aperture: 4, pixelSize: pixelSize)
        ], shows: "objects at the same distance: the one with the highest ID, the one made last, is picked first, and the others are still listed as candidates")
    }

    /// A crowded drawing: an octagon, circles, a slot and two lines through the middle.
    func demoCrowdedDrawing() -> Demo.DemoResult {
        let pixelSize = 0.25
        return result([
            "POLYGON 8 0,0 I 30",
            "CIRCLE 0,0 30",
            "CIRCLE 0,0 20",
            "SLOT C -10,0 10,0 8",
            "LINE -40,0 40,0",
            "LINE 0,-40 0,40"
        ], probes: [
            Demo.Probe(name: "circle 20, a line nearby", point: SIMD2(20, 0.8), pixelSize: pixelSize),
            Demo.Probe(name: "on the vertical line", point: SIMD2(0, -30.5), pixelSize: pixelSize),
            Demo.Probe(name: "circle 20", point: SIMD2(14, 14), pixelSize: pixelSize),
            Demo.Probe(name: "slot side", point: SIMD2(-5, -4.6), pixelSize: pixelSize),
            Demo.Probe(name: "outside everything", point: SIMD2(35, 35), pixelSize: pixelSize)
        ], shows: "a drawing with shapes on top of each other: each probe finds the right object")
    }
}
