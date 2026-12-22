//
//  DemoLayers.swift
//  StratumCAD
//
//  Layer and property demos (phase 8): LAYER, LINETYPE, CHPROP and CONSTRUCTION. Layer 0 is #1, so the
//  first layer a demo makes is #2. Objects are drawn on the current layer, and take its colour unless
//  CHPROP gives them one of their own. Hidden and frozen layers are not drawn; locked layers refuse
//  changes (see the command list for the messages). Construction geometry is drawn dashed.
//

import Foundation
import StratumCAD

class DemoLayers: Demo {

    private func result(_ commands: [String], shows: String) -> Demo.DemoResult {
        Demo.DemoResult(commands: commands,
                        info: DemoInfo(shows: shows, commandCount: commands.count))
    }

    /// Three layers with their own colours; each shape is drawn on the layer that is current at the time.
    func demoCurrentLayer() -> Demo.DemoResult {
        result([
            "LAYER NEW outline holes",            // #2 and #3
            "LAYER COLOR cyan outline",
            "LAYER COLOR red holes",
            "LAYER MAKE engraving",               // #4, created and made current
            "LAYER COLOR \"#FFB000\" engraving",
            "LAYER SET outline",
            "REC 0,0 120,80",
            "LAYER SET holes",
            "CIRCLE 15,15 5",
            "CIRCLE 105,15 5",
            "CIRCLE 105,65 5",
            "CIRCLE 15,65 5",
            "LAYER SET engraving",
            "SPL 35,40 50,55 70,25 85,40"
        ], shows: "LAYER NEW, MAKE and SET: new objects go on the current layer and are drawn in its colour (cyan, red and a true colour)")
    }

    /// The holes layer is turned off, then the engraving layer is frozen: both are no longer drawn.
    func demoHideAndFreeze() -> Demo.DemoResult {
        result(demoCurrentLayer().commands + [
            "LAYER SET outline",
            "LAYER OFF holes",
            "LAYER FREEZE engraving",
            "LAYER FREEZE outline"                // refused: the current layer cannot be frozen
        ], shows: "LAYER OFF and FREEZE: the holes and the engraving are no longer drawn, picked or snapped to; the current layer cannot be frozen")
    }

    /// The outline layer is locked: erasing, moving or changing its lines is refused, the holes still move.
    func demoLock() -> Demo.DemoResult {
        result(demoCurrentLayer().commands + [
            "LAYER LOCK outline",
            "ERASE #9",                           // refused: a line of the rectangle
            "MOVE #10 0,0 @10,0",                 // refused
            "MOVE #14 #16 #18 #20 0,0 @0,-30",   // the holes are on an unlocked layer
            "LAYER UNLOCK outline",
            "ERASE #9"
        ], shows: "LAYER LOCK: objects on a locked layer cannot be erased or moved until the layer is unlocked; the holes move")
    }

    /// CHPROP gives objects a layer, a colour, a linetype and a lineweight of their own, then back to ByLayer.
    func demoChangeProperties() -> Demo.DemoResult {
        result([
            "LAYER NEW outline holes",            // #2 and #3
            "LAYER COLOR cyan outline",
            "LAYER COLOR red holes",
            "LINETYPE NEW dashed 4 -2",           // #4
            "REC 0,0 120,80",                     // corners #5 to #8, lines #9 to #12
            "CIRCLE 30,40 10",                    // center #13, circle #14
            "CIRCLE 90,40 10",                    // center #15, circle #16
            "CHPROP #9 #10 #11 #12 LAYER outline",
            "CHPROP #14 #16 LA holes",
            "CHPROP #16 C green LT dashed LW 0.5",
            "CHPROP #9 C \"#FF00FF\"",
            "CHPROP #16 C BYLAYER LT BYLAYER LW BYLAYER",
            "U"
        ], shows: "CHPROP moves objects to a layer and gives them their own colour, linetype and lineweight; BYLAYER returns them to the layer's, and U undoes that")
    }

    /// Construction lines help to place a hexagon; then they are flagged and drawn dashed.
    func demoConstruction() -> Demo.DemoResult {
        result([
            "LINE -60,0 60,0",                    // points #2 #3, line #4
            "LINE 0,-60 0,60",                    // points #5 #6, line #7
            "CIRCLE 0,0 40",                      // center #8, circle #9
            "CONSTRUCTION #4 #7 #9",
            "POLYGON 6 #9.center I 40,0",
            "CONSTRUCTION OFF #9",
            "CONSTRUCTION #9"
        ], shows: "CONSTRUCTION flags objects as construction geometry (drawn dashed, never sent to CAM); with ON or OFF it sets the flag, without it toggles")
    }

    /// Layers can be renamed and deleted; layer 0, the current layer and layers in use cannot be deleted.
    func demoRenameAndDelete() -> Demo.DemoResult {
        result([
            "LAYER NEW sketch spare",             // #2 and #3
            "LAYER MAKE parts",                   // #4
            "CIRCLE 0,0 20",
            "LAYER RENAME parts plate",
            "LAYER DELETE spare",
            "LAYER DELETE 0",                     // refused
            "LAYER DELETE plate",                 // refused: current, and a circle is on it
            "LAYER SET 0",
            "LAYER DELETE plate",                 // refused: a circle is on it
            "LAYER DELETE sketch",
            "U"
        ], shows: "LAYER RENAME and DELETE: deleting layer 0, the current layer, or a layer objects are on is refused; U brings the sketch layer back")
    }

    /// Wrong options and values are refused with a message that points at the token.
    func demoBadInput() -> Demo.DemoResult {
        result([
            "LAYER NEW walls",
            "LAYER NEW WALLS",
            "LAYER COLOR 300 walls",
            "LAYER COLOR BYLAYER walls",
            "LAYER LTYPE dotted walls",
            "LAYER NEW a*b",
            "LAYER SET nowhere",
            "LAYER JUMP walls",
            "LINE 0,0 50,0",
            "CHPROP #5",
            "CHPROP #5 C 1 C 2",
            "CHPROP #5 LW -1",
            "CHPROP #3 LA walls",
            "CONSTRUCTION #5.end"
        ], shows: "refused layer and property commands: a name that exists, a colour out of range, BYLAYER on a layer, an unknown linetype or layer, a bad character, a property given twice, a point instead of an object")
    }
}
