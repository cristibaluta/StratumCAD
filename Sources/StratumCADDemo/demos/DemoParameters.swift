//
//  DemoParameters.swift
//  StratumCAD
//
//  Global parameter demos. A demo here is a list of parameters plus a list of complete commands. The
//  workspace puts the parameters into the new session first (`CADSession.setParameter`, or
//  `loadParameters(json:)` for the file demo) and then replays the commands, so a command such as
//  `CIRCLE 0,0 pocket_w/2` finds the values it needs. The parameters, with their evaluated values, are
//  listed in the Parameters block on the canvas. A parameter that the library refuses is logged in the
//  command list with its message, and the others still load. The commands field accepts parameters too,
//  so you can type `C 0,0 hole_d` after running a demo.
//

import Foundation
import StratumCAD

class DemoParameters: Demo {

    private func result(_ commands: [String],
                        parameters: [CAD.Parameter] = [],
                        json: String? = nil,
                        shows: String) -> Demo.DemoResult {
        Demo.DemoResult(commands: commands,
                        info: DemoInfo(shows: shows, commandCount: commands.count),
                        parameters: parameters,
                        parametersJSON: json)
    }

    private func mm(_ name: String, _ expression: String) -> CAD.Parameter {
        CAD.Parameter(name: name, unit: .millimetre, expression: expression)
    }

    /// A plate with a pocket and four holes. Every size comes from a few parameters, and the pocket
    /// and the holes are worked out from the plate and its margin.
    func demoPlate() -> Demo.DemoResult {
        result([
            "REC -stock_w/2,-stock_h/2 @stock_w,stock_h",
            "REC -pocket_w/2,-pocket_h/2 @pocket_w,pocket_h",
            "CIRCLE -stock_w/2+margin/2,-stock_h/2+margin/2 hole_d/2",
            "CIRCLE stock_w/2-margin/2,-stock_h/2+margin/2 hole_d/2",
            "CIRCLE stock_w/2-margin/2,stock_h/2-margin/2 hole_d/2",
            "CIRCLE -stock_w/2+margin/2,stock_h/2-margin/2 hole_d/2"
        ], parameters: [
            mm("stock_w", "100 mm"),
            mm("stock_h", "60 mm"),
            mm("margin", "8 mm"),
            mm("pocket_w", "stock_w - 2 * margin"),
            mm("pocket_h", "stock_h - 2 * margin"),
            mm("hole_d", "6 mm")
        ], shows: "points and lengths written with parameters and expressions; pocket_w and pocket_h are worked out from the others")
    }

    /// Angles, inches and a unitless count. A plain number in a parameter takes the parameter's unit,
    /// so `depth` is 0.5 in and `tilt` is 20 degrees.
    func demoAnglesAndUnits() -> Demo.DemoResult {
        result([
            "LINE 0,0 @arm<0",
            "LINE 0,0 @arm<tilt",
            "LINE 0,0 @arm<tilt*2",
            "LINE 0,0 @arm<tilt*3",
            "CIRCLE 0,0 depth*2",
            "POLYGON sides 0,0 I arm/2"
        ], parameters: [
            mm("arm", "50 mm"),
            CAD.Parameter(name: "tilt", unit: .degree, expression: "20"),
            CAD.Parameter(name: "depth", unit: .inch, expression: "0.5"),
            CAD.Parameter(name: "sides", unit: .unitless, expression: "5")
        ], shows: "angle parameters in polar points (@arm<tilt*2), a parameter in inches, and a unitless count for POLYGON")
    }

    /// The parameters come from a parameters file (`CAD.JSON.decodeParameters`), which is how an app
    /// would load them at start-up. `step` is the angle between two holes, worked out from the count.
    func demoFromFile() -> Demo.DemoResult {
        let json = """
        {
          "format": "StratumCAD.parameters",
          "schemaVersion": 1,
          "parameters": [
            { "name": "bolt_r", "unit": "mm", "expression": "30 mm" },
            { "name": "bolt_count", "unit": "none", "expression": "6" },
            { "name": "step", "unit": "deg", "expression": "360 / bolt_count" },
            { "name": "hole_r", "unit": "mm", "expression": "bolt_r / 7.5" },
            { "name": "hub_r", "unit": "mm", "expression": "bolt_r / 3" }
          ]
        }
        """
        return result([
            "CIRCLE 0,0 bolt_r+hole_r*2",
            "CIRCLE 0,0 hub_r",
            "CIRCLE bolt_r<0 hole_r",
            "CIRCLE bolt_r<step hole_r",
            "CIRCLE bolt_r<step*2 hole_r",
            "CIRCLE bolt_r<step*3 hole_r",
            "CIRCLE bolt_r<step*4 hole_r",
            "CIRCLE bolt_r<step*5 hole_r"
        ], json: json,
        shows: "global parameters loaded from a parameters file; a bolt circle placed with polar points")
    }

    /// Some parameters are refused when they are set (see the command list): a name that is not an
    /// identifier, a unit that does not fit the expression, a missing closing part, and a cycle.
    /// The commands fail with a message that points at the faulty token; nothing is drawn by them.
    func demoBadInput() -> Demo.DemoResult {
        result([
            "CIRCLE 0,0 r",
            "CIRCLE 0,0 missing_r",
            "CIRCLE 0,0 tilt",
            "ARC C 0,0 10 r 90",
            "CIRCLE 0,0 (r + 5)",
            "CIRCLE 0,0 (r / 0)",
            "LINE 0,0 @tilt,5"
        ], parameters: [
            mm("r", "20 mm"),
            CAD.Parameter(name: "tilt", unit: .degree, expression: "30"),
            mm("1x", "5 mm"),
            CAD.Parameter(name: "turn", unit: .degree, expression: "5 mm"),
            mm("broken", "2 *"),
            mm("a", "1 mm"),
            mm("b", "a * 2"),
            mm("a", "b")
        ], shows: "refused parameters (name, unit, syntax, cycle) and commands that misuse parameters: unknown name, an angle as a length, a length as an angle, a length plus a plain number, division by zero")
    }
}
