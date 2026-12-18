//
//  DemoLines.swift
//  StratumCAD
//
//  LINE demos (phase 4). Each one is a list of complete commands, exactly what an app would send to
//  `CADSession.execute`. IDs are handed out in a fixed order (layer 0 is #1, then the points of a
//  command, then its lines), which is why a later command can refer to `#6.start` and the like.
//

import Foundation
import StratumCAD

class DemoLines: Demo {

    private func result(_ commands: [String], shows: String) -> Demo.DemoResult {
        Demo.DemoResult(commands: commands, info: DemoInfo(shows: shows, commandCount: commands.count))
    }

    /// Nothing drawn: a sandbox for typing commands or drawing with the mouse.
    func demoEmpty() -> Demo.DemoResult {
        result([], shows: "an empty document; type commands or turn on Draw lines")
    }

    func demoSingleLine() -> Demo.DemoResult {
        result(["LINE -40,-20 40,20"],
               shows: "one line and two points from two absolute points")
    }

    /// Relative (`@x,y`) and polar (`@distance<angle`) points are measured from the previous point.
    func demoRelativeAndPolar() -> Demo.DemoResult {
        result([
            "LINE -30,-20 @60,0 @40<90 @60<180",
            "L -30,-20 @50<45"
        ], shows: "relative and polar points, the alias L, several segments in one command")
    }

    func demoClosedTriangle() -> Demo.DemoResult {
        result(["LINE -30,-25 30,-25 0,27 C"],
               shows: "C closes the shape: three lines sharing three points")
    }

    func demoInches() -> Demo.DemoResult {
        result(["LINE -1in,-1in 1in,-1in 1in,1in -1in,1in C"],
               shows: "inch input: a 2 in square, stored in millimetres")
    }

    /// The first command makes points #2 to #5 and lines #6 to #9 (#9 is the closing line). The
    /// diagonals then start and end on those points, so they share them instead of copying them.
    func demoSharedPoints() -> Demo.DemoResult {
        result([
            "LINE -30,-30 30,-30 30,30 -30,30 C",
            "LINE #6.start #7.end",
            "LINE #6.end #8.end"
        ], shows: "references such as #6.start: a snap becomes a connection, no new points")
    }

    func demoStar() -> Demo.DemoResult {
        let radius = 40.0
        var points: [String] = []
        for k in 0..<5 {
            let angle = (90.0 + Double(k) * 144.0) * Double.pi / 180
            points.append(Demo.format(SIMD2(radius * cos(angle), radius * sin(angle))))
        }
        return result(["LINE " + points.joined(separator: " ") + " C"],
                      shows: "a five-pointed star as one closed command: five lines, five points")
    }

    func demoFan() -> Demo.DemoResult {
        let commands = stride(from: 0, to: 360, by: 30).map { "LINE 0,0 @40<\($0)" }
        return result(commands, shows: "twelve commands, twelve undo steps; try U in the command field")
    }

    /// The triangle is one command, so one U removes all three of its lines.
    func demoUndoRedo() -> Demo.DemoResult {
        result([
            "LINE -40,0 40,0",
            "LINE 0,-30 0,30",
            "LINE -30,-25 30,-25 0,27 C",
            "U",
            "U",
            "REDO"
        ], shows: "U removes all segments of a command at once; REDO brings one back")
    }

    /// The failed commands change nothing. The message points at the faulty token.
    func demoBadInput() -> Demo.DemoResult {
        result([
            "LINE 0,0 @50,0",
            "LINE 0,0 0,0",
            "LINE 10,10",
            "LINE 5,5 1.5,x"
        ], shows: "a bad command is refused with a message and leaves the document unchanged")
    }
}
