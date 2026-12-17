# StratumCAD specification v2

17 December 2026

## Purpose and scope

StratumCAD is a Swift library that adds a parametric 2D CAD section to a CNC app alongside its CAM and controller. It edits like Fusion 360 sketches and takes commands like AutoCAD.

| In version 1 | Not in version 1 |
| --- | --- |
| Sketches with geometric and dimensional constraints | 3D solids and feature modeling |
| Named parameters and expressions | Drafting sheets, plotting, annotation styles |
| AutoCAD-style command line, aliases and coordinate input | Full AutoCAD behavior parity |
| Profile handoff to CAM | Toolpaths, post-processing and machine control |
| DXF import and export, native save | DWG |

Assumptions to confirm:

- The machine works from 2D or 2.5D geometry, and cut depth is set in CAM.
- The app owns the canvas, toolbars and panels. The library owns the model, commands and solver.
- Internal units are millimetres, with inch input and display.

## Architecture and CNC integration

StratumCAD is one Swift package with five targets and no UI framework dependency. The CAD section never talks to the machine controller.

```mermaid
flowchart TD
    UI["CNC app UI<br/>canvas, command line, toolbars, parameter table"]
    subgraph PKG["StratumCAD Swift package"]
        ED["Editing<br/>commands, picking, snaps"]
        DOC["Document<br/>sketches, parameters, undo"]
        SOL["Solver<br/>constraints, dimensions"]
        GEO["Geometry<br/>curves, intersections, offset"]
        IO["IO<br/>native file, DXF"]
    end
    CAM["CAM<br/>toolpaths, post-processor"]
    CTL["Controller<br/>runs the program"]
    UI -->|typed input| ED
    ED --> DOC
    IO --> DOC
    DOC --> SOL
    SOL --> GEO
    DOC -->|profile snapshot| CAM
    CAM --> CTL
```

Rules for the CNC app:

- **Snapshots only.** CAM takes an immutable, numbered revision. Editing a sketch cannot alter a program that is already running.
- **Stale toolpaths are flagged.** When a sketch changes, CAM is told which profiles changed and decides what to recompute.
- **No real-time impact.** Solving and file work run off the controller's threads, at lower priority, and can be cancelled.
- **One owner for changes.** An actor owns the document. Geometry types are `Sendable` values.
- **Portable core.** Only Swift and Foundation in the package, so it can also build for Linux.

## Parametric sketch model and solver

The constraint solver is the core of version 1 and is built or chosen before the command catalogue. A sketch stores intent (entities, constraints, parameters), and coordinates are the solved result.

### What a sketch holds

- **Entities:** point, line, circle, arc in the first release; ellipse and spline later. Each has a stable ID and a construction flag.
- **Shared points:** connected curves reference the same point ID or carry a coincident constraint. One approach is chosen and used everywhere.
- **Geometric constraints:** coincident, horizontal, vertical, parallel, perpendicular, tangent, concentric, equal, midpoint, symmetric, collinear, fixed.
- **Dimensions:** distance, horizontal, vertical, angle, radius, diameter. Each is driving (controls geometry) or driven (reports it).
- **Parameters:** named values with units and expressions, such as `stock_w = 300 mm` and `pocket_w = stock_w - 2 * margin`. Cycles are rejected.

### Solver behavior

- Reports remaining degrees of freedom and marks each entity as under-constrained or fully constrained.
- Refuses a constraint or value that conflicts, names the conflicting set, and leaves the sketch unchanged.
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

## Command line and commands

Commands feel like AutoCAD but produce parametric geometry: what you type or snap becomes constraints and dimensions.

```text
Command: REC
Specify first corner: 0,0
Specify opposite corner: @120,80
→ 4 lines, horizontal and vertical constraints, corner fixed at origin,
  driving dimensions 120 and 80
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

- Coordinates: `100,200` absolute, `@50,30` relative, `@100<45` polar. The decimal separator is always a point.
- Enter or Space accepts or repeats the last command; Escape cancels. Space types a space inside expressions and text.
- Autocomplete, command history, clickable options and dynamic input near the cursor.
- Toolbar, shortcut and command line run the same command implementation.

### Version 1 commands

| Group | Commands (alias) |
| --- | --- |
| Draw | LINE (L), PLINE (PL), CIRCLE (C), ARC (A), RECTANG (REC), POLYGON (POL), SLOT, POINT (PO) |
| Modify | MOVE (M), COPY (CO), ROTATE (RO), SCALE (SC), MIRROR (MI), OFFSET (O), TRIM (TR), EXTEND (EX), FILLET (F), CHAMFER (CHA), ERASE (E) |
| Parametric | GEOMCONSTRAINT, DIMCONSTRAINT, DIM, PARAMETERS, CONSTRUCTION |
| General | UNDO (U), REDO, ZOOM (Z), PAN (P), DIST (DI), LAYER (LA), IMPORT, EXPORT |

PL contours are stored as separate lines and arcs sharing endpoints, so each segment can be constrained.

### What modify commands do to constraints

| Command | Policy |
| --- | --- |
| MOVE, ROTATE | Keep constraints inside the selection; ask before removing ones that block the change |
| COPY, MIRROR | Copy internal constraints; MIRROR can add symmetry |
| SCALE | Scale literal dimension values; ask before replacing expressions |
| TRIM, EXTEND | Keep constraints on surviving parts and constrain new endpoints to the boundary |
| OFFSET | Create a linked offset with one editable distance |
| FILLET, CHAMFER | Add tangent or endpoint constraints and a driving size |
| ERASE | Remove constraints and dimensions that reference erased entities |

## Geometry, files and CAM handoff

CAM receives clean, oriented profiles with exact lines and arcs, so it can output true arc moves.

### Profile contract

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

All tolerances are named and set in one place. Proposed starting values are 0.001 mm for joining points and 0.01 mm for curve approximation, to be checked against machine accuracy.

### Files

- **Native:** one versioned file holding entities, constraints, parameters and layers. It can also be embedded in the app's job file.
- **DXF import:** LINE, ARC, CIRCLE, LWPOLYLINE, POLYLINE, ELLIPSE, SPLINE and block inserts (exploded). Units are confirmed on import.
- **DXF cleanup:** join gaps within tolerance and remove duplicates. Imported geometry starts unconstrained.
- **DXF export:** geometry and layers. Constraints and parameters are not exported.

Text for engraving needs font outlines and comes after version 1.

## Roadmap, testing and open decisions

The first milestone proves the solver, because it is the largest risk.

| Milestone | Delivers | Done when |
| --- | --- | --- |
| 0. Solver spike | Solver behind a protocol, tried on the target platform | A constrained rectangle and tangent slot solve and drag; solver chosen |
| 1. Vertical slice | LINE, document, undo, save and load | `L`, `0,0`, `@100,0` yields a constrained line that survives reload |
| 2. Sketching | Draw commands, snaps, inferred constraints, dimensions | A bracket with holes can be fully constrained |
| 3. Parametric editing | Parameters, expressions, modify commands | Changing one parameter updates the bracket correctly |
| 4. CAM handoff | Profile extraction and change notices | CAM builds a toolpath and detects a later edit |
| 5. Interchange and hardening | DXF, performance, error messages | Real customer DXF files import and machine correctly |

### Testing

- Unit tests for geometry at tangent, coincident and large-coordinate cases.
- A library of reference sketches that must solve to the same result on every build.
- Command transcripts replayed without a UI, including undo and redo.
- Proposed budget: a drag update under 16 ms for a sketch with 500 entities and constraints in connected groups of up to 100.

### Open decisions

- [ ] Which platforms does the CNC app run on (macOS, iPadOS, Linux)?
- [ ] Which UI framework draws the canvas?
- [ ] Which machines: router, mill, laser, plasma or lathe? A lathe changes the sketch plane and profile rules.
- [ ] Is the app closed source? This decides which solvers are usable.
- [ ] What data does the existing CAM module accept today?
- [ ] How large are typical sketches and imported DXF files?
- [ ] How many developers, and is there a target date?
