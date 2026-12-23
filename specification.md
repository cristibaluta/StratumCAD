# StratumCAD specification v2

19 December 2026

## Purpose and scope

StratumCAD is a Swift library for drawing and editing 2D geometry. It provides the data model, the drawing and modify tools, the constraint solver, and file import and export. It edits like Fusion 360 sketches and takes commands like AutoCAD. The app that uses it owns the canvas, toolbars and panels.

| In version 1 | Not in version 1 |
| --- | --- |
| Drawing and modify tools for 2D shapes | 3D solids and feature modeling |
| Own data model, saved as JSON | Drafting sheets, plotting, annotation styles |
| Geometric and dimensional constraints, named parameters | Full AutoCAD behavior parity |
| AutoCAD-style command line, aliases and coordinate input | Toolpaths, post-processing and machine control |
| DXF import and export | DWG import and export (planned; the data model is prepared for it) |
| Profile extraction for CAM; text and dimension annotation, after the modify tools | Hatch, plotting and paper-space layouts |

Assumptions to confirm:

- The machine works from 2D or 2.5D geometry, and cut depth is set in CAM.
- Internal units are millimetres, with inch input and display.

## Architecture

StratumCAD is one Swift package. The model, commands and file formats have no UI framework dependency and use only Swift and Foundation, so they can also build for Linux. The constraint solver sits behind a protocol in its own target, because the candidate solvers (see Build or buy) may need C++.

```mermaid
flowchart TD
    APP["App<br/>canvas, command line, toolbars, parameter table"]
    subgraph PKG["StratumCAD Swift package"]
        ED["Editing<br/>commands, picking, snaps"]
        DOC["Model<br/>document, tables, entities, parameters, undo"]
        SOL["Solver<br/>constraints, dimensions"]
        GEO["Geometry<br/>curves, intersections, offset"]
        JS["JSON<br/>native file"]
        DXF["DXF<br/>import, export"]
        DWG["DWG<br/>future import, export"]
    end
    CAM["CAM or other consumer"]
    APP -->|whole commands| ED
    ED --> DOC
    JS --> DOC
    DXF --> DOC
    DWG -.-> DOC
    DOC --> SOL
    SOL --> GEO
    DOC -->|profile snapshot| CAM
```

Rules for the library:

- **One owner for changes.** An actor owns the document. Geometry types are `Sendable` values.
- **Snapshots for consumers.** Anything that reads the model (CAM, export) gets an immutable, numbered revision, so a later edit cannot change what it is working on.
- **Changes are announced.** When the model changes, subscribers are told which entities and profiles changed.
- **Cancellable work.** Solving, import and export can run off the main thread, at lower priority, and can be cancelled.
- **Atomic commands.** A command either completes fully or leaves the document unchanged, including when the solver rejects a change halfway.

## Single API

The library has one entry point: a session that takes a complete AutoCAD-style command in one call and applies it as one undoable step. The library does not ask questions. The CAD app handles the step-by-step input (prompts, clicks, Enter, Escape) and sends the finished command.

```swift
let session = CADSession(document: doc)   // actor

await session.execute("LINE 0,0 @100,0")  // draws the whole line, one undo step
await session.execute("U")                // reverts it
```

- **One call, one step.** `execute` parses the whole command and applies it as one transaction. It either succeeds completely or changes nothing, and one undo reverts all of it.
- **Command text.** Tokens are separated by spaces. Points are `100,200`, `@50,30` or `@100<45`. Existing geometry is referenced by ID: `#12` for an object, `#12.end`, `#12.mid` or `#12.center` for one of its points. Options are letters (`C` closes). An expression with spaces goes in parentheses: `(pocket_w / 2)`. Example: `L 0,0 @100,0 @0,50 C`.
- **Result.** `execute` returns the changes made, the new revision number and any messages. Bad input returns a message that points at the faulty token, and the document is unchanged.
- **Undo and redo.** Every `execute` is one entry in the undo stack. `undo()` and `redo()` are available as functions and as the commands `U` and `REDO`.
- **Command descriptions.** `session.spec(for: "LINE")` returns the ordered arguments with their prompt text and options. The app uses it to build its step-by-step input without copying command logic. When all arguments are known, the app sends one `execute`.
- **Preview.** `preview("LINE 0,0 @100,0")` returns the shapes the command would make, without changing the document. While the user moves the mouse, the app calls it with the cursor point as the last argument.
- **Reading.** The app draws from an immutable snapshot of the document. Queries return IDs and references the app can put into command text: `pick(at:)`, `select(window:)` and `snap(at:)`. For drawing, `snapshot.renderBatch(...)` gives vertices and index ranges per entity for a GPU canvas (see step 4.4).
- **No other way to write.** There is no public function that edits the document directly.
- **Transcripts.** A list of complete commands fully describes a session. Replaying it on an empty document must give the same document every time, which is how most tests are written.

What the app handles: prompts, Enter and Space to repeat the last command, Escape, autocomplete, command history, clickable options, dynamic input near the cursor, and rubber-banding with `preview`, which also gives the live dimensions to show and type into (step 10.3).

## Data model

The model is our own. It is not DXF and not DWG, but it is shaped so that both can be mapped onto it without loss of anything the library supports, and so that DWG-style features can be added later without changing the file format.

### Decisions

| Question | Decision | Reason |
| --- | --- | --- |
| Is the internal model DXF? | No, our own model | DXF stores finished shapes, not connections or constraints. It cannot hold our constraints in a form other programs read |
| Native file format | JSON | Readable, diffable, easy to version and to test |
| Number type | `Double`, in `simd` types (`SIMD2<Double>`) | Precision for machining, fast vector math |
| Shared points | Connected curves reference the same point ID | Dragging a corner moves both curves, and the solver sees one set of unknowns |
| Polylines | Stored as separate lines and arcs sharing points, plus a path record that remembers the grouping | Each segment can be constrained, and DXF or DWG export can write the polyline back |
| DWG compatibility | Follow the DWG database layout: tables, a model space, block definitions, handles | DWG import and export later becomes a mapping job, not a redesign |
| Unsupported DXF content | Kept as raw records, never silently dropped | Round trips do not lose data, and the import report lists what is not understood |

### Structure of a document

```text
Document
├─ header         schema version, units, tolerances, app and library version
├─ tables         layers, linetypes, text styles, dimension styles, blocks
├─ parameters     named values with units and expressions
├─ modelSpace     points, entities, paths, constraints
└─ extensions     named dictionaries for app data (like DWG named objects)
```

Version 1 has one model space. The structure leaves room for layouts (paper space) later.

### Core types

```swift
import simd

public enum CAD {
    public typealias ID = UInt64     // handle: unique per document, never reused

    public struct Point {
        public var position: SIMD2<Double>
    }

    public enum Curve {
        case point(ID)
        case line(start: ID, end: ID)
        case circle(center: ID, radius: Double)
        case arc(center: ID, start: ID, end: ID, ccw: Bool)
        case spline(fit: [ID], isClosed: Bool)   // smooth curve through its fit points
        case text(Text)                          // TEXT and MTEXT (step 10.2)
        // modeled now, drawn later: ellipse, hatch, insert
        case raw(RawRecord)          // anything not understood, kept for round trip
    }

    public struct Entity {
        public var curve: Curve
        public var layer: ID
        public var color: Color      // by layer, by block, index or true color
        public var linetype: ID?
        public var lineweight: Double?
        public var isVisible = true
        public var isConstruction = false
        public var xdata: [String: JSONValue] = [:]   // per-app extra data, like DWG xdata
    }

    public struct Path {             // an AutoCAD-style polyline
        public var segments: [ID]
        public var isClosed: Bool
    }
}
```

Notes:

- **IDs.** Every object has an ID that stays the same across edits, saves and loads. The document stores the next free ID. IDs are what constraints, paths, CAM profiles and undo refer to.
- **Arcs.** An arc stores its center, start and end points, and direction. The radius is not stored; the solver keeps the start and end equally far from the center. DXF and DWG arcs (center, radius, start angle, end angle) are converted on import.
- **Entity properties.** Layer, color, linetype, lineweight and visibility sit on every entity, as in DWG, even though version 1 tools only use some of them.
- **Layers.** A layer has a name, color, linetype, lineweight and flags (hidden, frozen, locked). Layer `0` always exists.
- **Blocks.** A block definition holds its own entities. An insert entity places one with position, rotation and scale. Blocks are modeled in the file format from the start; the first release only explodes them on DXF import.
- **Construction geometry** is flagged on the entity and never exported to CAM.

### Constraints and parameters

Constraints are stored in the model, not in the entities, and refer to IDs.

- **Geometric:** coincident, horizontal, vertical, parallel, perpendicular, tangent, concentric, equal, midpoint, symmetric, collinear, fixed.
- **Dimensions:** distance, horizontal, vertical, angle, radius, diameter. Each is driving (controls geometry) or driven (reports it), and stores where its label sits.
- **Parameters:** named values with units and expressions, such as `stock_w = 300 mm` and `pocket_w = stock_w - 2 * margin`. Cycles are rejected.

#### Global parameters

Besides the parameters stored in a document, the session holds a list of **global parameters** that belong to the user and are used by every command line. This is infrastructure only: there is no parameter table in the app yet.

- **API:** `CADSession.setParameter(_:)`, `removeParameter(named:)`, `setParameters(_:)`, `globalParameters`, `evaluate(_:)`, `saveParameters()` and `loadParameters(json:)`. The model type is `CAD.GlobalParameters`. A change that would leave the list invalid (bad name, expression that does not evaluate, wrong kind of value for the unit, a cycle, removing a parameter that another one uses) throws and changes nothing. Parameters are not part of the document, not undone and make no revision.
- **Expressions:** numbers with an optional unit (`mm`, `in`, `deg`, `rad`), parameter names, `pi`, `+ - * / ^` and parentheses. Values are lengths (kept in mm), angles (kept in degrees) or plain numbers. Adding needs the same kind on both sides (`margin + 5mm`, not `margin + 5`); a length times a length is refused. A plain number in a parameter takes the unit of the parameter.
- **Command line:** wherever a command takes a length, angle, number or integer, a parameter name or an expression may be typed instead: `CIRCLE 0,0 pocket_w/2`, `ARC C 0,0 50 0 tilt`, `POLYGON sides 0,0 I 50`. The parts of a point may be expressions too: `LINE 0,0 @stock_w,margin*2`, `@margin<tilt`. Expressions with spaces go in parentheses: `(pocket_w / 4 + 5mm)`. A command option such as `C` or `D` wins over a parameter with the same name. The command uses the value at the moment it runs; the drawing keeps no link to a global parameter. The drawing's own parameters (step 9.4) can be used the same way, and hide a global parameter with the same name.
- **File:** a separate JSON file, `{"format": "StratumCAD.parameters", "schemaVersion": 1, "parameters": [{"name", "unit", "expression"}]}`, written and read by `CAD.JSON.encode(_:)` and `CAD.JSON.decodeParameters(_:)`. A file from a newer schema is refused; a file that breaks the rules is refused as a whole.

Imported geometry starts with no constraints. Constraints and parameters are written to DXF only as optional extra data that other programs ignore, and are not exported to DWG in version 1.

## Native file (JSON)

Everything is saved to one JSON file. Plain geometry is saved as values, and references use IDs.

```json
{
  "format": "StratumCAD",
  "schemaVersion": 1,
  "units": "mm",
  "tolerances": { "join": 0.001, "curve": 0.01 },
  "tables": {
    "layers": [{ "id": 1, "name": "0", "color": 7, "frozen": false }]
  },
  "parameters": [{ "name": "stock_w", "expression": "300 mm" }],
  "modelSpace": {
    "nextID": 10,
    "points": [{ "id": 2, "p": [0, 0] }, { "id": 3, "p": [100, 0] }],
    "entities": [{ "id": 4, "type": "line", "start": 2, "end": 3, "layer": 1 }],
    "constraints": [{ "id": 5, "type": "horizontal", "refs": [4] }]
  }
}
```

Rules:

- **Versioned.** `schemaVersion` is checked on load. Older files are migrated; files from a newer version are refused with a clear message, not half-read.
- **Deterministic.** Keys and arrays are written in a fixed order, so the same document always produces the same text and diffs stay small.
- **Lossless numbers.** `Double` values round-trip exactly.
- **Unknown data is kept.** Fields and records the loader does not know are preserved and written back.
- **Round-trip test.** Save, load and save again must give identical files. This runs on every reference document.
- **Embeddable.** The document can be nested inside another app's job file.
- **Size.** Large documents can be written compressed; this is a storage option, not a different format.

## Parametric solver

The constraint solver is the largest technical risk and is tried early, in a track that runs in parallel with the first phases (see the solver track in the implementation steps).

### Solver behavior

- Reports remaining degrees of freedom and marks each entity as under-constrained or fully constrained.
- Refuses a constraint or value that conflicts, names the conflicting set, and leaves the document unchanged.
- Starts from the current geometry, so shapes do not flip to a mirrored solution after a small edit.
- Solves only the connected group that changed.
- Supports dragging under-constrained geometry with live solving.

Version 1 has no 3D feature timeline. History is undo and redo, and design changes go through parameters and dimensions.

### Build or buy

| Option | License | What it means for this app |
| --- | --- | --- |
| [SolveSpace library](https://solvespace.com/library.pl) | GPLv3, commercial license on request | A closed-source app needs the commercial license |
| [PlaneGCS](https://planegcs.readthedocs.io/en/stable/) (from FreeCAD) | LGPL 2.1 or later | C++ bridge and license obligations to review |
| [Siemens D-Cubed 2D DCM](https://www.siemens.com/en-us/products/plm-components/d-cubed/2d-dcm/) | Commercial component | Mature and widely used; cost to be quoted |
| Own solver in Swift | Ours | Full control; the largest effort and risk |

Recommendation: hide the solver behind a Swift protocol and prototype PlaneGCS first. Have the license checked before shipping, and get a D-Cubed quote for comparison.

## Drawing and editing tools

Commands feel like AutoCAD but produce parametric geometry: what you type or snap becomes constraints and dimensions. Each command is sent whole, previews on request, and commits as one undoable step.

```text
REC 0,0 @120,80
→ 4 lines sharing 4 points, horizontal and vertical constraints,
  corner fixed at origin, driving dimensions 120 and 80
```

### From input to constraints

| Input | Result |
| --- | --- |
| Snap to endpoint, midpoint, center or tangent | Matching constraint |
| Typed length, radius or angle | Driving dimension |
| Expression or parameter name, e.g. `pocket_w/2` | Driving dimension linked to the parameter |
| Typed absolute coordinate | Placement only; the point is fixed only at the origin |
| Free click | No constraint |
| Near-horizontal or near-vertical line | Inferred constraint, shown in preview, can be turned off |

### Input rules

- Coordinates: `100,200` absolute, `@50,30` relative, `@100<45` polar, with no spaces inside. The decimal separator is always a point.
- Command names and aliases are not case sensitive.
- A snap is sent as a reference to existing geometry (`#12.end`), which is how a snap becomes a constraint (see the table above).
- Toolbar, shortcut and command line all end as the same command text, so there is one implementation of each command.

### Selection and snapping

Selection, snapping and hit testing are part of the library, because they decide how the tools feel.

- Window selection (left to right) takes what is fully inside; crossing selection (right to left) takes what it touches.
- Snap priority: endpoint, midpoint, center, intersection, tangent, perpendicular, nearest.
- Pick and snap distances are given in screen pixels by the app, and converted to model units by the library.

### Version 1 commands

| Group | Commands (alias) |
| --- | --- |
| Draw | LINE (L), PLINE (PL), CIRCLE (C), ARC (A), RECTANG (REC), POLYGON (POL), SLOT, GEAR (SPUR), SPLINE (SPL), POINT (PO), TEXT (DT), MTEXT (T, MT) |
| Modify | MOVE (M), COPY (CO), ROTATE (RO), SCALE (SC), MIRROR (MI), ARRAY (AR), OFFSET (O), TRIM (TR), EXTEND (EX), FILLET (F), CHAMFER (CHA), ERASE (E) |
| Parametric | GEOMCONSTRAINT (GC), DIMCONSTRAINT (DCON), DIM, PARAMETERS (PAR), DRAG (DR), CONSTRUCTION, PARAM, PARAMDEL |
| General | UNDO (U), REDO, INFER, ZOOM (Z), PAN (P), DIST (DI), LAYER (LA), LINETYPE (LT), STYLE (ST), CHPROP, IMPORT, EXPORT |

PL contours are stored as separate lines and arcs sharing endpoints, with a path record that keeps them together.

### What modify commands do to constraints

| Command | Policy |
| --- | --- |
| MOVE, ROTATE | Keep constraints inside the selection; ask before removing ones that block the change |
| COPY, MIRROR, ARRAY | Copy internal constraints; MIRROR can add symmetry |
| SCALE | Scale literal dimension values; ask before replacing expressions |
| TRIM, EXTEND | Keep constraints on surviving parts and constrain new endpoints to the boundary |
| OFFSET | Create a linked offset with one editable distance |
| FILLET, CHAMFER | Add tangent or endpoint constraints and a driving size |
| ERASE | Remove constraints and dimensions that reference erased entities |

## Files and interchange

### DXF import

- **Entities:** LINE, ARC, CIRCLE, LWPOLYLINE, POLYLINE, ELLIPSE, SPLINE and block inserts (exploded in version 1).
- **Tables:** layers, linetypes and colors are mapped into the document tables.
- **Conversions:** polyline bulge values become arcs, angles in degrees become radians, and arcs with a flipped extrusion direction (0,0,-1) are mirrored correctly.
- **Cleanup:** join endpoints within tolerance so curves share points, and remove duplicates. Imported geometry starts unconstrained.
- **Import report:** lists everything skipped, kept as raw records, or changed (joined gaps, removed duplicates, exploded blocks, unsupported entities such as TEXT or HATCH). Nothing is dropped silently, since a missing entity can mean a wrong part.
- Units are confirmed on import.

### DXF export

- Geometry, layers, linetypes and colors. Polyline paths are written back as LWPOLYLINE.
- Constraints and parameters are not exported as constraints. They may be written as extra data that other programs ignore.

### DWG (planned)

DWG is a closed format. Reading and writing it needs either a licensed toolkit (for example from the Open Design Alliance) or a converter, and each has license and cost conditions to evaluate when the work starts. The data model is prepared for it:

- Layers, linetypes, text and dimension styles, and block definitions are tables, as in DWG.
- Every object has a handle-like ID and a layer; entities carry color, lineweight and visibility.
- Per-entity extra data and named dictionaries exist, so DWG objects the library does not understand can be kept as raw records.
- DWG stores AutoCAD's own constraint objects. Mapping them to our constraints is not in version 1; geometry comes first.

### Profile contract for CAM

CAM receives clean, oriented profiles with exact lines and arcs, so it can output true arc moves.

| Data | Rule |
| --- | --- |
| Closed loops | Outer counter-clockwise, holes clockwise, nesting stated |
| Open paths | Ordered and directed, for engraving and on-line cuts |
| Circles and points | Kept as such, with center and diameter, for drilling |
| Ellipses and splines | Also supplied as arcs within a stated chord tolerance |
| Identity | Stable profile and segment IDs, so toolpaths survive edits |
| Exclusions | Construction and hidden geometry is never sent |
| Problems | Gaps, self-intersections, duplicates and zero-length segments are reported with their location |

Tool radius and kerf compensation belong to CAM. The CAD OFFSET command is for design geometry.

### Tolerances

All tolerances are named and set in one place, and stored in the document header. Proposed starting values are 0.001 mm for joining points and 0.01 mm for curve approximation, to be checked against machine accuracy.

Text for engraving uses the built-in single-stroke font (step 10.1), so each glyph is cut as open strokes.

## Implementation steps

The order is: foundations, the data model, changes and saving, the command line and single API, and then the first line. After one line works, each later phase adds a group of commands on top of the same machinery. Every step has a test that proves it before the next one starts.

The solver track runs in parallel, because it is the largest risk. It starts once the constraint data types exist (step 1.6), and nothing before phase 9 depends on it.

### Phase 0. Foundations

✅ marks a step that is implemented with its tests written. 🟡 marks a step that is implemented but whose tests have deliberately not been written yet. Nothing has been run on a Swift toolchain yet (run `swift test`).

| Step | Delivers | Done when |
| --- | --- | --- |
| 0.1 ✅ | Package skeleton with the targets Model, Geometry, Commands, JSON and an empty Solver protocol, under the `CAD` namespace | It builds and runs empty tests on macOS and Linux |
| 0.2 ✅ | Named tolerances and `SIMD2<Double>` helpers: distance, equality within tolerance, angle normalization | Unit tests pass, including very large coordinates |
| 0.3 ✅ | IDs: a 64-bit handle, an allocator that never reuses an ID, a saved next-ID counter | Allocation tests pass and the counter survives a copy of the document |

### Phase 1. Data model (data only, no commands)

| Step | Delivers | Done when |
| --- | --- | --- |
| 1.1 ✅ | Tables: layers (layer `0` always exists), colors, linetypes, lineweights | A document starts with layer `0` and rejects removing it |
| 1.2 ✅ | Point table, the line curve, and the entity with its common properties (layer, color, linetype, lineweight, visibility, construction flag, extra data) | A line built in code references two shared points |
| 1.3 ✅ | Circle, arc and point curves, with validity rules (positive radius, arc ends equally far from the center) | Invalid curves are rejected with a clear message |
| 1.4 ✅ | Path records that group segments into a polyline, open or closed | A closed path of lines and arcs is stored and checked for connected ends |
| 1.5 ✅ | Basic geometry on curves: bounds, length, point at parameter, nearest point | Tests pass for each curve type, including tangent and tiny cases |
| 1.6 ✅ | Constraint and dimension data types, stored only (not solved), referring to IDs | A horizontal constraint and a distance dimension can be stored and read back |
| 1.7 ✅ | Parameter data: name, unit, expression text (not evaluated yet) | Parameters can be stored; duplicate names are rejected |
| 1.8 ✅ | The document container (header, tables, parameters, model space) with a validation pass | A document with a dangling reference is rejected, naming the object |

### Phase 2. Changes, undo and saving

| Step | Delivers | Done when |
| --- | --- | --- |
| 2.1 🟡 | The document actor, numbered revisions and immutable snapshots | A snapshot does not change after later edits |
| 2.2 🟡 | Low-level operations (add, remove, set property), each producing a change set and its inverse | Applying an operation and its inverse restores the document exactly |
| 2.3 🟡 | Transactions: several operations as one step, all or nothing, with undo and redo | A failing operation in the middle leaves the document unchanged |
| 2.4 🟡 | JSON writer with fixed key and array order | The same document always produces identical text |
| 2.5 🟡 | JSON reader with schema version check, kept unknown fields, and a clear refusal of newer files | Hand-edited and older test files load; a newer file is refused |
| 2.6 🟡 | Round-trip tests on every reference document | Save, load, save gives identical files |

### Phase 3. Command language and single API

| Step | Delivers | Done when |
| --- | --- | --- |
| 3.1 🟡 | Command text parsing: tokens, points (`100,200`, `@50,30`, `@100<45`), numbers with a decimal point, inch input, option letters, references (`#12`, `#12.end`), expressions in parentheses | Table-driven parser tests pass; bad input reports the faulty token |
| 3.2 🟡 | The session, with `execute` and its result type (changes, revision, messages) | An unknown command returns a message and leaves the document unchanged |
| 3.3 🟡 | Command protocol and registry: names, aliases, case-insensitive lookup, and argument descriptions for `spec(for:)` | A test command is registered and run by name and by alias, and `spec` lists its arguments |
| 3.4 🟡 | Each `execute` as one transaction, with undo and redo as functions and as the commands `U` and `REDO` | A command that fails halfway leaves nothing behind; undo reverts the whole command |
| 3.5 🟡 | `preview`: the shapes a command would make, without changing the document | The preview equals the geometry the command then creates, and the document revision does not change |
| 3.6 🟡 | Transcript replay harness: a list of complete commands, compared with a stored JSON file | A transcript on an empty document gives the expected JSON |

### Phase 4. The first line

| Step | Delivers | Done when |
| --- | --- | --- |
| 4.1 🟡 | LINE with absolute, relative and polar points; several points make several segments sharing points; `C` closes | `L 0,0 @100,0` gives one line and two points |
| 4.2 🟡 | Undo, redo and preview for LINE | `U` reverts all segments of one command; `preview` returns them |
| 4.3 🟡 | The whole path through the API: execute, undo, redo, save, load | The line survives a reload and the transcript test is added to the suite |
| 4.4 🟡 | Render batch: `snapshot.renderBatch(visible:pixelSize:origin:entities:)` returns `Float` vertices (relative to `origin`), indices, per-entity runs (ID, layer, color, linetype, lineweight, index range) and standalone points, ready for a Metal buffer | A document with a line gives the expected vertices and one run carrying the entity ID; `preview` returns the same type; a command's change set tells which runs to rebuild |

Steps 4.1 to 4.4 are implemented, with their tests deliberately not written yet (🟡). In 4.4 only points and lines are drawn; circles are flattened from step 5.1 and arcs from step 5.2. The first milestone is reached at step 4.3. Step 4.4 lets the app draw the result on its canvas. All later phases only add commands and queries.

### Phase 5. More shapes

Each step adds the command, its preview, its undo behavior, its flattening into the render batch (arcs and circles become short segments, with the chord error kept under about a quarter of a pixel at the current zoom), and a transcript test that also saves and loads.

| Step | Delivers |
| --- | --- |
| 5.1 🟡 | POINT and CIRCLE (center and radius, center and diameter, two points, three points) |
| 5.2 🟡 | ARC (three points, start-center-end) |
| 5.3 🟡 | RECTANG (two corners, typed width and height) |
| 5.4 🟡 | POLYGON (center and radius, inscribed or circumscribed) |
| 5.5 🟡 | PLINE (lines and arcs, close, path record) |
| 5.6 🟡 | SLOT (center to center, overall) |
| 5.7 🟡 | SPLINE (fit points, open or closed) |
| 5.8 🟡 | GEAR (external spur gear: module, teeth, pressure angle, profile shift, backlash, bore) |

Shapes are drawn without constraints in this phase. Inferred constraints came with step 9.5 (LINE, RECTANG and CIRCLE, when inference is on).

Step 5.1 is implemented, with its tests deliberately not written yet (🟡). Syntax:

```text
POINT 10,20 @5,0          one POINT object per point, one undo step
CIRCLE 0,0 25             center and radius (alias C)
CIRCLE 0,0 D 50           center and diameter
CIRCLE 2P -25,0 25,0      the two points are the ends of a diameter
CIRCLE 3P 0,0 40,0 0,30   the circle through three points
CIRCLE #12.end 10         a center given as a reference is shared, not copied
```

2P and 3P store only the new center and the radius, not the points typed. Circles are flattened in the render batch with a segment count that is a multiple of four, so the quadrant points are vertices. `CAD.Primitive.flattened(maxError:)` handles circles and arcs. The demo has a Points and Circles group, and its Point and Circle mouse tools send POINT and CIRCLE.

Step 5.2 is implemented, with its tests deliberately not written yet (🟡). It was then extended with the other usual ways to draw an arc. Syntax:

```text
ARC -40,0 0,40 40,0           three points: start, a point on the arc, end (alias A)
ARC 40,0 C 0,0 0,40           start, center, end: counter-clockwise from the start
ARC 40,0 C 0,0 A 90           start, center, included angle
ARC C 0,0 40,0 0,40           center, start, end
ARC C 0,0 40,0 A 90           center, start, included angle
ARC C 0,0 40 30 120           center, radius, start angle, end angle (degrees)
ARC C 0,0 40 30 A 90          center, radius, start angle, included angle
ARC -40,0 E 40,0 A 90         start, end, included angle
ARC -40,0 E 40,0 R 50         start, end, radius
ARC #4.start 0,30 #4.end      start and end on existing points: shared, not copied
```

Angles are in degrees, counter-clockwise from +X. An included angle is positive counter-clockwise and negative clockwise, and must be less than a full turn. The forms with an end point and the forms with two angles run counter-clockwise from the start; with start, end and radius a positive radius gives the arc of less than half a circle and a negative radius the longer one.

An arc stores its center, start and end points; the second point of the three-point form is not stored. Where the end point only gives a direction (start, center, end), a new end point is placed on the circle; an existing end point is not moved and must already be on the circle. The demo has an Arcs group, and its Arc mouse tool takes three clicks in one of three modes (3 points, start-center-end, center-start-end).

Step 5.3 is implemented, with its tests deliberately not written yet (🟡). Syntax:

```text
REC 0,0 120,80            two opposite corners (alias for RECTANG)
REC 0,0 @120,80           the second corner relative to the first
REC 0,0 D 120 80          one corner, width along X, height along Y; a negative size flips the direction
REC #4.start #4.end       corners given as references are shared, not copied
```

A rectangle is four lines sharing four points, like a closed `LINE`, with no path record. Its sides are along the X and Y axes. The demo has a Rectangles group, and its Rectangle mouse tool now sends RECTANG.

Step 5.4 is implemented, with its tests deliberately not written yet (🟡). Syntax:

```text
POL 6 0,0 I 30            number of sides, center, I (corners on the circle), radius
POLYGON 6 0,0 C 30        C: the sides touch the circle
POL 5 0,0 I 0,40          the radius as a point: the first corner (I) or the middle of the first side (C)
POL 6 0,0 I #4.end        a corner given as a reference is shared, not copied
```

There are 3 to 1024 sides. A polygon is that many lines sharing that many points, like a closed `LINE`, with no path record, and its center is not stored. A typed radius sets no rotation, so one side is horizontal at the bottom; a radius point sets the rotation. The demo has a Polygons group, and its Polygon mouse tool now sends POLYGON, with a Circumscribed toggle.

Step 5.5 is implemented, with its tests deliberately not written yet (🟡). Syntax:

```text
PL 0,0 @40,0 @0,30            two lines, an open path
PL 0,0 40,0 40,30 0,30 C      four lines, closed
PL 0,0 @40,0 A @30,30 L @0,30 line, then A: an arc tangent to the line, then L: a line again
PL -40,0 A S 0,30 40,0        S second end: an arc through a second point
PL 0,0 A CE 0,20 20,20        CE center end: counter-clockwise around a center
PL -40,0 A A 90 0,40          A angle end: included angle, positive counter-clockwise
PL -40,0 A R 40 0,40          R radius end: counter-clockwise, negative radius is the longer arc
PL 0,0 A D 90 -30,30          D degrees end: the arc leaves in the given direction
PL #4.end @0,30               the first segment starts on an existing point: shared, not copied
```

The command starts in line mode: each point makes a straight segment from the previous one. `A` switches to arc mode and `L` back to line mode. In arc mode a plain point makes an arc tangent to the previous segment; the other forms are an option letter followed by its values. Without a previous segment the tangent is +X. `C` closes the polyline, with a line in line mode and with an arc tangent to the last segment in arc mode. Closing needs two segments, and with only two one of them must be an arc, so `PL 0,0 40,0 C` is refused. A last point on the first point without `C` is refused too, and so is a segment of zero length.

The polyline is stored as separate lines and arcs sharing their end points, like `LINE` and `ARC` would make them, plus one path record with the segments in order and the closed flag (`CAD.Path`). Each arc has its center as a point of its own; a center typed as a reference is shared. IDs come out in a fixed order: the points of the polyline, the centers of its arcs, its segments, then the path. `createdIDs` lists the segments and then the path. One command is one undo step. Unlike `RECTANG` and `POLYGON`, which make no path record, a `PLINE` is one object for later commands (offset, DXF export as LWPOLYLINE). The demo has a Polylines group, and its Polyline mouse tool sends PLINE, with a Tangent arcs toggle for the segments clicked next.

Step 5.6 is implemented, with its tests deliberately not written yet (🟡). It offers two of the slot types of Fusion 360. Syntax:

```text
SLOT C 0,0 60,0 20            center to center: the centers of the two end arcs, then the width
SLOT 0,0 @60<30 20            without a type word, center to center is the default
SLOT O -10,0 70,0 20          overall: the outermost ends of the slot, then the width
SLOT C #3.center #5.center 20 centers given as references are shared, not copied
```

Center to center makes a slot one width longer than its points are apart. Overall makes a slot exactly as long as its points are apart, so the distance must be greater than the width (otherwise it is a circle). The width is a length with an optional unit. A slot is two lines and two counter-clockwise half circles that share four corner points, with one closed path record, like a closed `PLINE`. The two arc centers are points of their own; the axis is not stored. IDs come out in a fixed order: four corners (starting on the right of the first center), the two centers, the segments (first line, second arc, second line, first arc), then the path. `createdIDs` lists the segments and then the path. The demo has a Slots group, and its Slot mouse tool takes two clicks, with the width and an Overall toggle in the panel.

Step 5.7 is implemented, with its tests deliberately not written yet (🟡). It draws a fit point spline, like the one in Fusion 360. Syntax:

```text
SPL 0,0 20,30 50,10 80,40        an open spline through four points
SPL 0,0 30,30 60,0 30,-30 C      closed: the last point joins back to the first with no corner
SPL 0,0 @20,20 @20,-20          relative points are measured from the point before them
SPL #4.end @30,10 @30,-10        starts on an existing point, which the spline shares
```

The curve passes through every fit point, in the order typed. A spline is one entity, `Curve.spline(fit:isClosed:)`, that lists its fit points by ID, so moving a fit point (or a point shared with a line) reshapes it. It makes no path record. An open spline needs two points and a closed one three; two points in a row must not coincide. IDs come out in a fixed order: the new fit points in the order typed, then the spline. `createdIDs` lists the spline. `#n.start` and `#n.end` name the first and last fit point of an open spline, and `#n.mid` the point halfway along the parameter.

Step 5.8 is implemented, with its tests written but not run yet (🟡). It draws an external spur gear with involute teeth. Syntax:

```text
GEAR 2 20 0,0                          module 2, 20 teeth, centered on 0,0
GEAR 2 20 0,0 PA 25                    pressure angle 25 degrees (default 20)
GEAR 2 12 0,0 X 0.3                    profile shift coefficient 0.3 (default 0)
GEAR 2 20 0,0 BACKLASH 0.05 BORE 8     teeth cut 0.05 thinner, with a bore of diameter 8
SPUR 1.5mm 32 #4.center                a center given as a reference is shared, not copied
```

The gear has a full depth tooth (a rack with addendum 1 module and dedendum 1.25 modules, as in ISO 53). With `m` the module, `z` the number of teeth, `x` the profile shift and `alpha` the pressure angle: pitch diameter `d = m z`, outside diameter `da = m (z + 2 + 2x)`, root diameter `df = m (z - 2.5 + 2x)`, base diameter `db = d cos(alpha)`, circular pitch `p = pi m` and tooth thickness on the pitch circle `s = m (pi / 2 + 2 x tan(alpha)) - backlash`. The command prints them. The module is a length, the number of teeth is 6 to 300, `PA` is 5 to 40 degrees, `X` is -2 to 2, `BACKLASH` is how much thinner the teeth are made along the pitch circle (also a way to leave room for a cutter) and `BORE` is the diameter of a hole, drawn as a circle. A gear that would have pointed teeth, no gap at the root or a bore as large as the root circle is refused. A gear with fewer teeth than a rack cutter can cut without undercut still draws, with a note that gives the profile shift that avoids it.

Each flank is an involute of the base circle, a fit point spline through 12 points that are on the curve (within 0.2 % of the module of it); the tip and the bottom of the gaps are arcs; when the root circle is inside the base circle (below about 42 teeth at 20 degrees) a radial line joins them. There is no root fillet. Tooth 0 is centered on the +X direction from the center and the teeth run counter-clockwise. The outline is made of lines, arcs and splines that share their end points, with no path record (a path can't hold a spline), like `POLYGON`. Two gears with the same module and pressure angle mesh when their centers are `m (z1 + z2) / 2` apart, with no profile shift, and the second one (to the right of the first) is turned by `180 + 180 / z2` degrees about its center. IDs come out in a fixed order, described in the comment of `GearCommand`. `createdIDs` lists the segments and the bore. One command is one undo step. The Gear tool of Stratum CNC's 2D CAD takes one click, with the module, teeth and the options in its panel.

The shape is a centripetal Catmull-Rom spline: one cubic piece between each two neighbouring fit points, with the knot spacing set to the square root of the distance. The tangent direction is continuous at every fit point, and unevenly spaced points do not make it loop or overshoot. An open spline leaves its ends as if it went on straight. `CAD.Spline` turns the fit points into cubic Bézier pieces, which gives exact bounds, nearest point and length (32 chords per piece) and flattening for the render batch with the usual chord error. The native file stores `{"type": "spline", "fit": [ids], "closed": bool}`; a `spline` record without a `fit` list (from another program) is still kept as a raw record. Control-point (CV) splines, tangent handles and fit-point tolerance are not part of this step. The demo has a Splines group, and its Spline mouse tool works like Polyline: click fit points, then Finish or Close.

### Phase 6. Selection, snapping and the first modify command

| Step | Delivers | Done when |
| --- | --- | --- |
| 6.1 | Curve intersections: line-line, line-circle, circle-circle, arc cases | Tests pass for tangent, overlapping and near-miss cases |
| 6.2 🟡 | Picking: nearest object to a point within a pixel distance given by the app | The correct object is picked in crowded test drawings |
| 6.3 🟡 | Selection sets: pick, window (fully inside), crossing (touching), add and remove | Window and crossing give different, correct results |
| 6.4 🟡 | Snap engine: endpoint, midpoint, center, intersection, perpendicular, tangent, nearest, with priority | A hover query returns the right snap and marker type |
| 6.5 🟡 | Object and point references in command text (`#12`, `#12.end`, `#12.mid`), and the queries the app uses to turn a click into one | `ERASE #12 #15` runs, and a `snap(at:)` result can be used in a command |
| 6.6 🟡 | ERASE | Erased objects are gone, shared points still used elsewhere stay, undo restores all |

Step 6.2 is implemented, with its tests deliberately not written yet (🟡). It is a query on a snapshot and never changes the document:

```swift
let hit = await session.pick(at: cursor, aperture: 6, pixelSize: 0.2)   // CAD.PickHit?
hit?.reference                                                           // "#12", ready for command text
let all = await session.pickCandidates(at: cursor, aperture: 6, pixelSize: 0.2)
```

`aperture` is the pick distance in screen pixels (default `CAD.defaultPickAperture`, 6) and `pixelSize` is the model units per pixel of the app's view, so the library converts the distance and the same 6 pixels reach further when the drawing is zoomed out. The same queries exist on `CAD.Snapshot` (`pick`, `pickCandidates`) and, in model units, on `CAD.Document` (`pick(at:aperture:)`, `pickCandidates(at:aperture:)`). A `CAD.PickHit` has the entity ID, the nearest point on it, the distance in model units, and the parameter of that point.

Rules: the nearest object within the distance wins, and `pickCandidates` lists every object within it, nearest first, so the app can cycle through them when the user clicks again on the same spot. A circle or arc is picked on its curve, never on its inside, and an arc only where it is (the rest of its circle is not drawn). A POINT object is picked at its position and a spline on its curve. Hidden objects and objects on a hidden or frozen layer are not picked, because they are not drawn; objects on a locked layer and construction geometry are. Raw records and curves with a missing point are not picked. Objects at the same distance, within the join tolerance (two lines at a corner, two lines lying over each other, a point on a line), come out with the highest ID first, which is the object made last and drawn on top. A distance of zero finds only what is exactly under the point; a negative distance, or a pixel size that is not a positive finite number, finds nothing.

The demo has a Picking group: each demo draws a crowded or tricky drawing with ordinary commands, lists probe points, and shows the library's answer for each one (a ring of the pick distance and a line to the object found, with the answers in the panel). The Pick toggle in the canvas panel does the same live: the nearest object under the mouse turns cyan, and a click lists the object, its nearest point and all candidates.

Step 6.3 is implemented, with its tests deliberately not written yet (🟡). The queries read a snapshot and never change the document:

```swift
let ids = await session.select(window: a, b, mode: .window)     // fully inside the rectangle with corners a and b
let ids = await session.select(window: a, b, mode: .crossing)   // inside it, or touching it
let ids = await session.select(dragFrom: a, to: b)              // left to right is a window, right to left is crossing

var selection = CAD.Selection()
selection.apply(ids, .add)                                       // .replace, .add, .remove or .toggle
selection.apply(await session.pick(at: p), .replace)            // a pick; nothing found clears when replacing
selection.references                                             // "#12 #15", ready for command text
```

A window takes an object when all of it is inside the rectangle; an object lying on a side counts as inside (join tolerance). A crossing selection takes an object that is inside, or touches the rectangle anywhere. Both are exact for lines and points, and curves are tested as short segments whose chords stay within the join tolerance of the curve, so a circle around the rectangle, or a circle whose bounding box only meets a corner, is not taken. Objects are left out as in picking: hidden ones, ones on a hidden or frozen layer, and ones the library cannot draw; locked layers and construction geometry are included. Results are in ascending ID order. The rectangle can be given with its corners in any order. The same queries exist on `CAD.Snapshot` and, as `select(box:mode:)` with a `CAD.Bounds`, on `CAD.Document`.

`CAD.Selection` is a set of IDs that belongs to the app: it has no undo step and no revision. `apply` combines a result with the set (a pick that finds nothing does nothing unless replacing, so a missed click does not lose a selection by accident), and `pruned(in:)` drops IDs that no longer exist after an erase or an undo.

The demo has a Selection group: each demo draws a drawing twice, with a window over one copy and a crossing box over the same part of the other, and lists the objects each box took (drawn in the colour of the box: blue for a window, green dashed for crossing). The Select toggle in the canvas panel does it live: click an object, or click empty space twice for a rectangle, with Replace, Add, Remove and Toggle for combining; selected objects are drawn in light blue.

Step 6.4 is implemented, with its tests deliberately not written yet (🟡). It is a query on a snapshot and never changes the document:

```swift
let snap = await session.snap(at: cursor, aperture: 10, pixelSize: 0.2)                   // CAD.SnapResult?
let snap = await session.snap(at: cursor, pixelSize: 0.2, from: lastPoint, kinds: [.endpoint, .tangent])
snap?.kind        // .endpoint, .midpoint, .center, .intersection, .tangent, .perpendicular or .nearest
snap?.reference   // "#12.end", "#12.mid", "#12.center" (or "#12" for a POINT object); nil for the other kinds
```

The kinds are `CAD.SnapKind`, in priority order: endpoint, midpoint, center, intersection, tangent, perpendicular, nearest. The kind is the marker type the app draws (a square, a triangle, a circle, an X, a circle on a line, a right angle, an hourglass). `aperture` is the snap distance in screen pixels (default `CAD.defaultSnapAperture`, 10) and `pixelSize` the model units per pixel, as for picking. `snapCandidates` lists every snap within reach, best first; `kinds` limits the search to the running snaps the user has on; the same queries exist on `CAD.Snapshot` and, in model units, on `CAD.Document`.

A `CAD.SnapResult` has the kind, the point, the distance in model units, the object (`entity`, and `otherEntity` for an intersection), the `pointID` of the existing model point the snap is on (an end or a center), and the `reference` above. Passing the reference or the point ID to a command is how a snap becomes a connection: the command shares the point instead of copying it (command text with these references is step 6.5).

Rules: when several snaps are within reach, the first kind in the priority order wins, even when a later kind is nearer; within a kind, the nearer one, then the one with the highest ID. The same kind at the same place (two lines that meet at a corner) is one snap. Endpoints are the ends of lines, arcs and open splines, and the position of a POINT object; midpoints are the middle of lines and arcs and the halfway parameter of splines (`#n.mid`); centers are those of circles and arcs, found even when the arc itself is out of reach. Intersections come from the curve intersections of step 6.1, so intersections with a spline are not covered yet, and POINT objects do not make intersections. Tangent and perpendicular snaps need `from`, the point the user is drawing from: a tangent snap is where a line from there touches a circle or arc (two points, one when `from` is on the curve, none when it is inside), and a perpendicular snap is the foot of a perpendicular on a line (only when it falls on the segment) or on a circle or arc (the two points on the line through the center, for an arc only where the arc is). Splines give endpoints, midpoints and nearest points. Nearest is the closest point on any curve. The same objects are left out as in picking.

The demo has a Snapping group: each demo draws shapes with ordinary commands, lists cursor positions (some with a point to draw from, some with limited kinds) and shows the library's answer for each one: a ring around the cursor, the marker of the snap that was found and its reference in the panel. The Snap toggle in the canvas panel does the same live, with a menu of the running snaps; a click lists the snaps in reach and sets the point that tangent and perpendicular snaps are measured from.

Step 6.5 is implemented, with its tests deliberately not written yet (🟡). The references themselves came with the commands (`#12`, `#12.start`, `#12.end`, `#12.mid`, `#12.center`, and `#12` for a POINT object, shared and not copied); this step adds the queries that turn a click into one, and `ERASE`, which the done-when asks for. The queries read a snapshot and never change the document:

```swift
let start = await session.commandPoint(at: click, pixelSize: 0.2)         // "#4.end", or "x,y" when nothing names the spot
await session.execute("LINE \(start) @30<45")                              // shares the point

let ref = await session.pointReference(at: click, pixelSize: 0.2)         // CAD.ClickReference?: the best snap, as text
let obj = await session.objectReference(at: click, pixelSize: 0.2)        // CAD.ClickReference?: the picked object, "#12"
await session.execute("ERASE \(obj?.text ?? "")")

let here = try await session.resolve("#12.end")                           // ResolvedPoint: its position and point ID
snap.commandText                                                          // a CAD.SnapResult as command text
```

`pointReference` is for a point argument: it takes the best snap within `aperture` screen pixels (same arguments as `snap(at:)`) and gives its `reference` when it has one, else its coordinates (intersection, tangent, perpendicular and nearest name nothing in the model). It is nil when nothing is in reach; `commandPoint` then gives the coordinates of the click itself, so it always returns text. `objectReference` is for an object argument and takes the pick (`pick(at:)`) as `#12`. A `CAD.ClickReference` has the `text`, the `point`, the `entity` (and `otherEntity` for an intersection), the `pointID` of the model point it is on, the `source` (`.snap(kind)` or `.object`) and `isReference`, which is true when the text names something in the model and false when it is coordinates. Coordinates are written with up to four decimals, which is far inside the join tolerance. The same queries exist on `CAD.Snapshot`; `Reference(text:)` and `reference.text` convert between a `Reference` and its text, and `CAD.Selection.references` gives `#12 #15` for a selection.

```text
ERASE #12 #15             two objects, one undo step (alias E)
ERASE #12                 a segment of a polyline or slot takes the whole path
```

`ERASE` takes whole objects by reference. A point of an object (`#12.end`), a bare point, and an ID that is neither an object nor a constraint are refused, pointing at the token, and when any reference is wrong nothing is erased. A path is one object: naming its path record, or any one of its segments, removes the path record and all of its segments. `RECTANG` and `POLYGON` make no path record, so each of their lines is its own object. Points that no remaining object uses go with the objects that used them (a circle's center, the loose end of a line); a point that a remaining object still uses stays, so erasing one of two lines that meet leaves the corner on the other. Constraints and dimensions that refer to anything removed are removed too. An object on a locked layer is not erased. Naming an object twice erases it once. One command is one undo step, and undo restores the objects, their points, paths and constraints. The ERASE rules of step 6.6 are in place; step 6.6 remains to be checked with its tests.

The demo has a References group. In Clicks Become References each demo click is turned into text by the library and used in a command that is previewed, not run: new geometry in orange, objects that ERASE would remove in red, and the text and the command in the panel. The other demos run `ERASE` (shared points, a rectangle side against a whole slot, undo and redo, and refused references). The Snap tool in the canvas panel now also lists the command text of a click.

Step 6.6 is implemented, with its tests deliberately not written yet (🟡). `ERASE` was made in step 6.5, whose done-when needs it; its syntax and rules are described there. This step checks them against shared points and undo with a demo: a point that a remaining object still uses stays, however many of the objects that used it are erased one by one, and goes with the last one; a polyline or slot goes whole; the constraints that refer to erased objects or points go too (nothing makes constraints before phase 9, so that rule has no demo yet); and one `ERASE`, however many objects it names, is one undo step that restores the objects, their points, paths and constraints. The demo has Shared Points (Erase), where lines, circles, a spline and a POINT object share points and are erased one at a time, and Erase Everything, Undo.

### Phase 7. Modify commands

Ordered from easiest to hardest. Each has a transcript test with undo.

| Step | Commands |
| --- | --- |
| 7.1 🟡 | MOVE, COPY |
| 7.2 🟡 | ROTATE, SCALE, MIRROR |
| 7.3 🟡 | OFFSET |
| 7.4 🟡 | TRIM, EXTEND |
| 7.5 🟡 | FILLET, CHAMFER |

Step 7.1 is implemented, with its tests deliberately not written yet (🟡). Both commands take the objects as leading `#12` references (a polyline or slot is taken whole when any one of its segments is named, as in ERASE), then a base point, then the second point (COPY takes one or more):

```text
MOVE #4 #6 0,0 @30,10         from the base point to the second point; @ is measured from the base point
M #11 #11.center 80,40
COPY #4 #6 0,0 @30,10         one copy
CO #11 0,0 @50,0 @100,0      two copies, each second point measured from the base point
```

A point can be written `#12.end` or `#12` for a POINT object. The objects are the leading bare references, but the last two arguments are always the points, so `MOVE #4 #12 #13` moves #4 from the point of the POINT object #12 to that of #13; to start from a point of a line, write `#12.start` or coordinates. MOVE by a zero distance is refused. Both refuse objects on a locked layer and raw records, and both are one undo step.

MOVE changes the positions of the points the objects use. Objects moved together keep their shared points. A point that an object that is not moved also uses is not dragged along: the moved objects get a copy of it, so they come away from the others instead of stretching them (the alternative, dragging the others, would silently change objects the user did not select). COPY gives the copies points of their own, so a copy is not joined to anything the original was joined to, while objects copied together keep sharing. Copies keep the layer, color, linetype, lineweight and flags; a copied polyline gets its own path record. `createdIDs` lists the new entities and paths. The constraint policy in the table above (keep or ask for MOVE, copy internal constraints for COPY) arrives with phase 9, when constraints can exist.

Moving a point is recorded as a change of the point, not of the entities that use it, so `ChangeSet.entitiesToRebuild(in:)` (and the preview of a command) now also includes every entity that uses a moved point. An app that redraws from `changedEntityIDs` alone would miss moved geometry.

The demo has a Modify group: moving objects, a path and shared points, undo, copying one and several times, copy and shared points, and a click demo that turns a click on an object and a snap into the text of a previewed MOVE or COPY. The title bar of the demo has Move and Copy tools that use them with the mouse: they work on the selection (with nothing selected, clicks choose the objects, and Return ends the choice), the base point and the second points are clicks turned into command text by the library (`#11.center`, or coordinates when nothing is in reach), the command is previewed in orange while the mouse moves, and Move runs at its second click while Copy takes second points until Return or a right click.

Step 7.2 is implemented, with its tests deliberately not written yet (🟡). The three commands take the objects as leading `#12` references, as MOVE and COPY do (a polyline or slot is taken whole when any one of its segments is named):

```text
ROTATE #4 #6 0,0 30           about the base point, by an angle in degrees, positive counter-clockwise
RO #11 #11.center -90
SCALE #4 #6 0,0 1.5           about the base point, which stays where it is; the factor is above zero
SC #11 #11.center 0.5
MIRROR #4 #6 0,0 0,50         across the line through two points; the originals stay
MI #11 #4.start #4.end E      with E at the end, the originals are reflected where they are
```

ROTATE and SCALE refuse a change that does nothing (a whole turn, a factor of 1), and SCALE refuses a factor of zero or less. MIRROR refuses two points that are the same. All refuse objects on a locked layer and raw records, and all are one undo step.

ROTATE, SCALE and MIRROR with `E` change the positions of the points the objects use, exactly as MOVE does, and a point that an object that is not changed also uses is copied instead of dragged. A circle stores its radius, so SCALE multiplies it; the radius of an arc is the distance between its points, so it follows them. A reflection runs every arc the other way round: the mirrored arc keeps its start and end points and its `ccw` flag turns over, which is what keeps the image the image of the original. MIRROR without `E` makes new objects like COPY does: points of their own, the same layer, color, linetype and lineweight, a path record for each copied polyline, and `createdIDs` listing the new entities and paths. The constraint rules in the table above (keep, copy, or add symmetry) arrive with phase 9.

MOVE and COPY share this code with the new commands now: a `PlaneTransform` says where each point goes, and the objects are either changed in place or copied through it.

`ARRAY` (`AR`) makes copies of objects in a grid or around a center. It takes the objects as leading `#12` references, then a type:

```text
ARRAY #4 #6 RECT 3 4 10 20    3 rows and 4 columns, 10 between rows (along Y), 20 between columns (along X)
AR #11 POLAR 0,0 6            6 items in all, over a full circle about 0,0
AR #11 POLAR #4.center 5 90   5 items in all, over 90 degrees counter-clockwise (negative: clockwise)
AR #11 POLAR 0,0 8 360 N      the items go round the center but are not turned
```

The original stays where it is and is the first item, so RECT 3 4 adds 11 copies and POLAR 6 adds 5. A negative distance in RECT runs down or to the left. POLAR over a full circle divides it into as many steps as there are items; over a smaller angle the last item stands at the end of the angle. With `N` (or `NOROTATE`) the middle of the box around the objects goes round the center and the objects keep their direction. ARRAY refuses a grid of 1 by 1, a distance of zero between rows or columns that exist, a polar array of fewer than 2 items, an angle of zero or beyond 360 degrees either way, and more than 10000 items. The copies are made as COPY makes them (points of their own, the layer and style of the original, a path record for each copied polyline, `createdIDs` listing the new entities and paths), the whole array is one undo step, and locked layers and raw records are refused. It reuses `PlaneTransform`, so there is no geometry code of its own: each copy is one translation (RECT) or one rotation about the center (POLAR). An app only builds the command text, as for every other tool.

The demo's Modify group has Rotate, Rotate a Path, Rotate Shared Points, Scale, Scale a Path, Mirror, Mirror Arcs (the arc runs the other way round), Mirror and Erase Originals, Rotate, Scale, Mirror, Undo, and Bad Input.

Step 7.3 is implemented, with its tests deliberately not written yet (🟡). `OFFSET` takes a distance, one object and a point on the side to offset to:

```text
OFFSET 10 #4 30,5             a line, 10 away, on the side of the point 30,5
O 8 #3 0,0                    a circle: a point inside makes it smaller, outside larger
OFFSET 5 #6 30,20             a polyline or slot (any one segment names it)
```

The distance is a length above zero. The side point must not be on the object, nor in line with a line. A line moves sideways. A circle and an arc keep their center and change their radius, and an offset that takes the radius to zero or below is refused. A path of lines and arcs (`PLINE`, `SLOT`) is offset segment by segment and the neighbours are joined: where the offset segments already meet (the path is smooth there, as at tangent arcs) they stay joined, and at a corner they are cut back or extended to where they meet (a mitre). A closed path gives a closed path. The side of a path is the side of its nearest segment, as seen when travelling along the path. An offset that would turn a segment back on itself is refused, for example a rectangle 20 high offset inwards by 15. An offset that crosses itself somewhere other than at a corner is not detected yet. Points and splines are refused, since the offset of a spline is not a spline.

The copy has points of its own, the same layer, color, linetype and lineweight, and a path record when a path was offset. IDs come out in a fixed order: the points of the new path, the centers of its arcs, its segments, then the path. `createdIDs` lists the new entities and the path. The link to the original, with one editable distance, arrives with phase 9, when constraints can exist. One `OFFSET` is one undo step.

The demo's Modify group has Offset a Line, a Circle, an Arc, a Polyline, a Closed Polyline, Tangent Arcs and a Slot, Offset and Undo, and Bad Input (Offset).

Step 7.4 is implemented, with its tests deliberately not written yet (🟡). Both commands take the boundary edges as leading `#12` references, then the object, then a point; the last leading reference is the object, so the edges are the ones before it:

```text
TRIM #4 #6 #9 30,5            edges #4 and #6, object #9: the part of #9 nearest to 30,5 goes
TR #9 30,5                    no edges named: every other drawn object is an edge
TRIM #4 #9 30,5 #10 5,5       two objects, each with its own point
EXTEND #4 #6 #9 55,0          the end of #9 nearest to 55,0 runs on to the first edge it meets
EX #9 55,0                    no edges named
```

The point is a position, written as coordinates or as `#12.end`; a bare `#12` after an object would be read as one more object. With no edges named, every line, circle and arc that is drawn is an edge (not hidden, and not on a hidden or frozen layer); edges that are named are used even when hidden or locked, since an edge is not changed. A path named by one of its segments gives all of its segments as edges. An object is never an edge for itself. Points, splines and raw records are refused as edges when named, and left out when every object is an edge; splines are not covered because intersections with a spline are not (step 6.1). The edges are taken from the document as it is when each object is worked on, so objects in one command are changed one after the other.

TRIM cuts out the part of the object nearest to the point. The part runs between the nearest crossings with the edges on each side of the point, or to the end of the object where there is no crossing on that side; a crossing at the very end of the object (within the join tolerance) does not count. A line or arc that loses an end part gets a new end point on the edge. A part between two crossings leaves two pieces: the first keeps the object and its ID, the second is a new object with the same layer, color, linetype, lineweight and flags, and `createdIDs` lists it. A circle needs two crossings and becomes the arc that is left, running counter-clockwise from the crossing after the part to the crossing before it; the center point stays. An object that crosses no edge is refused. Where an edge runs over the object (collinear lines, arcs on one circle) the ends of the shared stretch count as crossings.

EXTEND lengthens the end of a line or arc that is nearest to the point. A line goes on in a straight line; an arc goes on round its own circle, in the direction it runs, and never past the start it began from. Both stop at the first edge they meet. The edge is not extended itself: it must be where the object arrives, so a line edge that is too short is not reached. An edge that the end already touches is passed over, and the end goes on to the next one. The new end of an arc is put on its circle. An end with no edge in its way is refused.

EXTEND refuses a circle, which has no ends. Both refuse points, splines, raw records, the segments of a polyline or slot (a path is one object, and changing one of its segments would break the path record; TRIM and EXTEND of paths are not covered yet) and objects on a locked layer. The ends that are made are new points: an old end point that no object and no constraint uses any more is removed, and one that another object shares stays with that object, so nothing else is dragged along (the corner of a rectangle stays where it is for the neighbouring side). IDs come out in a fixed order: the new points in the order along the object (for a trimmed circle, the start of the arc and then its end), then the new piece of a split. Several objects in one command are done in the order typed, and a failure anywhere changes nothing. One command is one undo step. The constraint policy in the table above (keep what is on the surviving parts, constrain the new ends to the boundary) arrives with phase 9, when constraints can exist.

The demo's Modify group has Trim the Ends and the Middle of a Line, Trim with All Objects as Edges, Trim and Shared Points, Trim a Circle and an Arc, Extend a Line and an Arc, Extend and Shared Points, Trim, Extend, Undo, and Bad Input (Trim, Extend).

Step 7.5 is implemented, with its tests deliberately not written yet (🟡). Both commands work on two lines, each followed by a point (coordinates or `#12.end`) on the part of it that stays:

```text
FILLET 10 #4 20,0 #6 60,30    radius 10 between lines #4 and #6
F 0 #4 20,0 #6 60,30          radius 0: a sharp corner
CHAMFER 8 #4 20,0 #6 60,30    8 from the corner along each line
CHA 12 6 #4 20,0 #6 60,30     12 along the first line, 6 along the second
```

The corner is where the two lines cross when they are taken as infinite, so the lines may cross, meet, or fall short of each other. The two points choose which of the four parts stay. Each line is cut back or extended to where the arc touches it (FILLET) or to its distance from the corner (CHAMFER). The radius or distance is 0 or more; with radius 0, or two distances of 0, nothing is added and both lines end at the crossing, in one new point that they share. A distance of 0 for one line only starts the chamfer at the corner on that line.

FILLET adds the short arc that is tangent to both lines, with its center inside the angle between the kept parts, and its direction chosen so that it runs from the first line to the second. CHAMFER adds a line between the two new ends. The new object takes the layer, color, linetype, lineweight and flags of the first line, and `createdIDs` lists it. A line whose kept part ends before the new corner starts is refused ("too short"), and so are an arc or chamfer shorter than the join tolerance, parallel lines, a point on the corner itself, the same line twice, locked layers, and anything that is not a line: arcs, circles and splines are not covered yet, nor are the segments of a polyline or slot (a path is one object, and changing a segment would break its path record).

The ends that change are new points; an old end that no object and no constraint uses any more is removed, and one that another object shares stays with it (rounding a corner of a rectangle removes the corner point, as both lines move off it). IDs come out in a fixed order: for FILLET the point where the arc touches the first line, the point on the second, the center, then the arc; for CHAMFER the new end of the first line, of the second, then the chamfer. One command is one undo step. The constraint policy in the table above (tangent or endpoint constraints and a driving size) arrives with phase 9.

The demo's Modify group has Fillet, Fillet a Rectangle, Fillet and Extend, Fillet with Radius 0, Chamfer, Fillet, Chamfer, Undo, and Bad Input (Fillet, Chamfer).

### Phase 8. Layers and properties

| Step | Delivers |
| --- | --- |
| 8.1 ✅ | LAYER: create, rename, set current, color, hide, freeze, lock; hidden and frozen layers are not drawn, locked layers cannot be edited |
| 8.2 ✅ | Changing the layer, color, linetype and lineweight of a selection |
| 8.3 ✅ | CONSTRUCTION: flag objects as construction geometry |

Phase 8 is implemented, with its tests written and run (`LayerCommandTests`).

Step 8.1. `LAYER` (`LA`) does one thing per command, and each command is one undo step:

```text
LAYER NEW walls holes         two new layers: colour 7, continuous, default lineweight
LAYER MAKE walls              makes walls current, creating it when it does not exist
LAYER SET walls               makes walls current: new objects are drawn on it
LAYER RENAME walls outline
LAYER COLOR 1 walls holes     1 to 255, red, yellow, green, cyan, blue, magenta, white, or "#FF8000"
LAYER LTYPE dashed walls      a linetype made with LINETYPE, or CONTINUOUS
LAYER LWEIGHT 0.35 walls      in mm, or DEFAULT
LAYER OFF walls               hidden (ON shows it again)
LAYER FREEZE walls            not drawn either (THAW undoes it)
LAYER LOCK walls              its objects cannot be changed (UNLOCK undoes it)
LAYER DELETE walls
```

Layer names are not case sensitive and may not contain `< > / \ " : ; ? * | , =` or a backquote; a name with spaces goes in quotes (`"Outer walls"`), and layer `0` is written `0`. The actions that take several names change all of them or, when one is refused, none. A name that already exists, a layer that does not, `BYLAYER` as a layer colour and an unknown linetype are refused, pointing at the token.

The current layer is stored in the header (`Header.currentLayer`, nil for layer `0`, like AutoCAD's CLAYER) and saved as `"currentLayer": id` at the top of the native file when it is not layer `0`; `Document.currentLayerID` gives it, and validation refuses a current layer that does not exist. Every drawing command (LINE, POINT, CIRCLE, ARC, RECTANG, POLYGON, PLINE, SLOT, SPLINE, GEAR) draws on it; modify commands keep the layer of the objects they start from. A frozen layer cannot be made current and the current layer cannot be frozen; it can be turned off (the message says new objects will not be seen) and locked (as in AutoCAD, drawing on a locked layer is allowed; changing what is on it is not). DELETE refuses layer `0`, the current layer and a layer that objects are on (the message names the first one); RENAME refuses layer `0`.

Hidden and frozen layers are not drawn, picked, selected or snapped to, and objects on them are not edges for TRIM and EXTEND unless named. Objects on a locked layer are refused by ERASE, MOVE, COPY, ROTATE, SCALE, MIRROR, ARRAY, OFFSET, TRIM, EXTEND, FILLET, CHAMFER, CHPROP and CONSTRUCTION; they can still be picked, snapped to and used as edges. A change to a layer puts the layer in the change set, and `entitiesToRebuild(in:)` returns every object on it.

`LINETYPE` (`LT`) makes linetypes for layers and objects to use: `LINETYPE NEW dashed 10 -5` (positive dash, negative gap, 0 dot, in the drawing unit and kept in mm) and `LINETYPE DELETE dashed`, which is refused while a layer or an object uses it. A layer with no linetype is continuous, so CONTINUOUS, BYLAYER and BYBLOCK are reserved names.

Step 8.2. `CHPROP` takes the objects as leading `#12` references (a polyline or slot whole when any one of its segments is named), then one or more properties, each once:

```text
CHPROP #4 #6 LAYER walls                         to the layer walls (LA)
CHPROP #4 COLOR 1 LWEIGHT 0.5                    a colour (C) and a lineweight in mm (LW) of its own
CHPROP #4 C "#FF8000" LT dashed                  a true colour in quotes, and a linetype (LT)
CHPROP #4 C BYLAYER LT BYLAYER LW BYLAYER        back to the properties of the layer
```

Colours are those of LAYER plus BYLAYER and BYBLOCK. A lineweight is in mm whatever the drawing unit, from 0 to 10. Objects on a locked layer are refused; objects may be moved onto a locked, hidden or frozen layer. Only objects whose properties really change are changed, and a command that changes nothing succeeds with a message and makes no revision. One command is one undo step. The render batch already resolves "by layer" colour, linetype and lineweight per run.

Step 8.3. `CONSTRUCTION` flags objects as construction geometry:

```text
CONSTRUCTION #4 #6        toggles: all become construction, or all normal when all already were
CONSTRUCTION ON #4 #6     construction
CONSTRUCTION OFF #4       normal again
```

A polyline or slot is taken whole; objects on a locked layer are refused; one command is one undo step. Construction geometry is marked on its render batch runs (`isConstruction`), so the app draws it in its own style, and it will never be sent to CAM (phase 12). It can still be picked, selected, snapped to and used as an edge.

The demo has a Layers group: Current Layer, Hide and Freeze, Lock a Layer, Change Properties, Construction Geometry (drawn dashed), Rename and Delete Layers, and Bad Input (Layers).

### Phase 9. Constraints and parameters

Needs the solver chosen in the solver track.

| Step | Delivers | Done when |
| --- | --- | --- |
| 9.1 ✅ | Solver connected behind the protocol, reporting degrees of freedom and conflicts | A conflicting constraint is refused, names the set, and changes nothing |
| 9.2 ✅ | GEOMCONSTRAINT for each geometric constraint | Each constraint solves and survives save and load |
| 9.3 ✅ | DIMCONSTRAINT: driving and driven dimensions | Editing a dimension value moves the geometry |
| 9.4 ✅ | Expression parser and parameter evaluation, with cycle rejection | `pocket_w = stock_w - 2 * margin` updates when `stock_w` changes |
| 9.5 ✅ | Inferred constraints from snaps and typed values, shown in the preview and switchable | `REC` with typed sizes gives the constraints shown in "From input to constraints" |
| 9.6 ✅ | The constraint policies for the modify commands (see the table above) | Each modify command keeps or removes constraints as that table says |
| 9.7 ✅ | Dragging with live solving | A drag update meets the time budget below |

Step 9.1 is implemented, with its tests written and run (`SolverTests`).

The solver sits behind `ConstraintSolver` (step S.1, in the `CADSolver` target):

```swift
public protocol ConstraintSolver: Sendable {
    func solve(_ document: CAD.Document, previous: CAD.Document?, changed: Set<CAD.ID>?, held: Set<CAD.ID>) throws -> CAD.SolveResult
    func analyze(_ document: CAD.Document) -> CAD.ConstraintAnalysis
}
```

A solver never edits the document. `solve` returns new point positions, circle radii and driven dimension values (`CAD.SolveResult`), and the session applies them as operations of the running command's transaction. They belong to the command's undo step, the preview shows them, and a refusal throws before anything is committed. `CADSession(solver:)` takes any implementation; the default is `CAD.NewtonSolver`, written in Swift, so the library has no C++ dependency yet. PlaneGCS (S.2) can be put behind the same protocol later, and the choice (S.4) is still open.

After every command that touches constrained geometry (points or entities added or changed, or constraints added or changed), the session solves:

- **Groups.** Unknowns are point coordinates and circle radii; every arc adds one equation (its ends are equally far from its center). Constraints connect unknowns into groups, and only the groups that the command touched are solved.
- **Smallest move.** A damped Newton method (Levenberg–Marquardt) with the minimum-norm step starts from the current geometry, so shapes move as little as they can and do not flip. What the command has just placed (moved points, a circle whose radius changed) is held first; only when the constraints cannot be met that way is it moved too. A horizontal constraint on a line from 0,0 to 100,10 moves both ends by 5.
- **Fixed.** FIXED holds points (and a circle's radius, and an arc's start and end direction) where they were before the command, so a command cannot move fixed geometry.
- **Driven dimensions** are measured after the solve, and their stored values are updated.
- **Conflicts.** When the constraints cannot all be met, the command is refused with `CAD.SolverError` of kind `.conflicting`, and the document is unchanged. The set is found by adding the constraints oldest first until they fail (the last one added is the culprit), then dropping every earlier constraint that the conflict does not need, so it is a smallest set. Constraints in the same group that have nothing to do with the conflict are left out. The message names the set ("the constraints #8, #9 and #10 conflict ..."), and `CommandResult.conflicts` lists the IDs.
- **Redundancy.** A constraint that only repeats what others already fix (a second horizontal, a horizontal on two points that are already fixed level) is refused as `.redundant`, naming it and the constraints it repeats. It is found from the rank of the Jacobian at the solution, as in Fusion 360, where such a constraint would over-constrain the sketch.
- **Unsupported.** A constraint on a path, a spline, a raw record or the wrong kind of curve (parallel with a circle) is refused as `.unsupported` when it is added or changed. One that is loaded from a file is listed in the analysis and not solved.

| Constraint | References | Equations |
| --- | --- | --- |
| coincident | two points; a point and a line (on the infinite line), circle or arc | 2; 1 |
| horizontal, vertical | a line (its angle, to the nearer direction, so it cannot shrink to nothing), or two points (y or x equal) | 1 |
| parallel, perpendicular | two lines | 1 (the angle between them, to the nearer of 0 or 180, or of 90 or -90 degrees) |
| tangent | a line and a circle or arc (on the side it is on now); two circles or arcs (outside or inside, whichever is nearer now) | 1 |
| concentric | two circles or arcs | 2 |
| equal | two lines (length), or two circles or arcs (radius) | 1 |
| midpoint | a point and a line | 2 |
| symmetric | two points and a line | 2 |
| collinear | two lines | 2 |
| fixed | a point, line, circle or arc | 2 per point (+1 radius; an arc: center, start and the direction of its end) |
| distance | a line; two points; a point and a line | 1 |
| horizontalDistance, verticalDistance | a line, or two points (signed: second minus first) | 1 |
| angle | two lines (signed, radians, from the first to the second) | 1 |
| radius, diameter | a circle or arc | 1 |

`session.constraintAnalysis()` (or `snapshot.constraintAnalysis()`) gives `CAD.ConstraintAnalysis`. It has the degrees of freedom of the whole document: 2 per point and 1 per circle radius, less the rank of the equations, so a free rectangle has 8, one with horizontal and vertical sides has 4, and with a fixed corner and a width and height it has 0. It also has the status of every entity (`.fullyConstrained` when none of its points or its radius can move), the groups with their constraints, entities and degrees of freedom, and the unsupported constraints. An entity is fully constrained when each of its unknowns lies in the row space of the Jacobian.

Step 9.1 was checked with a test-only command that stores any constraint; GEOMCONSTRAINT (step 9.2) and DIMCONSTRAINT (step 9.3) are the commands for users. Without constraints nothing changes: the solve step returns at once. Since step 9.6 the modify commands follow the policies of "What modify commands do to constraints".


Step 9.2 is implemented, with its tests written and run (`GeomConstraintTests`). `GEOMCONSTRAINT` (`GC`) adds one geometric constraint per command, as one undo step:

```text
GC HORIZONTAL #4                  a line (H); or two points: GC H #4.start #9.end
GC VERTICAL #4                    a line (V), or two points
GC PARALLEL #4 #7                 two lines (PA)
GC PERPENDICULAR #4 #7            two lines (P)
GC TANGENT #4 #9                  a line and a circle or arc, or two circles or arcs (T)
GC COINCIDENT #4.end #7.start     two points, or a point and a line, circle or arc it lies on (C)
GC CONCENTRIC #9 #12              two circles or arcs (CON)
GC COLLINEAR #4 #7                two lines on one infinite line (COL)
GC SYMMETRIC #4.end #7.end #10    two points, symmetric about a line (S)
GC EQUAL #4 #7                    two lines (length), or two circles or arcs (radius) (E)
GC MIDPOINT #12 #4                a point at the middle of a line (MID)
GC FIX #4.start                   a point, line, circle or arc stays where it is (F)
```

Points are written `#4.start`, `#4.end`, `#9.center`, or `#12` for a POINT object, and are stored as the ID of the model point. `.mid` is not a point of the model, so it is refused with a hint to use MIDPOINT. Lines, circles and arcs are stored by their entity ID, and a segment of a polyline or slot is named by its own ID. A polyline path, a spline (constrain its fit points instead), a raw record, the wrong kinds of reference for the type (each type lists what it takes), an object named twice, and two references to what is already one shared point are refused, pointing at the token. Objects on a locked layer, and points that such objects use, cannot be constrained, because constraining moves them.

After the constraint is stored, the solver of step 9.1 moves the geometry as little as it can: a line made horizontal turns about its middle, and circles made tangent to a fixed line move onto it. A constraint that conflicts is refused, naming the smallest set it conflicts with ("the constraints #8 and #10 conflict"). So is one that would over-constrain the geometry by fixing something already fixed (a second HORIZONTAL, a HORIZONTAL on a line that PARALLEL already holds level, or FIX on a whole line that is already horizontal). In both cases nothing changes. ERASE removes the constraints of what it erases, and undo removes a constraint together with the moves it caused. Constraints are saved in the native file as `{"id", "type", "refs"}` and come back unchanged; the tests save, load and save again for each type, and check the geometry still meets it. Constraints are not drawn yet; the app can list them from the snapshot.

The demo has a Constraints group: Horizontal and Vertical (a loose quadrilateral becomes a rectangle), Parallel and Perpendicular, Tangent, Coincident and Concentric, Symmetric, Equal, Midpoint, Fix (MOVE cannot move the fixed corner), and Conflicts.

Step 9.3 is implemented, with its tests written and run (`DimConstraintTests`). `DIMCONSTRAINT` (`DCON`) adds a dimension, or edits one, as one undo step:

```text
DCON ALIGNED #4 50                length of a line (A); or two points, or a point and a line
DCON HORIZONTAL #4 120            horizontal distance across a line, or between two points (H)
DCON VERTICAL #4.start #9.end 80  vertical distance (V)
DCON ANGULAR #4 #7 30             angle between two lines, in degrees (AN)
DCON RADIUS #9 10                 radius of a circle or arc (R)
DCON DIAMETER #9 20               diameter of a circle or arc (D)
DCON R #9                         no value: the size the geometry has now
DCON A #4 DRIVEN                  a driven (reference) dimension: it reports, and never moves anything
DCON A #4 50 AT 100,20            places the label

DCON EDIT #12 60                  a new value: the geometry moves to match it (E)
DCON EDIT #12 DRIVEN              makes a dimension driven; DRIVING makes it drive again
DCON EDIT #12 AT 100,30           moves the label
ERASE #12                         removes the dimension; the geometry stays where it is
```

After the type come the references (read as in GEOMCONSTRAINT, with the same refusals and the same rule for locked layers), then, all optional and in this order, the value, `DRIVEN` or `DRIVING`, and `AT` with a label point. The kinds stored are those of the model: `distance`, `horizontalDistance`, `verticalDistance`, `angle`, `radius` and `diameter`.

- **Values.** A length takes a unit (`2in`) or the drawing unit, and may be a parameter or an expression (`w`, `w/3`); an angle is in degrees, at most 180, and is stored in radians. A value that uses the drawing's own parameters keeps its expression and follows them (step 9.4); any other value is read once and the dimension keeps the number. Without a value the dimension takes the size the geometry has now (`CAD.DimensionMeasure.value(of:in:)`, which measures without solving), so nothing moves. An aligned distance, a radius and a diameter must be more than 0.
- **Direction.** Horizontal and vertical distances and angles are signed in the model (second minus first, counterclockwise from the first line). A typed value is positive and takes the sign the geometry has, so `DCON H #4 120` on a line drawn right to left keeps it right to left, and an angle keeps opening the way it does; a negative value turns it round.
- **Driving** dimensions are equations for the solver of step 9.1: the geometry moves as little as it can to match, FIX holds what is fixed, and a dimension that conflicts with others or only repeats them (a second length on the same line, a diameter on a circle whose radius is already set) is refused, naming the constraints concerned, and nothing changes.
- **Driven** dimensions take no value (one given with DRIVEN is refused), never conflict, and are measured again after every command, so they follow the geometry. They may be added to geometry on a locked layer.
- **Editing.** `DCON EDIT #12` with a value, `DRIVEN`/`DRIVING` or `AT` changes the dimension with `setConstraint`; the solver then moves the geometry, and one undo brings back the old value and the old geometry. A driven dimension given a value is refused with a hint to add `DRIVING`; making a dimension drive keeps the size measured now unless a value is given. EDIT on anything that is not a dimension, including a geometric constraint, is refused. Editing a driving dimension of geometry on a locked layer is refused.
- **Erasing.** `ERASE #12` now also takes constraints and dimensions by ID, and removes only them ("Erased 1 constraint"); the geometry stays where it is.

Dimensions are saved in the native file with their value, driving flag and label position, and come back unchanged; the tests save, load, save again and then edit the loaded dimension. They are not drawn yet; the app can list them from the snapshot.

The demo has a Dimensions group: Plate Sized by Dimensions (a rectangle sized and then resized by editing its dimensions), Angle, Radius, Diameter, Spacing, Driving and Driven, Units and Parameters, and Bad Input.

Step 9.4 is implemented, with its tests written and run (`DocumentParametersTests`, and `ConstraintParameterTests` for the model). The expression parser and the evaluation with cycle rejection already served the global parameters; this step gives the drawing its own parameters, evaluated with the same rules and saved in its file, and lets dimensions follow them. `PARAMETERS` (`PAR`) changes them, each command one undo step:

```text
PARAMETERS SET stock_w 300mm                   adds a parameter, or replaces it (S)
PAR SET margin 10mm
PAR SET pocket_w (stock_w - 2 * margin)        an expression with spaces goes in parentheses
PAR SET pocket_w stock_w-2*margin              the same, without spaces
PAR DELETE margin                              removes it (D); refused while something uses it
PAR LIST                                       names, values and expressions (L)

DCON A #6 pocket_w                             a dimension that follows pocket_w
DCON EDIT #15 (stock_w / 2)                    follows an expression instead
DCON EDIT #15 150                              a number: the dimension no longer follows anything
```

- **Evaluation.** `CAD.ParameterTable.values()` and `Document.parameterValues()` evaluate the drawing's parameters with the rules of the global ones (`CAD.ParameterEvaluation`, shared by both): valid and unique names that are not a unit or `pi`, expressions that evaluate, the kind of value the unit asks for, and no parameter that depends on itself, directly or through others ("parameters depend on each other in a circle: a -> b -> a"). The unit follows the value as for `PARAM`: a length is kept in millimetres, an angle in degrees, and a plain number takes the unit the parameter has (none for a new one). The expression is kept as typed, so `pocket_w` follows `stock_w`.
- **Self-contained.** The drawing's parameters may use each other and `pi`, never a global parameter, so a file always has what it needs; a global name is refused with a hint to add it to the drawing. On the command line both can be used, and a drawing parameter hides a global one with the same name.
- **Dimensions follow.** A driving dimension whose value uses the drawing's parameters (`pocket_w`, `w/2`, `(stock_w - 2 * margin)`) keeps the expression in `Dimension.expression`. Mixing in a global parameter is refused; a value with only numbers or global parameters is read once, as before. A plain number in a length is in the drawing unit, in an angle in degrees. After every command that adds, changes or removes a parameter, every driving dimension with an expression gets the value its expression now gives (keeping the sign it has, so the geometry keeps its direction), and the solver moves the geometry, in the same transaction: `PAR SET stock_w 400mm` changes `pocket_w`, its dimensions and the geometry in one undo step. The message names what follows ("stock_w = 400 mm; pocket_w, dimension #15 follow"). A new value that a dimension cannot take (0 or less for a length, radius or diameter, more than 180° for an angle, an angle for a length), or that the other constraints cannot meet, is refused and nothing changes. Giving a dimension a number, or making it driven, ends the link.
- **Delete.** A parameter that other parameters or dimensions use is refused, naming them; ERASE the dimension or change the parameters first.
- **File.** Parameters are saved as `{"name", "unit", "expression"}` and dimensions with their `expression`. Validation (on every commit and on load) evaluates the parameters and every dimension expression, so a file with a circle of parameters, an unknown name or a wrong kind is refused as a whole. A save, load and save gives the same text, and the loaded drawing still follows its parameters.

The global parameters stay as they were: values for typing, kept by the app in their own file, with no link from the drawing. Changing one never moves anything.

The demo has a Drawing Parameters group: Plate Follows Its Parameters (a plate and pocket fully dimensioned with parameters; changing the stock width and the margin resizes and moves the pocket), Arm Length and Angle, Holes and Pitch (`pitch = hole_d * 4`), and Bad Input (a circle of parameters, a global name, deleting parameters in use, values a dimension cannot take, and `PAR LIST`).

Step 9.5 is implemented, with its tests written and run (`InferenceTests`). A drawing command proposes constraints from the way its input was given (`CommandOutput.inferred`, each an `InferredConstraint` with its source), and the session adds the ones its `InferenceOptions` allow, after the command and before the solver, in the same transaction:

```text
REC 0,0 @120,80
Rectangle: width 120, height 80
Inferred: #10 fixed, #11 horizontal, #12 vertical, #13 horizontal, #14 vertical,
          #15 horizontal distance 120, #16 vertical distance 80
```

| Input | Inferred | Source |
| --- | --- | --- |
| `REC` | the bottom and top sides horizontal, the others vertical | alignment |
| `REC 0,0 @120,80`, `REC 0,0 D 120 80` | horizontal distance on the first side, vertical distance on the second (signed, so `D -30 20` keeps its direction) | dimension |
| `LINE ... @dx,dy` | horizontal distance dx and vertical distance dy; a zero part makes the line vertical or horizontal instead | dimension, alignment |
| `LINE ... @d<angle` | the length d; at a multiple of 90 degrees also horizontal or vertical | dimension, alignment |
| `LINE` between absolute points or snaps | horizontal or vertical when the line is within the tolerance (1 degree by default) of the axis; the solver straightens it | alignment |
| `CIRCLE 0,0 25`, `CIRCLE 0,0 D 50` | radius or diameter (the 2P and 3P forms infer nothing) | dimension |
| a new point typed as absolute `0,0` | FIX on that point; other absolute coordinates only place | origin |
| a point snapped to `#12.mid` of a line | MIDPOINT of the new point and the line | snap |
| `#12.start`, `#12.end`, `#12.center` | nothing more: the point is shared, which already joins the objects | |
| a size from the drawing's parameters (`D w h`, `@w,h/2`, `hole_d/2`) | the dimension follows the expression (step 9.4); global parameters and numbers are kept as numbers | dimension |

- **Never a failure.** Inferred constraints are tried together; when they cannot all hold with the constraints already in the document (a line drawn between two points that are already level), they are added one at a time in the order above and those the solver refuses as conflicting or redundant are left out. The command itself still succeeds.
- **Shown.** `CommandResult.inferred` and `PreviewResult.inferred` list them as `InferredItem` (ID, source, constraint), and both add an `Inferred: ...` message. The preview gives the same IDs the command will give, so an app can show the constraints while the command is being entered, and let the user switch kinds off before committing. Undo removes them with the command.
- **Switchable.** `INFER` (or `CADSession.setInference(_:)`, `inferenceOptions`, `CADSession(inference:)`) is session state, like `PARAM`: no revision, no undo step.

```text
INFER                       shows the settings
INFER ON                    infer constraints (OFF: none)
INFER DIMENSIONS OFF        one kind: SNAPS (S), DIMENSIONS (D), ORIGIN (O) or ALIGNMENT (A)
INFER TOLERANCE 2           alignment tolerance in degrees, 0 to 10 (T)
```

- **Off by default.** Scripts that number objects by hand would see the constraint IDs in between, so the library leaves inference off; since step 9.6 the modify commands keep constraints, so an app can turn it on with `INFER ON` or `CADSession(inference: .on)`.
- **Not yet.** ARC, PLINE, POLYGON, SLOT, SPLINE and GEAR infer nothing yet, and there is no snap to a tangent or a nearest point in command text, so those rows of "From input to constraints" wait for the commands that make them.

The demo has an Inferred Constraints group: Rectangle From Typed Sizes (the example above, then its inferred dimensions edited), Typed and Nearly Straight Lines, Midpoint Snap, Sizes From Parameters, and Switching Inference.

Step 9.6 is implemented, with its tests written and run (`ModifyPolicyTests`). The library asks no questions, so "ask before" means: the command is refused, naming the constraints concerned, and nothing changes, unless it ends with `RELEASE` (`REL`), which removes them (or, for SCALE, replaces the expressions by numbers). The message says what was released or removed.

```text
GC FIX #4.start
MOVE #4 0,0 @20,30
#7 (fixed) holds the objects where they are, so they cannot be moved; nothing was changed. Add RELEASE at the end to remove it
MOVE #4 0,0 @20,30 RELEASE
Moved 1 object by 20,30; released #7 (fixed)
```

| Command | What happens to constraints |
| --- | --- |
| MOVE, ROTATE, MIRROR with `E` | Constraints inside the selection (all their references selected) go along. A constraint that is read the other way round after the change is rewritten: a signed horizontal or vertical distance or an angle takes its new sign, and a quarter turn makes HORIZONTAL into VERTICAL and a horizontal distance into a vertical one. A constraint blocks the change when the solver cannot keep the changed points where the change put them with it; blocking constraints are named, or removed with `RELEASE`. A constraint to an object that can follow (a coincident end of a free line) does not block: that object is dragged along. |
| SCALE | As MOVE, and the values of length dimensions inside the selection (distances, radii, diameters) are multiplied by the factor. A driving dimension that follows the drawing's parameters would become a number, so SCALE is refused until `RELEASE`. |
| COPY, ARRAY, MIRROR | Each copy gets copies of the constraints inside the selection that hold on it, read the other way round when needed; FIXED is not copied, so copies can be placed. A polar array turns horizontal copies at a quarter turn vertical and drops them at other angles. `MIRROR ... S` holds each point of the image SYMMETRIC to its original about a line drawn along the mirror line (there must be one), and each copied circle EQUAL to its original, instead of copying the constraints, so the image follows the original. |
| TRIM, EXTEND | Each new end is held on its edge with COINCIDENT. Constraints on the object that still hold stay; those that no longer hold (a length that was cut) are removed and named. The two pieces of a split line stay COLLINEAR, and the second piece gets copies of the original's constraints that hold on it. |
| OFFSET | Each new line is PARALLEL to its original, each new arc or circle CONCENTRIC with its original, and one driving DISTANCE from the start of the first new line to the line it copies holds the offset, so editing it moves the offset. A circle or arc on its own gets no distance. |
| FILLET | The arc shares its ends with the lines and gets TANGENT to each line and a driving RADIUS; editing the radius slides the ends along the lines. Constraints on the lines that no longer hold (their lengths) are removed and named. |
| CHAMFER | The chamfer shares its ends with the lines (so they stay joined) and gets a driving ALIGNED distance. Broken constraints are removed as for FILLET. |
| ERASE | Constraints and dimensions that reference erased objects go with them (step 9.3). |

- **Never over-constrained.** Constraints that a command adds (copies, coincidences, tangency, sizes) are tried together and, when the solver refuses them, one at a time, leaving out the ones that are already implied. With both lines of a fillet fixed, the first tangency already decides the arc, so the second tangency and the radius are left out.
- **Checking without solving.** `CAD.ConstraintCheck.holds(_:in:previous:tolerance:)` and `residual(of:in:previous:)` (module CADSolver) say whether a constraint holds on the geometry as it is; the commands use them to tell kept constraints from broken ones. `Invocation.solver` gives commands the session's solver.
- **One step.** Everything a modify command does to constraints is part of its transaction: one undo step, and a refusal leaves the document unchanged.

The demo has a Modify and Constraints group: Move and Release, Rotate (a quarter turn, then a turn that is refused until `RELEASE`), Scale (a number scaled, a parameter that needs `RELEASE`), Copy and Array, Symmetric Mirror, Trim and Extend, and Fillet, Chamfer and Offset (each with its size edited).

Step 9.7 is implemented, with its tests written and run (`DragTests`). Dragging is a command like any other, so it follows the single API: the app previews it while the mouse moves and executes it when the button is released.

```text
DRAG #4.end 60,40         the end of line #4 toward 60,40
DR #12 @10,0              a point (or POINT object), 10 to the right of where it is
DRAG #4 50,0 @10,5        line #4, all its points by the move from 50,0 to 60,5
```

```swift
// While the mouse moves: the live solve, nothing is changed.
let live = await session.preview("DRAG #4.end \(x),\(y)", pixelSize: pixelSize)
// On release: the same geometry, one undo step.
await session.execute("DRAG #4.end \(x),\(y)")
```

- **What moves.** With one point after the reference, the reference is a point of the model (`#12`, `#4.start`, `#4.end`, `#4.center`, a POINT object) and the point is where it is pulled to; a relative point is measured from where it is. With two points the reference is an object and all its points are pulled by the difference. Unlike MOVE, DRAG never takes objects apart: a shared point takes every object that uses it.
- **How it solves.** The solver starts from the geometry as it is, where the constraints hold, and adds equations that hold the dragged points at their targets. The minimum-norm Newton step then moves along what the constraints allow, so a fully sized shape only moves, a free one stretches as little as it can, and a linkage turns. When a target cannot be reached (a fixed point, a line of driving length), the dragged points are put at their targets and the smallest change that meets the constraints takes them back to the nearest place they may be; the message says where they stopped. A drag is never refused because of constraints and removes none. FIXED holds where things are.
- **The same live and on release.** `preview` and `execute` run the same command on the same document, so what the user saw while dragging is what is committed. Each update starts from the document, not from the previous update, so a drag does not drift.
- **Solver protocol.** `ConstraintSolver.drag(_:targets:)` returns the `SolveResult` of a drag, dragged points included. It defaults to nil for solvers that have no drag of their own; DRAG then moves the points and calls `solve` with them held.
- **Time budget.** `testDragUpdateMeetsTheTimeBudget` builds the drawing of the budget, 500 entities with constraints in connected groups of up to 100 (two chains of 16 sized rectangles, one of them fixed, three chains of 25 rectangles with level and upright sides only, and free lines), and times 50 `preview("DRAG ...")` updates from the far corner of each chain. In a release build (`swift test -c release -Xswiftc -enable-testing --filter DragTests`) the mean is about 2 ms and the worst about 8 ms, under the 16 ms budget; a debug build is checked only loosely, as it is many times slower.
- **Solver speed.** To get there, the Newton step keeps the Jacobian as sparse rows and builds `J Jᵀ` only from rows that share a variable, solving the damped system by Cholesky on one flat array. A step that improves the residuals by less than a part in 10¹² ends the iterations. Redundancy is checked only when the constraints of a group changed, not when only points moved.

The demo has a Dragging group: Shared Point, Sized Rectangle Moves, Rectangle Stretches, Out of Reach, Four-Bar Linkage and Drag an Object. The title bar has a Drag tool: click an end or a center, move the mouse to see the constraints solved live (in orange), and click to drop.

### Phase 10. Annotation

| Step | Delivers |
| --- | --- |
| 10.1 🟡 | Text styles and a decision on where font outlines come from |
| 10.2 🟡 | TEXT (single line), then MTEXT |
| 10.3 🟡 | Dimension annotations (linear, aligned, radius, diameter, angle), linked to driving dimensions where they exist; live dimensions while a shape is drawn |

Phase 10 is implemented, with its tests written and run (`AnnotationTests`). It is not yet used by Stratum CNC's 2D CAD, which still draws its own dimension labels (🟡).

Step 10.1. **Fonts.** The library has its own single-stroke font, `CAD.StrokeFont.simplex`, defined as data in `CADGeometry`: every glyph is a few open polylines, so text is drawn with the same lines as the drawing, is the same on every platform (Linux included, no font files, no UI framework), and engraves in one pass of a V-bit, which is what a CNC router does with text. It covers ASCII, °, ±, ×, µ and the diameter sign; any other character is drawn as a box, so it is seen and not lost. Outline (TrueType) fonts are not in version 1: they would come from the app through a provider protocol, since reading them needs CoreText or FreeType, and their outlines would be closed loops for pocketing. A style names its font, and a font the library does not know (from a newer file) is kept and drawn with simplex.

**Styles** are a table, as in DWG: `CAD.TextStyle` has a name, the font, a fixed height (0: each text gives its own), a width factor and an oblique angle. Text without a style uses the built-in `Standard`, which is not stored, so drawings without text styles keep the same file. `Header.currentTextStyle` is the style new text uses.

```text
STYLE NEW label HEIGHT 5 WIDTH 0.8 OBLIQUE 12     (alias ST; FONT simplex is the default)
STYLE EDIT label HEIGHT 0
STYLE SET label                                  new text uses it; STYLE SET STANDARD goes back
STYLE RENAME label labels
STYLE DELETE labels                              refused while text uses it or it is current
```

Step 10.2. Text is the curve `Curve.text(CAD.Text)`: an insertion point (a model point, shared when given as a reference), the content as typed, the height of capitals, the rotation in radians, the style, the justification (`TL` ... `BR`, where bottom is the baseline of the last line) and, for MTEXT, the wrap width and a line spacing factor. The control codes `%%d` (°), `%%p` (±), `%%c` (Ø) and `%%%` are replaced when the text is laid out, and `\P` starts a new line in MTEXT.

```text
TEXT 10,20 5 "Hello world"        insertion point, height, text (aliases DT, DTEXT)
TEXT 10,20 5 30 Slot              rotated 30 degrees; the text is always the last argument
TEXT J MC S label 0,0 "%%c8 H7"   justification and style come before the point
MTEXT 0,50 W 80 H 3.5 J TL R 0 S label LS 1.5 "First line\PSecond line"   (aliases T, MT)
```

- **Arguments.** The numbers between the point and the text of TEXT are the height and then the rotation, so `TEXT 0,0 5 42` writes "42". Without a height, the style's fixed height or 2.5 mm is used; with a fixed height, a single number is the rotation. MTEXT options come after the point, each once, in any order. Text with spaces goes in quotes; a quote cannot be written inside text yet.
- **Layout.** MTEXT wraps between words to stay within W (0 does not wrap); a word longer than W gets a line of its own. `CAD.TextLayout` (`document.textLayout(of:)`) gives the strokes in model coordinates and the turned box around the lines. The render batch draws each text as one run of lines.
- **Editing.** Text is picked anywhere in its box and selected by its box (window: the whole box; crossing: the box touches the rectangle). MOVE, COPY, ARRAY, ROTATE (the text turns), SCALE (height and width grow), MIRROR (the insertion point is mirrored and the text still reads from left to right, as AutoCAD's MIRRTEXT 0) and ERASE work on text, and `#12.start` names its insertion point. OFFSET, TRIM, EXTEND, FILLET, CHAMFER, constraints and snaps do not use text; the solver leaves it out of the degrees of freedom.
- **File.** `{"type": "text" | "mtext", "position", "content", "height", "rotation", "justify", "style"?, "width", "lineSpacing"?}`; text styles as `tables.textStyles` (written only when there are any) and `currentTextStyle` at the top.

Step 10.3. **Annotations.** `CAD.DimensionLayout` lays out a dimension from the geometry it measures (`CAD.DimensionMeasurement`: aligned, horizontal, vertical, radius, diameter, angle, direction) and its label position: extension lines that start a gap away from the geometry and end a little past the dimension line, the dimension line with filled arrows (outside when there is no room), the text above the line reading from left to right or upwards (horizontal for radius, diameter and angle), and for an angle an arc in the quarter the label is in. A label closer to what it measures than two text heights is moved out, so the labels that DIMCONSTRAINT, inference and the modify commands place on the geometry still read. `CAD.DimensionStyle` belongs to the app and is not stored: `.standard` has sizes fixed on screen (text 11 pixels, as Fusion 360 sketches), `.drafting` has ISO sizes in mm. Values are shown in the drawing unit with up to two decimals, `R` before a radius, `Ø` before a diameter, and driven dimensions in parentheses.

```swift
let graphics = snapshot.dimensionGraphics(style: .standard, pixelSize: pixelSize)   // [CAD.DimensionGraphic]
let batch = snapshot.dimensionBatch(style: .standard, pixelSize: pixelSize, origin: origin)
// batch.dimensions: one run per dimension (constraint ID, kind, driving or driven), lines in `indices`,
// filled arrowheads in `triangles`. Entity runs are empty: the drawing comes from renderBatch as before.
let id = snapshot.pickDimension(at: cursor, pixelSize: pixelSize)   // the label or a line under the cursor
```

Every dimension constraint is drawn, driving and driven alike, unless what it refers to is hidden. `DIM` adds the annotation:

```text
DIM #4                        a line: its length; a circle: its diameter; an arc: its radius
DIM #4 #7                     two lines: the angle; two points or a point and a line: the distance
DIM L #4 AT 50,-15            linear: horizontal or vertical, chosen by where the label is (H and V force it)
DIM A #4 / DIM R #9 / DIM D #9 / DIM AN #4 #7
```

**Linked.** When a dimension of the same kind already measures the same objects (a driving dimension made with DIMCONSTRAINT or inferred by REC, or an earlier DIM), DIM uses it and only moves its label when `AT` is given, so there is never a second, conflicting size. Otherwise it adds a driven dimension, which follows the geometry and never moves it (`DCON EDIT #n 120 DRIVING` makes it drive). One command is one undo step.

**Live dimensions.** While a shape is being drawn, `preview` also returns its sizes, as Fusion 360 shows them next to the rubber band: `PreviewResult.liveDimensions` (`CAD.LiveDimension`: a role, the kind, the value, the value as it would be typed, and its graphic) and `liveDimensionBatch`, laid out with `preview(_:pixelSize:origin:dimensionStyle:)`. They are measured on the document the preview made, so they are the sizes `execute` gives.

| Command | Live dimensions (role) |
| --- | --- |
| LINE, PLINE | the segment being drawn: length and angle from +X (`length`, `angle`), or the radius of an arc segment |
| CIRCLE | radius, or diameter with `D` (`radius`, `diameter`) |
| ARC | radius and included angle (`radius`, `sweep`) |
| RECTANG | width and height (`width`, `height`) |
| POLYGON | radius to the first corner, or to the middle of the first side with `C` (`radius`) |
| SLOT | center to center and width (`length`, `width`) |

The role tells the app which value the user can type to fix that size, and the app builds the command text from it, as for every tool: a typed length and angle become `@length<angle`, a width and height `REC p D w h`, a radius or diameter `CIRCLE p r` or `CIRCLE p D d`. A typed value then shows in the preview like any other, and with inference on it becomes a driving dimension (step 9.5). The demo draws the dimensions of the drawing in amber (driven ones grey) and the live dimensions of its drawing tools.

### Phase 11. DXF

| Step | Delivers | Done when |
| --- | --- | --- |
| 11.1 | DXF reader for the basic entities and tables, with unit confirmation | A simple DXF loads and matches the expected JSON |
| 11.2 | Conversions: bulge to arcs, degrees to radians, flipped extrusion direction | Test files with mirrored arcs and bulged polylines import correctly |
| 11.3 | Cleanup: join endpoints within tolerance, remove duplicates, explode blocks | Shared points appear where the file had touching ends |
| 11.4 | Import report and raw records for anything not understood | Nothing is dropped without being listed |
| 11.5 | DXF export, including polyline paths as LWPOLYLINE | Import, export, import again matches within tolerance |

### Phase 12. Profile extraction

| Step | Delivers | Done when |
| --- | --- | --- |
| 12.1 | Closed loops with orientation and nesting, open paths, circles and points | Profiles follow the contract in "Profile contract for CAM" |
| 12.2 | Problem reports: gaps, self-intersections, duplicates, zero-length segments | Each problem is reported with its location |
| 12.3 | Stable profile IDs and change notices | A consumer detects which profiles an edit changed |

### Phase 13. DWG preparation

| Step | Delivers | Done when |
| --- | --- | --- |
| 13.1 | Block definitions and inserts in the model and JSON | A document with blocks round-trips |
| 13.2 | Raw records and named dictionaries kept through save and load | Unknown records survive a round trip |
| 13.3 | DWG route chosen: licensed toolkit or converter | Decision recorded with license and cost |

### Solver track (parallel)

| Step | Delivers | Done when |
| --- | --- | --- |
| S.1 ✅ | Solver protocol agreed against the constraint types from step 1.6 | The protocol compiles with a stub |
| S.2 | Prototype of the first candidate (PlaneGCS) on the target platform | It builds and solves a small test |
| S.3 | A constrained rectangle and a tangent slot solve and drag | Both work with live dragging |
| S.4 | Solver chosen, license checked, D-Cubed quote compared | Decision recorded |

## Testing

- Unit tests for geometry at tangent, coincident and large-coordinate cases.
- Transcript tests: a list of complete commands is replayed on an empty document and the saved JSON is compared with a stored file. Undo and redo are part of the transcript.
- A library of reference documents that must solve to the same result on every build.
- JSON round-trip test on every reference document, and migration tests for each older schema version.
- DXF round trip: import, export, import again; geometry must match within tolerance.
- Render batch tests: flattened arcs stay within the chord error at several zoom levels, and `Float` vertices stay accurate for large coordinates because the origin is subtracted first.
- Proposed budget: a drag update under 16 ms for a drawing with 500 entities and constraints in connected groups of up to 100.

### PARAMDEL

`PARAMDEL name` removes a global parameter, the counterpart of `PARAM name value`. It is handled by the session like `PARAM` (no revision, no undo step) and is refused for a name that does not exist or that other parameters use. An app that lets people edit parameters sends `PARAM` and `PARAMDEL` as commands, so that the changes are part of its command history.

The global parameters are saved by the app in their own file, written by the library (`CAD.JSON.encode(_:)`, `CADSession.saveParameters()`) and given back to it with `CADSession.loadParameters(json:)` when the app starts. The file keeps each parameter's name, unit and whole expression (`stock_w - 2 * margin`), never only its value, so a parameter that depends on another still follows it after the file is loaded. A value typed with `PARAM` is stored as typed; an expression with spaces goes in parentheses.
