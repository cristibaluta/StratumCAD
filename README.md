# StratumCAD

Swift library for 2D geometry drawing and editing. See `specification.md`.

## Layout

| Module | Contents | Spec phase |
| --- | --- | --- |
| `CADGeometry` | `CAD` namespace, tolerances, `SIMD2<Double>` helpers, angles, `Primitive` (bounds, length, nearest point, snap points) | 0, 1.5, 6.1, 6.4 |
| `CADModel` | IDs, document, tables, entities, constraints, parameters, operations, transactions, `GlobalParameters` with a small expression evaluator (named values for the command line, outside the document), `DocumentStore` actor (undo, redo, snapshots, notices), `RenderBatch` for the canvas, `pick` (nearest object within a pixel distance), `select` (window and crossing), `Selection` set, `snap` (endpoint, midpoint, center, intersection, tangent, perpendicular, nearest) | 0.3, 1, 2.1 to 2.3, 4.4, 6.2 to 6.4 |
| `CADSolver` | `ConstraintSolver` protocol | S, 9 |
| `CADJSON` | Native file reader and writer, and the separate global parameters file (`CAD.JSON.encode(_:)`, `decodeParameters(_:)`) | 2.4 to 2.6 |
| `CADCommands` | Command parser, `CADCommand` protocol and registry, `CADSession` (`execute`, `preview`, `save`, `load`, `spec(for:)`, global parameters: `setParameter`, `removeParameter`, `saveParameters`, `loadParameters`), transcripts, `LINE`, `POINT`, `CIRCLE`, `ARC` (three points, start-center-end, center-radius-angles and more), `RECTANG`, `POLYGON`, `PLINE` (lines and arcs with a path record), `SLOT` (center to center, overall), `GEAR` (spur gears), `SPLINE` (fit points, open or closed), `session.pick(at:)`, `pickCandidates`, `select(window:)` and `select(dragFrom:to:)`, `snap(at:)`, click queries (`commandPoint(at:)`, `pointReference`, `objectReference`, `resolve`), `ERASE`, `MOVE`, `COPY`, `ROTATE`, `SCALE`, `MIRROR`, `ARRAY` (rectangular and polar), `OFFSET`, `TRIM`, `EXTEND`, `FILLET`, `CHAMFER` | 3 onwards, 4.1 to 4.3, 5.1 to 5.7, 6.2 to 6.6, 7.1 to 7.5 |
| `StratumCAD` | Umbrella that re-exports all of the above | |

The library uses only Swift, Foundation and stdlib `SIMD2<Double>` (no `import simd`), so it builds on Linux.

Progress: Phase 0 (foundations) and Phase 1 (data model) are implemented with tests (✅). Phases 2 to 4 (changes, undo, JSON file, command language, `CADSession`, `LINE`, render batch) and steps 5.1 to 5.7 and 6.2 to 6.6 and 7.1 to 7.5 (`POINT`, `CIRCLE`, `ARC`, `RECTANG`, `POLYGON`, `PLINE`, `SLOT`, `GEAR`, `SPLINE`, circles, arcs and splines in the render batch; picking, selection sets, snapping, click references, `ERASE`, `MOVE`, `COPY`, `ROTATE`, `SCALE`, `MIRROR`, `ARRAY` (rectangular and polar), `OFFSET`, `TRIM`, `EXTEND`, `FILLET` and `CHAMFER`) are implemented without tests (🟡). See `specification.md`.

Run tests with `swift test`.

## Demo

`StratumCADDemo` (macOS only) is a SwiftUI app with a Metal canvas that draws lines, polylines, points, circles and arcs through `CADSession`. Open the package in Xcode and run the `StratumCADDemo` scheme, or use `swift run StratumCADDemo`.

- The sidebar lists LINE demos and, from step 5.1, POINT, CIRCLE, ARC, RECTANG, POLYGON, PLINE, SLOT and SPLINE demos. Each one is a list of complete commands replayed on an empty document.
- The middle column shows the commands sent so far, with the message of any refused command, and has a command field (`L 0,0 @100,0`, `U`, `REDO`). Copy JSON and Save + Reload show the native file.
- The canvas draws `snapshot.renderBatch(...)`. Turn on Draw lines to click points; the orange rubber band comes from `session.preview`, and Return, Close or a right-click sends one `LINE` command.
- The Picking group shows `pick(at:)` on crowded drawings: each demo lists probe points, draws a ring of the pick distance around each (yellow when an object was found, red when not) with a line to the object, and lists the answers in the panel. Turn on Pick in the canvas panel to try it with the mouse: the nearest object within 6 px turns cyan, and a click lists it and its candidates.
- The Selection group shows window and crossing selection: each demo drags a box over a drawing, colours what it took (blue window, green dashed crossing) and lists the IDs. Turn on Select in the canvas panel to try it with the mouse (click an object, or click empty space twice for a rectangle; Replace, Add, Remove, Toggle).
- The Snapping group shows `snap(at:)`: each demo lists cursor positions (some with a point to draw from, or with only some kinds on), draws the marker of the snap found (square endpoint, triangle midpoint, circle center, X intersection, circle on a line tangent, right angle perpendicular, hourglass nearest) and lists the kind and reference. Turn on Snap in the canvas panel to try it with the mouse; a click sets the point that tangent and perpendicular snaps are measured from.
- The References group shows how a click becomes command text: each demo click is turned into `#12.end`, `#12.mid`, `#12.center`, `#12` or coordinates by `commandPoint(at:)` / `objectReference(at:)`, used in a command that is previewed (new geometry orange, objects `ERASE` would remove red). The other demos run `ERASE #12 #15` with undo and redo and refused references. The Snap tool lists the command text of a click.
- The Parameters group shows global parameters: each demo sets a list of parameters in the session (or loads a parameters file), lists them with their values in a Parameters block, and replays commands that use them (`REC -stock_w/2,-stock_h/2 @stock_w,stock_h`, `LINE 0,0 @arm<tilt*2`, `CIRCLE bolt_r<step hole_r`). Parameters the library refuses are logged in the command list with the reason. The command field accepts parameters too.
- Drag pans, Shift + drag orbits, the scroll wheel zooms towards the cursor.
