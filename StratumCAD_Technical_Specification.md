# StratumCAD

## Product, Architecture and Implementation Specification

**Document type:** Technical product specification and development
roadmap\
**Project:** StratumCAD\
**Initial product:** Native 2D CAD sketch editor\
**Long-term direction:** A shared 2D/3D CAD kernel and application\
**Primary implementation language:** Swift\
**Status:** Initial baseline --- decisions marked *TBD* require
confirmation

------------------------------------------------------------------------

## 1. Executive summary

StratumCAD is a native Swift CAD library intended to power an
independent CAD application. Its first deliverable is a robust **2D
sketch editor**: a precise environment for creating, selecting,
constraining, annotating, editing, saving and exchanging 2D geometry.

The 2D system must not be designed as a disposable drawing module. It is
the first modeling environment in a larger CAD platform. In a later
phase, 2D sketches should be usable as inputs to 3D operations such as
extrusion, revolution, sweep, loft, cutting and feature-based modeling.

The library must be independent of the user interface. A future SwiftUI,
AppKit, UIKit or other front end should call the same command and
document APIs. Toolbar buttons, keyboard shortcuts and command-line
input must all invoke the same command implementation.

### 1.1 Product goals

1.  Provide a reliable 2D drafting and sketching engine.
2.  Reproduce familiar CAD command-line workflows and common AutoCAD
    command names where appropriate.
3.  Provide a consistent command registry for toolbar buttons, aliases,
    autocomplete and command history.
4.  Support accurate geometry, coordinate systems, selection, snapping
    and editing.
5.  Support annotations and drawing properties.
6.  Provide undo/redo through transactional operations.
7.  Save and reopen native StratumCAD documents.
8.  Add DXF import/export as the first interchange target.
9.  Keep the data model and geometry architecture ready for future 3D
    entities and operations.
10. Provide a testable Swift Package that can be used independently of
    the eventual app.

### 1.2 Non-goals for the first 2D release

-   Full 3D solid or surface modeling.
-   Full DWG read/write implementation.
-   Complete parity with every AutoCAD command or proprietary behavior.
-   BIM, CAM, rendering or simulation.
-   A UI-dependent geometry engine.
-   A parametric constraint solver unless explicitly scheduled as a
    dedicated milestone.

These may become later products or modules. The architecture must not
prevent them.

------------------------------------------------------------------------

## 2. Product principles and architectural rules

### 2.1 One command implementation, many entry points

A command must have one implementation regardless of how it is started.

Examples:

-   Clicking the Line toolbar button starts `LINE`.
-   Typing `LINE` starts the same command.
-   Typing the alias `L` starts the same command.
-   A keyboard shortcut may start the same command.
-   An automation/API call may start the same command through a
    supported command interface.

The toolbar must not contain a second, separate implementation of line
creation.

### 2.2 The document database is the source of truth

The drawing document and its entities are authoritative. The canvas is a
renderer and interaction surface, not the database.

Never store the only copy of geometry in a view path, drawing layer or
transient UI object.

### 2.3 Separate model, interaction and presentation

Keep these responsibilities separate:

-   **Model:** entities, geometry, layers, styles, constraints and
    document state.
-   **Command/interaction:** prompts, input state, previews, selection
    requests and command execution.
-   **Presentation:** canvas rendering, toolbar, command line,
    properties panel and status bar.
-   **Persistence:** native document serialization and exchange formats.

### 2.4 3D readiness without premature 3D complexity

Use a geometry foundation that can represent 2D and 3D points and
vectors. The first release can expose a 2D sketch plane and 2D commands
while storing geometry in a model that can later support 3D coordinates.

Do not force all 2D operations to use an arbitrary 3D modeling workflow.
Provide a clear 2D sketch abstraction that can later be placed on a 3D
work plane.

### 2.5 Deterministic operations

Given the same document, command parameters and inputs, a command should
produce the same result. Avoid hidden dependence on view zoom, pixel
size or UI state for geometric calculations.

### 2.6 Explicit units and tolerances

All geometry calculations must use defined model units and tolerance
policies. Screen-space tolerances (for picking and snapping) must be
converted to model-space tolerances using the current view transform.

------------------------------------------------------------------------

## 3. Product scope and releases

### Release 0 --- Engineering foundation

-   Swift package structure.
-   Core math and geometry.
-   Document and entity database.
-   Command framework.
-   Input and coordinate parsing.
-   Transaction and undo/redo foundation.
-   Automated test harness.

### Release 1 --- 2D sketch editor

-   Basic drawing commands.
-   Selection and object snaps.
-   Modify commands.
-   Layers and properties.
-   Viewport navigation.
-   Text and dimensions.
-   Native document format.
-   Basic DXF import/export.
-   Command line and toolbar integration.

### Release 1.x --- Drafting completeness

-   Hatch.
-   Spline and advanced curves.
-   Arrays.
-   Advanced polyline editing.
-   More dimension types and styles.
-   Blocks and reusable definitions.
-   External references, if required.
-   More complete DXF interoperability.

### Release 2 --- Sketch intelligence

-   Geometric constraints.
-   Dimensional constraints.
-   Constraint solver.
-   Fully constrained / under-constrained / over-constrained status.
-   Parametric edit behavior.
-   Sketch validation for downstream 3D features.

### Release 3 --- 3D foundation

-   3D vectors, transforms and coordinate frames.
-   Work planes and sketch placement.
-   3D camera and view model.
-   Topology and boundary representation strategy.
-   3D entity and feature model.
-   Sketch-to-solid operations.

### Release 4 --- 3D modeling

-   Extrude, revolve, sweep and loft.
-   Boolean operations.
-   Fillet and chamfer on solids.
-   Shell and pattern.
-   Feature history and dependency graph.
-   STEP or other 3D exchange formats, subject to chosen kernel and
    licensing.

------------------------------------------------------------------------

## 4. Proposed Swift package architecture

The library should be modular. The initial package can be one Swift
Package with multiple targets. Split into separate packages only when
build times, ownership or distribution justify it.

``` text
StratumCAD/
├── Package.swift
├── README.md
├── Documentation/
│   ├── ProductSpecification.md
│   ├── CommandReference.md
│   ├── Architecture.md
│   └── FileFormat.md
├── Sources/
│   ├── StratumCADCore/
│   ├── StratumCADMath/
│   ├── StratumCADGeometry/
│   ├── StratumCADModel/
│   ├── StratumCADSketch/
│   ├── StratumCADCommands/
│   ├── StratumCADDraw/
│   ├── StratumCADModify/
│   ├── StratumCADAnnotate/
│   ├── StratumCADSelection/
│   ├── StratumCADSnapping/
│   ├── StratumCADConstraints/
│   ├── StratumCADLayers/
│   ├── StratumCADStyles/
│   ├── StratumCADTransactions/
│   ├── StratumCADViewport/
│   ├── StratumCADPersistence/
│   ├── StratumCADDXF/
│   └── StratumCADDiagnostics/
└── Tests/
    ├── StratumCADMathTests/
    ├── StratumCADGeometryTests/
    ├── StratumCADModelTests/
    ├── StratumCADCommandTests/
    ├── StratumCADDrawTests/
    ├── StratumCADModifyTests/
    ├── StratumCADAnnotateTests/
    ├── StratumCADSelectionTests/
    ├── StratumCADSnappingTests/
    ├── StratumCADConstraintTests/
    ├── StratumCADPersistenceTests/
    └── StratumCADDXFTests/
```

### 4.1 Target responsibilities

  -----------------------------------------------------------------------
  Target                              Responsibility
  ----------------------------------- -----------------------------------
  `StratumCADCore`                    Shared IDs, errors, configuration,
                                      protocols and foundational types

  `StratumCADMath`                    Points, vectors, matrices,
                                      transforms, tolerances and numeric
                                      utilities

  `StratumCADGeometry`                Curves, regions, intersections,
                                      projections, distances and
                                      geometric algorithms

  `StratumCADModel`                   Document, entity database, entity
                                      metadata, layers and styles

  `StratumCADSketch`                  Sketch document, sketch plane,
                                      sketch entities and sketch
                                      validation

  `StratumCADCommands`                Command registry, sessions, parser,
                                      prompts, aliases and command
                                      execution

  `StratumCADDraw`                    Geometry creation commands

  `StratumCADModify`                  Geometry editing commands

  `StratumCADAnnotate`                Text, leaders and dimensions

  `StratumCADSelection`               Picking, selection sets and
                                      selection filters

  `StratumCADSnapping`                Object snaps, grid snaps and
                                      tracking

  `StratumCADConstraints`             Future geometric and dimensional
                                      constraint model/solver

  `StratumCADLayers`                  Layer operations and layer state

  `StratumCADStyles`                  Text, dimension, linetype and
                                      display styles

  `StratumCADTransactions`            Atomic changes, undo/redo and
                                      command rollback

  `StratumCADViewport`                Model-to-screen transforms, view
                                      state and navigation math

  `StratumCADPersistence`             Native StratumCAD document
                                      serialization

  `StratumCADDXF`                     DXF importer/exporter and
                                      compatibility mapping

  `StratumCADDiagnostics`             Validation, logging, performance
                                      counters and debug reports
  -----------------------------------------------------------------------

### 4.2 Dependency rules

1.  `StratumCADMath` must not depend on UI frameworks.
2.  `StratumCADGeometry` may depend on Math and Core only.
3.  Model types must not depend on SwiftUI or AppKit.
4.  Commands may depend on model, geometry, selection, snapping and
    transactions.
5.  Draw, Modify and Annotate targets must use shared command
    infrastructure.
6.  Persistence must serialize model state, not view objects.
7.  DXF translation must map between external entities and internal
    model entities; it must not become the internal source of truth.
8.  UI targets are future consumers of the library, not dependencies of
    the library.

------------------------------------------------------------------------

## 5. 2D sketch model and future 3D model

### 5.1 Sketch as a first-class object

A sketch should be a persistent model object, not simply a collection of
paths drawn on screen.

A sketch should contain:

-   Stable sketch ID.
-   Name.
-   Parent document ID.
-   Sketch plane or coordinate frame.
-   Local coordinate system.
-   Entity references.
-   Optional geometric constraints.
-   Optional dimensional constraints.
-   Construction geometry state.
-   Visibility and editability state.
-   Validation state.
-   Metadata and version information.

### 5.2 Sketch plane

For the initial 2D release, use a default XY sketch plane.

Define a sketch plane using:

-   Origin.
-   Local X axis.
-   Local Y axis.
-   Normal.
-   Local-to-model transform.
-   Model-to-local transform.

In the 2D release, the normal is fixed and all sketch entities lie on
the plane. In a later 3D release, a sketch can be attached to a datum
plane, planar face or user-defined work plane.

### 5.3 Coordinate representation

Prefer a dimension-independent vector foundation:

-   `Point2D` and `Vector2D` for convenient 2D algorithms and APIs.
-   `Point3D` and `Vector3D` for 3D-ready model operations.
-   Explicit conversion/projection between sketch-local 2D coordinates
    and model-space 3D coordinates.

Do not use a 2D point as if it were a 3D point with an implicit,
undocumented Z value.

### 5.4 Sketch entity types

Initial sketch geometry:

-   Point.
-   Line segment.
-   Polyline.
-   Circular arc.
-   Circle.
-   Ellipse.
-   Elliptical arc, if supported.
-   Spline.
-   Construction line.
-   Construction circle.
-   Closed region or boundary reference.

Each sketch entity should have a stable ID, geometry, layer/style
references, construction flag, visibility state and metadata.

### 5.5 Future 3D relationship

A future 3D feature should reference a sketch rather than copy its
geometry into an unrelated object.

Example conceptual dependency:

``` text
Part
└── Feature History
    ├── Sketch001 (XY plane)
    │   ├── Line
    │   ├── Arc
    │   └── Constraint set
    └── Extrude001
        ├── Profile: Sketch001
        └── Distance: 25 mm
```

This allows an edited sketch to update downstream features later.

### 5.6 Geometry versus topology

Keep geometric definitions separate from topological relationships. A
line segment is geometry; its endpoint relationship to adjacent edges in
a wire or region is topology.

This separation becomes important for closed profiles, trimming, region
creation and future solid modeling.

------------------------------------------------------------------------

## 6. Core document and entity database

### 6.1 Document responsibilities

A `CADDocument` should own:

-   Document identity and metadata.
-   Units and precision settings.
-   Sketches and model spaces.
-   Entity database.
-   Layers.
-   Styles.
-   Blocks or reusable definitions when introduced.
-   Named views, if introduced.
-   Selection-independent persistent state.
-   Transaction history metadata.
-   External references, if introduced.

Transient UI state such as hover highlighting should not be serialized
as document geometry.

### 6.2 Entity identity

Every entity must have a stable, unique ID. Do not rely on array indexes
or drawing order as identity.

IDs should survive save/reopen and should be preserved where possible
through import/export when the format allows it.

### 6.3 Entity metadata

Common entity metadata:

-   Entity ID.
-   Entity type.
-   Layer ID.
-   Linetype/style references.
-   Color specification.
-   Lineweight.
-   Visibility.
-   Locked state, if entity-level locking is supported.
-   Construction state.
-   Selection/highlight state as transient presentation data.
-   Creation and modification metadata where useful.

### 6.4 Initial entity protocol

The exact protocol should be refined after choosing value semantics and
persistence strategy. A possible direction:

``` swift
public protocol CADEntity {
    var id: EntityID { get }
    var layerID: LayerID { get set }
    var styleID: StyleID? { get set }
    var isVisible: Bool { get set }
    var isConstruction: Bool { get set }
}
```

Avoid requiring every entity to expose the same geometry representation.
Provide type-specific geometry and shared metadata.

### 6.5 Entity database operations

Required operations:

1.  Insert entity.
2.  Fetch entity by ID.
3.  Update entity.
4.  Delete entity.
5.  Query entities by type.
6.  Query entities by layer.
7.  Query entities by bounding box.
8.  Query entities by spatial region.
9.  Enumerate entities in stable order.
10. Validate references and document integrity.

For performance, plan a spatial index. Do not prematurely optimize
before correctness tests exist.

------------------------------------------------------------------------

## 7. Geometry and math specification

### 7.1 Numeric foundation

Implement:

-   Scalar and angle utilities.
-   Degrees/radians conversion.
-   2D and 3D points.
-   2D and 3D vectors.
-   Dot product.
-   Cross product.
-   Vector normalization.
-   Length and squared length.
-   Distance.
-   Projection.
-   Perpendicular vector.
-   Rotation.
-   Translation.
-   Scaling.
-   Reflection.
-   Bounding boxes.
-   2D and 3D transforms.
-   Matrix composition and inversion.
-   Coordinate frame conversion.

Use `Double` for model calculations unless profiling and requirements
justify another representation.

### 7.2 Tolerance policy

Define named tolerances rather than scattered numeric constants:

-   Geometric equality tolerance.
-   Intersection tolerance.
-   Zero-length tolerance.
-   Angular tolerance.
-   Point-picking tolerance.
-   Snap tolerance.
-   Serialization precision.

Separate model-space tolerance from screen-space tolerance.

### 7.3 Curve model

Initial curves:

-   Line segment.
-   Infinite line or construction line.
-   Circle.
-   Circular arc.
-   Ellipse.
-   Elliptical arc, optional.
-   Polyline segments with line and arc bulges, or an equivalent
    explicit segment representation.
-   Spline.

Each curve should support, where meaningful:

-   Point evaluation.
-   Tangent evaluation.
-   Start/end points.
-   Length.
-   Bounding box.
-   Closest point.
-   Parameterization.
-   Split at parameter.
-   Trim by parameter range.
-   Transform.
-   Intersection query.

### 7.4 Geometric algorithms

Required baseline algorithms:

1.  Point-point distance.
2.  Point-line distance.
3.  Point-segment distance.
4.  Point-circle distance.
5.  Point-arc distance.
6.  Point-on-curve test.
7.  Line-line intersection.
8.  Segment-segment intersection.
9.  Line-circle intersection.
10. Circle-circle intersection.
11. Line-arc intersection.
12. Arc-arc intersection.
13. Curve-curve intersection framework.
14. Projection onto line and curve.
15. Closest point on curve.
16. Tangent construction.
17. Perpendicular construction.
18. Offset of line, circle and supported curves.
19. Fillet construction.
20. Chamfer construction.
21. Polygon area.
22. Curve length.
23. Point-in-region.
24. Self-intersection detection.
25. Closed-loop and profile validation.
26. Bounding box calculation.
27. Transform of geometry.
28. Robust handling of coincident and tangent cases.

Algorithms must return explicit outcomes for no intersection, one
intersection, multiple intersections and numerically ambiguous cases.

------------------------------------------------------------------------

## 8. Command system

### 8.1 Command registry

The registry maps command names and aliases to command definitions.

Each command definition should include:

-   Stable internal identifier.
-   Display name.
-   Canonical command keyword.
-   Aliases.
-   Category.
-   Description.
-   Toolbar/icon metadata identifier.
-   Availability status.
-   Prompt schema.
-   Option definitions.
-   Parameter definitions.
-   Command implementation factory.
-   Documentation reference.
-   Test coverage status.

Do not make icon artwork or UI layout part of the command
implementation.

### 8.2 Command protocol and session

Commands are interactive state machines. A command may ask for several
inputs and maintain state between them.

Conceptual API:

``` swift
public protocol CADCommand {
    var definition: CADCommandDefinition { get }

    func makeSession(
        context: CADCommandContext
    ) -> any CADCommandSession
}

public protocol CADCommandSession {
    var state: CADCommandState { get }

    mutating func receive(
        _ input: CADInput,
        context: CADCommandContext
    ) -> CADCommandOutput

    mutating func cancel(
        context: CADCommandContext
    ) -> CADCommandOutput
}
```

The exact Swift concurrency and mutation model should be selected during
implementation. The key requirement is persistent session state.

### 8.3 Command states

-   Idle.
-   Resolving command.
-   Awaiting selection.
-   Awaiting point.
-   Awaiting distance.
-   Awaiting angle.
-   Awaiting text.
-   Awaiting option.
-   Previewing.
-   Executing.
-   Completed.
-   Cancelled.
-   Failed.

### 8.4 Command input types

Support:

-   Point input.
-   Relative point input.
-   Polar point input.
-   Distance.
-   Angle.
-   Integer.
-   Decimal.
-   Text.
-   Keyword/option.
-   Entity selection.
-   Selection set.
-   Enter/accept.
-   Escape/cancel.
-   Backspace or input editing event, if required by the UI.
-   Mouse/canvas point.
-   Snapped point with snap metadata.

### 8.5 Input parsing

The parser should recognize:

  Input form           Example     Meaning
  -------------------- ----------- -------------------------------------------
  Absolute Cartesian   `100,200`   X=100, Y=200
  Relative Cartesian   `@50,30`    Offset from last relevant point
  Polar                `@100<45`   Distance 100 at 45 degrees
  Decimal              `12.5`      Numeric value
  Negative value       `-25`       Negative distance or coordinate component
  Keyword              `Close`     Command option
  Alias/keyword        `C`         Resolve within active command options
  Empty/Enter          Enter       Accept, finish or use default
  Escape               Escape      Cancel current command

Parser requirements:

1.  Respect document unit and angle settings.
2.  Handle decimal separators consistently.
3.  Reject malformed coordinates with useful feedback.
4.  Distinguish a command name from an option when a command is active.
5.  Resolve aliases contextually.
6.  Support command autocomplete outside an active command.
7.  Preserve command history.
8.  Support transparent commands only when explicitly implemented.
9.  Never silently reinterpret invalid input as a different input type.

### 8.6 Prompt model

Prompts should be structured data, not hard-coded UI strings only.

A prompt should support:

-   Prompt text.
-   Expected input types.
-   Default value.
-   Available keywords.
-   Keyword aliases.
-   Validation.
-   Whether Enter is accepted.
-   Whether Escape cancels.
-   Help text.
-   Dynamic prompt updates.

The UI can render the prompt in a command line, floating dynamic input
or another interaction surface.

### 8.7 Preview model

A command may produce temporary preview geometry.

Preview requirements:

-   Preview must not be committed to the document.
-   Preview updates as input changes.
-   Preview can be discarded on cancel.
-   Preview must use the same geometric algorithms as final execution.
-   Preview must not create undo records.
-   Preview should support snapping and inference feedback.

### 8.8 Command lifecycle

1.  User activates a command.
2.  Registry resolves command keyword or alias.
3.  Command session is created.
4.  Command emits its first prompt.
5.  UI gathers input.
6.  Parser converts raw input into typed input.
7.  Session validates input.
8.  Session updates temporary state.
9.  Session emits preview and next prompt.
10. On completion, command creates a transaction.
11. Transaction applies changes atomically.
12. Command returns completion output.
13. Undo history receives one logical operation.
14. Command manager returns to idle or configured repeat behavior.

### 8.9 Error and cancellation behavior

-   Invalid input must not corrupt the document.
-   Escape cancels the active command and discards uncommitted preview.
-   A failed transaction must roll back fully.
-   A command that has already committed must be undone through undo,
    not silently erased.
-   Errors should identify the rejected input and expected input.
-   The command line should remain usable after errors.

------------------------------------------------------------------------

## 9. Command catalogue

This catalogue is the initial implementation scope. Command names and
aliases are intended as familiar CAD conventions, not a guarantee of
exact behavior or availability in every AutoCAD Web release. Verify the
final command list against the target Autodesk version and document any
deliberate differences.

For each command, implement a command definition, prompts, input
validation, preview, geometry operation, transaction behavior, undo/redo
tests and documentation.

### 9.1 Draw commands

  Tool                    Canonical command   Common alias   Priority
  ----------------------- ------------------- -------------- ----------------------------
  Line                    `LINE`              `L`            P0
  Polyline                `PLINE`             `PL`           P0
  Circle                  `CIRCLE`            `C`            P0
  Arc                     `ARC`               `A`            P0
  Rectangle               `RECTANGLE`         `REC`          P0
  Polygon                 `POLYGON`           `POL`          P1
  Ellipse                 `ELLIPSE`           `EL`           P1
  Spline                  `SPLINE`            `SPL`          P2
  Point                   `POINT`             `PO`           P1
  Construction line       `XLINE`             `XL`           P1
  Ray                     `RAY`               ---            P2
  Hatch                   `HATCH`             `H`            P1
  Boundary                `BOUNDARY`          `BO`           P2
  Revision cloud          `REVCLOUD`          ---            P2
  Donut                   `DONUT`             `DO`           P2
  Solid/2D filled solid   `SOLID`             ---            P2
  Trace                   `TRACE`             ---            P3 / verify target support

#### LINE

Prompts:

1.  Specify first point.
2.  Specify next point.
3.  Continue specifying points.
4.  Enter finishes the command.

Options and behaviors:

-   Undo last segment.
-   Close, if supported by the selected workflow.
-   Continue from previous endpoint, if implemented.
-   Cancel.
-   Repeated segments should create the intended entity structure
    consistently.

Tests:

-   Two-point line.
-   Multiple segments.
-   Absolute coordinates.
-   Relative coordinates.
-   Polar coordinates.
-   Enter completion.
-   Escape cancellation.
-   Undo last segment.
-   Zero-length input rejection or defined handling.
-   Correct layer and properties.

#### PLINE

Prompts:

1.  Specify start point.
2.  Specify next point.
3.  Continue until Enter or Close.

Options:

-   Arc.
-   Close.
-   Halfwidth.
-   Width.
-   Undo.
-   Length, if supported.
-   Direction, if supported.

Requirements:

-   One polyline entity for connected segments.
-   Explicit segment representation.
-   Support line and arc segments.
-   Preserve segment order.
-   Correct closed state.
-   Correct width behavior.
-   Editing must preserve geometry.

#### CIRCLE

Creation methods:

-   Center and radius.
-   Center and diameter.
-   Two-point diameter.
-   Three-point circle.
-   Tangent-tangent-radius, where a valid solution exists.

Prompts depend on method. Validate radius greater than geometric zero
tolerance. Provide a preview before commit.

#### ARC

Initial methods:

-   Three points.
-   Start, center, end.
-   Start, center, included angle.
-   Start, center, chord length.
-   Start, end, included angle.
-   Start, end, direction, if supported.

Requirements:

-   Define arc direction and angle convention.
-   Handle wraparound at 0/360 degrees.
-   Validate impossible combinations.
-   Preview the correct arc sweep.

#### RECTANGLE

Inputs:

-   First corner.
-   Opposite corner.

Options:

-   Dimensions.
-   Area.
-   Rotation.
-   Fillet.
-   Chamfer.
-   Elevation/thickness only if required by the model strategy.

Requirements:

-   Create a closed polyline or a dedicated rectangle entity with
    predictable downstream behavior.
-   Define whether dimensions are signed or normalized.
-   Handle zero-width and zero-height cases.
-   Preview all four edges.

#### POLYGON

Inputs:

-   Number of sides.
-   Center or edge method.
-   Inscribed or circumscribed mode.
-   Radius or edge length, as supported.

Validate side count and radius. Define vertex orientation and rotation
convention.

#### ELLIPSE

Inputs:

-   Axis endpoints and other-axis distance, or center/axis/radius
    method.
-   Optional rotation.

Define major/minor axis semantics and ellipse parameterization.

#### SPLINE

Inputs:

-   Fit points or control points.
-   Optional start/end tangents.
-   Finish/close behavior.

Define spline representation, degree, knot vector and persistence
requirements before implementing advanced editing.

#### HATCH

Requirements:

-   Identify closed boundary loops.
-   Detect outer and inner loops.
-   Support solid fill first.
-   Add predefined pattern support later.
-   Define associativity: whether hatch updates when boundaries change.
-   Define behavior when boundary geometry is open or self-intersecting.
-   Support scale, angle, origin and pattern settings where applicable.

### 9.2 Annotate commands

  Tool                   Canonical command   Common alias   Priority
  ---------------------- ------------------- -------------- ----------
  Linear dimension       `DIMLINEAR`         `DLI`          P1
  Aligned dimension      `DIMALIGNED`        `DAL`          P1
  General dimension      `DIMENSION`         `DIM`          P1
  Angular dimension      `DIMANGULAR`        `DAN`          P2
  Radius dimension       `DIMRADIUS`         `DRA`          P2
  Diameter dimension     `DIMDIAMETER`       `DDI`          P2
  Arc length dimension   `DIMARC`            ---            P3
  Ordinate dimension     `DIMORDINATE`       `DOR`          P3
  Single-line text       `TEXT`              `DT`           P1
  Multiline text         `MTEXT`             `MT`           P1
  Multileader            `MLEADER`           `MLD`          P2
  Leader                 `LEADER`            `LE`           P2
  Text edit              `TEXTEDIT`          ---            P1
  MText edit             `MTEDIT`            ---            P1
  Dimension style        `DIMSTYLE`          `D`            P2
  Text style             `STYLE`             `ST`           P2

#### Dimension system

A dimension should be a semantic annotation entity, not just unrelated
lines and text.

Store:

-   Dimension type.
-   Definition points.
-   Measurement value or measurement rule.
-   Text override, if any.
-   Text placement.
-   Arrow/terminator style.
-   Extension line settings.
-   Dimension line settings.
-   Precision and unit formatting.
-   Dimension style reference.
-   Associativity references to measured geometry, when supported.

Dimension types:

-   Linear.
-   Aligned.
-   Horizontal.
-   Vertical.
-   Angular.
-   Radius.
-   Diameter.
-   Arc length.
-   Ordinate.

Dimension command flow example:

``` text
Command: DIMLINEAR
Specify first extension line origin:
Specify second extension line origin:
Specify dimension line location:
```

Tests:

-   Correct measured value.
-   Correct placement.
-   Correct formatting.
-   Correct scale behavior.
-   Correct response when referenced geometry changes.
-   Correct behavior when referenced geometry is deleted.

#### Text system

Single-line and multiline text should share style infrastructure but
remain distinct entity types where required.

Text properties:

-   Content.
-   Font/style reference.
-   Height.
-   Width factor.
-   Rotation.
-   Justification.
-   Horizontal and vertical alignment.
-   Line spacing.
-   Obliquing, if supported.
-   Color.
-   Background mask.
-   Annotative behavior, if later supported.

#### Leader system

Support:

-   Leader vertices.
-   Arrow/terminator.
-   Landing.
-   Annotation reference.
-   Text or block content, if supported.
-   Leader style.
-   Attachment and alignment rules.

### 9.3 Modify commands

  Tool                         Canonical command   Common alias   Priority
  ---------------------------- ------------------- -------------- ----------
  Move                         `MOVE`              `M`            P0
  Copy                         `COPY`              `CO`           P0
  Rotate                       `ROTATE`            `RO`           P0
  Scale                        `SCALE`             `SC`           P0
  Mirror                       `MIRROR`            `MI`           P0
  Offset                       `OFFSET`            `O`            P0
  Trim                         `TRIM`              `TR`           P0
  Extend                       `EXTEND`            `EX`           P0
  Erase                        `ERASE`             `E`            P0
  Fillet                       `FILLET`            `F`            P1
  Chamfer                      `CHAMFER`           `CHA`          P1
  Explode                      `EXPLODE`           `X`            P1
  Join                         `JOIN`              `J`            P1
  Break                        `BREAK`             `BR`           P2
  Break at point               `BREAKATPOINT`      ---            P2
  Stretch                      `STRETCH`           `S`            P2
  Lengthen                     `LENGTHEN`          `LEN`          P2
  Array                        `ARRAY`             `AR`           P2
  Array edit                   `ARRAYEDIT`         ---            P3
  Match properties             `MATCHPROP`         `MA`           P1
  Polyline edit                `PEDIT`             `PE`           P1
  Align                        `ALIGN`             `AL`           P2
  Draw order                   `DRAWORDER`         ---            P2
  Reverse                      `REVERSE`           ---            P3
  Overkill/duplicate cleanup   `OVERKILL`          ---            P3

#### Shared modify workflow

1.  Request selection set.
2.  Validate entity types and editability.
3.  Request command-specific base points, axes, distances or options.
4.  Generate preview.
5.  Validate result geometry.
6.  Apply modifications in one transaction.
7.  Preserve entity identity where semantically appropriate.
8.  Create new IDs for copied/new entities.
9.  Commit one undoable operation.

#### MOVE

Prompts:

``` text
Command: MOVE
Select objects:
Press Enter when selection is complete:
Specify base point:
Specify second point:
```

Requirements:

-   Support single and multiple selection.
-   Support coordinate and snapped-point input.
-   Preview translated entities.
-   Preserve relationships and metadata.
-   Use one transaction.

#### COPY

Requirements:

-   Support multiple copies in a session if desired.
-   Support base point and displacement.
-   Keep source entities unchanged.
-   Create unique IDs for copies.
-   Define whether copy retains layer, style and construction status.
-   Preview each copy.

#### ROTATE

Inputs:

-   Selection.
-   Base point.
-   Rotation angle.
-   Optional reference angle workflow.

Define positive rotation direction and angle units. Preview around the
base point.

#### SCALE

Inputs:

-   Selection.
-   Base point.
-   Scale factor.
-   Optional reference length workflow.

Define behavior for zero and negative factors. Consider non-uniform
scale as a later extension. Ensure circles/arcs are handled correctly
under uniform versus non-uniform transforms.

#### MIRROR

Inputs:

-   Selection.
-   First mirror-line point.
-   Second mirror-line point.
-   Delete source? Yes/No.

Define behavior for text and dimensions. Provide a policy for mirrored
text readability.

#### OFFSET

Inputs:

-   Offset distance.
-   Entity selection.
-   Side point.

Requirements:

-   Support line, arc, circle and polyline incrementally.
-   Define behavior for corners and self-intersections.
-   Define multiple-offset behavior.
-   Handle offset collapse and invalid geometry.
-   Preserve or define style inheritance.

#### TRIM

Inputs:

-   Cutting boundaries.
-   Target geometry.
-   Optional edge extension behavior.

Requirements:

-   Compute intersections.
-   Split target curves at valid parameters.
-   Remove selected parameter intervals.
-   Handle multiple intersections.
-   Handle coincident geometry.
-   Define quick-trim behavior separately from boundary-selection
    behavior.
-   Preserve valid remaining geometry.

#### EXTEND

Inputs:

-   Boundary edges.
-   Target entities.

Requirements:

-   Extend selected curve endpoints to valid boundaries.
-   Define boundary edge extension behavior.
-   Support multiple candidate intersections with a clear selection
    rule.
-   Reject ambiguous or impossible extensions cleanly.

#### FILLET

Inputs:

-   Radius.
-   First entity.
-   Second entity.

Requirements:

-   Compute tangent arc.
-   Trim or extend source entities according to mode.
-   Support line-line first.
-   Add line-arc, arc-arc and polyline cases incrementally.
-   Define no-trim mode.
-   Handle impossible radius and non-intersecting cases.

#### CHAMFER

Inputs:

-   First distance.
-   Second distance.
-   First entity.
-   Second entity.

Requirements:

-   Compute bevel segment.
-   Trim or extend source entities.
-   Support line-line first.
-   Add polyline and curve cases later.
-   Define distance and angle modes if required.

#### EXPLODE

Requirements:

-   Convert compound entities into simpler entities.
-   Define supported entity decomposition.
-   Preserve layer and style metadata.
-   Create new IDs for generated entities.
-   Ensure the operation is undoable.

#### JOIN

Requirements:

-   Join compatible contiguous entities.
-   Define endpoint tolerance.
-   Define supported combinations.
-   Preserve direction and ordering consistently.
-   Reject disconnected or incompatible inputs with feedback.

#### PEDIT

Initial operations:

-   Close/open.
-   Join.
-   Add vertex.
-   Delete vertex.
-   Move vertex.
-   Convert line/arc segment.
-   Set width.
-   Fit/spline only if representation supports it.
-   Reverse direction.

### 9.4 Supporting and inquiry commands

These are not necessarily Draw, Annotate or Modify toolbar buttons, but
the command engine should support them.

  Function           Suggested command   Priority
  ------------------ ------------------- ----------
  Undo               `UNDO`              P0
  Redo               `REDO`              P0
  Zoom               `ZOOM`              P0
  Pan                `PAN`               P0
  Regenerate view    `REGEN`             P1
  List entity data   `LIST`              P1
  Distance           `DIST`              P1
  Area               `AREA`              P1
  ID coordinate      `ID`                P2
  Measure geometry   `MEASUREGEOM`       P2
  Layer manager      `LAYER`             P0
  Properties         `PROPERTIES`        P1
  Units              `UNITS`             P1
  Save               `SAVE`              P0
  Save as            `SAVEAS`            P0
  Open               `OPEN`              P0
  New                `NEW`               P0
  Export             `EXPORT`            P1
  Import             `IMPORT`            P1

Do not add a command to the registry until its behavior, inputs and
status are documented. A placeholder command should report "not
implemented" rather than pretending to work.

------------------------------------------------------------------------

## 10. Selection system

### 10.1 Selection methods

-   Single click.
-   Window selection.
-   Crossing selection.
-   Fence selection, if implemented.
-   Polygon window/crossing, if implemented.
-   Add to selection.
-   Remove from selection.
-   Toggle selection.
-   Select all.
-   Previous selection.
-   Last created entity.
-   Selection by type.
-   Selection by layer.
-   Selection by property filters.

### 10.2 Selection model

A selection set should contain entity IDs, not copied entity objects.

Selection state is transient interaction state and should not be
confused with persistent entity metadata.

### 10.3 Picking

Implement:

-   Point-to-entity distance.
-   Viewport-to-model coordinate conversion.
-   Pixel tolerance conversion.
-   Candidate ranking when multiple entities overlap.
-   Entity priority rules.
-   Cycling through overlapping candidates.
-   Locked/hidden layer filtering.

### 10.4 Selection tests

-   Click line midpoint.
-   Click near endpoint.
-   Click overlapping entities.
-   Window fully encloses entity.
-   Crossing window intersects entity.
-   Hidden layer entities are not selected.
-   Locked layer behavior follows defined policy.
-   Selection survives viewport zoom changes by ID.

------------------------------------------------------------------------

## 11. Object snaps and drafting aids

### 11.1 Object snap modes

Initial modes:

-   Endpoint.
-   Midpoint.
-   Center.
-   Node/point.
-   Quadrant.
-   Intersection.
-   Apparent intersection, later.
-   Extension.
-   Perpendicular.
-   Tangent.
-   Nearest.
-   Parallel, later.
-   Geometric center, later.
-   Insertion point, when blocks exist.

### 11.2 Snap result

A snap result should include:

-   Resolved model point.
-   Snap type.
-   Source entity ID.
-   Source parameter or feature reference where applicable.
-   Display marker type.
-   Confidence/priority if multiple candidates exist.

### 11.3 Drafting aids

-   Grid display.
-   Grid snap.
-   Ortho constraint.
-   Polar tracking.
-   Object tracking.
-   Dynamic input.
-   Snap toggles.
-   Snap priority rules.
-   Temporary tracking points.

### 11.4 Separation of concerns

Snap calculation belongs in the library. Drawing of snap glyphs belongs
in the UI renderer. The library should return structured snap results
and marker metadata.

------------------------------------------------------------------------

## 12. Layers, styles and properties

### 12.1 Layers

Layer fields:

-   Stable ID.
-   Name.
-   Color.
-   Linetype.
-   Lineweight.
-   Visibility/on-off.
-   Frozen state, if supported.
-   Locked state.
-   Plot state, if applicable.
-   Description.
-   Ordering or default layer metadata.

Layer commands:

-   Create.
-   Delete.
-   Rename.
-   Set current.
-   Set color.
-   Set linetype.
-   Set lineweight.
-   Show/hide.
-   Lock/unlock.
-   Freeze/thaw, if supported.

Define what happens when deleting a layer that still contains entities.

### 12.2 Properties

Every editable property should have:

-   Type.
-   Current value.
-   Validation rules.
-   Default/inheritance behavior.
-   Whether it is entity-level or layer-level.
-   Whether it can be changed through Match Properties.
-   Persistence representation.

### 12.3 Styles

Create separate style systems for:

-   Text.
-   Dimensions.
-   Multileaders.
-   Linetypes.
-   Hatch patterns.
-   Future annotation scales.

Avoid embedding style definitions separately into every entity. Prefer
style references with optional per-entity overrides.

------------------------------------------------------------------------

## 13. Viewport and rendering boundary

The library should provide view math and geometry queries, while the
future app owns actual drawing/rendering.

### 13.1 View state

-   Model center.
-   Zoom scale.
-   View rotation, if supported.
-   Canvas dimensions.
-   Device scale factor.
-   Current sketch plane.
-   Grid configuration.
-   Visual display settings.

### 13.2 Coordinate conversion

Required transformations:

-   Model to screen.
-   Screen to model.
-   Sketch-local to model.
-   Model to sketch-local.
-   Screen tolerance to model tolerance.

### 13.3 Navigation

-   Zoom in/out.
-   Zoom to extents.
-   Zoom to selection.
-   Pan.
-   Fit sketch.
-   Reset view.
-   Optional mouse-wheel zoom around cursor.

### 13.4 Rendering data

The library may provide renderable geometry or a display list, but
should not require SwiftUI `Path` as its core geometry representation.

The renderer must be replaceable. A future app may use SwiftUI Canvas,
Core Graphics, Metal or another rendering backend.

------------------------------------------------------------------------

## 14. Annotation and dimension architecture

### 14.1 Semantic annotation

Dimensions and leaders should remain semantic model objects. Do not
reduce them to plain lines and text during normal editing.

### 14.2 Dimension style fields

-   Text style.
-   Text height.
-   Arrow/terminator style.
-   Arrow size.
-   Extension line offset.
-   Extension line extension.
-   Dimension line spacing.
-   Text gap.
-   Precision.
-   Decimal separator policy.
-   Unit format.
-   Scale factor.
-   Prefix and suffix.
-   Zero suppression.
-   Text placement.
-   Fit behavior.

### 14.3 Associativity

Where practical, dimensions should reference the geometry they measure.
Define behavior when geometry is transformed, trimmed, deleted or
replaced.

### 14.4 Annotation scale

Decide whether annotations are model-space sized, paper-space sized or
annotative. For the first release, implement a clearly documented,
consistent model-space policy rather than an incomplete imitation of
multiple CAD scaling systems.

------------------------------------------------------------------------

## 15. Transactions, undo and redo

### 15.1 Transaction requirements

Every command that changes the document must execute atomically.

A transaction should:

1.  Capture the intended changes.
2.  Validate preconditions.
3.  Apply changes.
4.  Validate resulting document state.
5.  Commit as one undoable operation.
6.  Roll back fully on failure.

### 15.2 Undo/redo

Support:

-   Undo one command.
-   Redo one undone command.
-   Consecutive undo/redo.
-   Compound operations as one logical step.
-   Cancellation before commit.
-   History limits and memory policy.
-   Clear history when replacing a document, subject to document
    lifecycle rules.

### 15.3 Transaction test cases

-   Create line then undo.
-   Undo then redo.
-   Modify multiple entities then undo as one operation.
-   Cancel preview and verify no history entry.
-   Fail halfway through operation and verify rollback.
-   Delete entity and undo with original ID restored.
-   Copy entities and undo all copies.

------------------------------------------------------------------------

## 16. Persistence and file formats

### 16.1 Native StratumCAD format

Create a versioned native document format. The exact container and
serialization format are implementation decisions, but requirements are:

-   Version field.
-   Schema migration strategy.
-   Stable IDs.
-   Document metadata.
-   Units.
-   Sketches and entities.
-   Layers and styles.
-   Constraints when introduced.
-   Feature references when introduced.
-   Integrity validation.
-   Safe handling of unknown future fields where feasible.

A package/container format may include a manifest and structured
geometry data. Do not serialize transient UI state as model state.

### 16.2 Save/load requirements

-   New document.
-   Open.
-   Save.
-   Save as.
-   Autosave strategy.
-   Recovery after abnormal termination.
-   Dirty document state.
-   Save error reporting.
-   Version migration.
-   Corrupt document diagnostics.

### 16.3 DXF

DXF is the first proposed interchange format.

Plan:

1.  Identify the DXF versions to support.
2.  Build an importer independent from the model database.
3.  Map supported DXF entities to internal entities.
4.  Preserve unsupported records where possible or report losses
    explicitly.
5.  Map layers, colors, linetypes, text styles and dimension styles.
6.  Handle units and coordinate systems.
7.  Export supported entities.
8.  Round-trip test representative files.
9.  Produce an import/export report listing unsupported or altered data.

Initial DXF entities to investigate:

-   LINE.
-   POINT.
-   CIRCLE.
-   ARC.
-   LWPOLYLINE.
-   POLYLINE.
-   ELLIPSE.
-   SPLINE.
-   TEXT.
-   MTEXT.
-   DIMENSION.
-   LEADER/MLEADER where supported by the selected DXF version.
-   HATCH.
-   INSERT/BLOCK when block support is implemented.

### 16.4 DWG

DWG support is not part of the initial implementation assumption.
Evaluate a licensed SDK or a suitable interoperability provider before
committing to read/write support. Do not promise DWG compatibility based
solely on DXF support.

------------------------------------------------------------------------

## 17. Future constraint system

The 2D sketch editor should be designed to support a future parametric
constraint solver.

### 17.1 Geometric constraints

-   Coincident.
-   Horizontal.
-   Vertical.
-   Parallel.
-   Perpendicular.
-   Tangent.
-   Concentric.
-   Equal.
-   Symmetric.
-   Midpoint.
-   Collinear.
-   Fixed.

### 17.2 Dimensional constraints

-   Horizontal distance.
-   Vertical distance.
-   Linear distance.
-   Aligned distance.
-   Radius.
-   Diameter.
-   Angle.
-   Arc length, if supported.

### 17.3 Solver states

-   Under-constrained.
-   Fully constrained.
-   Over-constrained.
-   Inconsistent.
-   Solver failure.

### 17.4 Constraint architecture

-   Constraints reference stable entity IDs and geometric references.
-   Solver inputs and outputs are deterministic.
-   Solver changes are transactional.
-   Geometry can be edited without constraints in an unconstrained
    drafting mode.
-   Constraint solving must not be mixed into rendering code.
-   Solver performance must be benchmarked on increasingly complex
    sketches.

The constraint solver is a major feature and should be planned as a
separate milestone, not hidden inside the first line/circle
implementation.

------------------------------------------------------------------------

## 18. Future 3D expansion

### 18.1 3D-ready foundations to implement now

-   3D point and vector types.
-   3D transforms and coordinate frames.
-   Explicit sketch plane representation.
-   Stable entity IDs.
-   Geometry/topology separation.
-   Feature references and dependency IDs.
-   Versioned persistence.
-   Tolerance policy.
-   Transaction framework.
-   UI-independent geometry kernel.

### 18.2 3D modules to add later

-   `StratumCAD3DGeometry`
-   `StratumCADTopology`
-   `StratumCADBRep`
-   `StratumCADFeatures`
-   `StratumCADModeling`
-   `StratumCAD3DViewport`
-   `StratumCAD3DFileIO`

### 18.3 3D feature roadmap

1.  Work planes and coordinate frames.
2.  Sketch placement in 3D.
3.  Closed profile detection.
4.  Extrude.
5.  Revolve.
6.  Sweep.
7.  Loft.
8.  Boolean union.
9.  Boolean cut.
10. Boolean intersection.
11. Solid fillet and chamfer.
12. Shell.
13. Linear and circular patterns.
14. Feature history and recomputation.
15. 3D exchange formats.

### 18.4 Kernel decision

Before 3D solid modeling, evaluate whether StratumCAD will:

-   Build and maintain its own geometry/topology kernel.
-   Integrate an existing kernel through a supported binding.
-   Use a hybrid approach.

This decision has major consequences for licensing, performance, file
interoperability, topology robustness and long-term maintenance. Do not
assume that a 2D curve engine automatically provides a reliable
solid-modeling kernel.

------------------------------------------------------------------------

## 19. Testing and quality requirements

### 19.1 Test layers

-   Unit tests for math.
-   Unit tests for geometric algorithms.
-   Entity/database tests.
-   Command parser tests.
-   Command session tests.
-   Command geometry tests.
-   Transaction tests.
-   Selection and snapping tests.
-   Persistence tests.
-   DXF import/export tests.
-   Integration tests for full command workflows.
-   Performance tests.

### 19.2 Required command test template

Every command should have tests for:

1.  Registry lookup by canonical name.
2.  Registry lookup by alias.
3.  Correct initial prompt.
4.  Valid input sequence.
5.  Invalid input.
6.  Enter behavior.
7.  Escape behavior.
8.  Preview behavior.
9.  Final geometry.
10. Metadata inheritance.
11. Transaction commit.
12. Undo.
13. Redo.
14. Persistence after save/reopen.
15. Edge cases.

### 19.3 Geometry test template

-   Normal case.
-   Degenerate case.
-   Coincident points.
-   Near-tangent case.
-   Large coordinates.
-   Small coordinates.
-   Negative coordinates.
-   Floating-point tolerance boundaries.
-   Reversed entity direction.
-   Transformed geometry.
-   Repeated operation stability.

### 19.4 Performance benchmarks

Benchmark:

-   Document with 100 entities.
-   Document with 1,000 entities.
-   Document with 10,000 entities.
-   Document with 100,000 entities, where practical.

Measure:

-   Entity insertion/query.
-   Spatial selection.
-   Snap candidate search.
-   View regeneration.
-   Intersection operations.
-   Save/load.
-   Undo/redo memory and latency.

Set concrete performance budgets after baseline measurements on target
hardware.

------------------------------------------------------------------------

## 20. Development workflow and granular implementation plan

The sequence below is designed to minimize rework. Each step should be
completed with tests and documentation before dependent work begins.

### Milestone 0 --- Product and technical decisions

-   [ ] Confirm initial platform targets (macOS, iPadOS, iOS, or macOS
    first).
-   [ ] Confirm minimum supported Swift version.
-   [ ] Confirm whether the library is distributed as source, binary
    framework or both.
-   [ ] Confirm initial reference behavior: AutoCAD Web, desktop
    AutoCAD, or a defined subset of both.
-   [ ] Freeze the first-release command list.
-   [ ] Define supported 2D entity types.
-   [ ] Define coordinate and unit policy.
-   [ ] Define native file format direction.
-   [ ] Confirm DXF version targets.
-   [ ] Document features explicitly out of scope.
-   [ ] Create architecture decision records for major choices.

**Exit criteria:** A reviewed scope document exists and the initial
release can be estimated without major unresolved architectural
questions.

### Milestone 1 --- Package and engineering setup

-   [ ] Create Swift Package.
-   [ ] Create targets and dependency graph.
-   [ ] Configure Swift compiler settings.
-   [ ] Configure formatting and linting policy.
-   [ ] Configure unit test targets.
-   [ ] Add continuous integration.
-   [ ] Add documentation generation workflow.
-   [ ] Define public versus internal API policy.
-   [ ] Define semantic versioning policy.
-   [ ] Add a sample client executable or test harness.
-   [ ] Verify package builds without SwiftUI.

**Exit criteria:** Clean build, tests run in CI, and a non-UI client can
import the package.

### Milestone 2 --- Math foundation

-   [ ] Implement `Point2D`.
-   [ ] Implement `Vector2D`.
-   [ ] Implement `Point3D`.
-   [ ] Implement `Vector3D`.
-   [ ] Implement angle utilities.
-   [ ] Implement dot and cross products.
-   [ ] Implement normalization.
-   [ ] Implement distance and projection.
-   [ ] Implement 2D transforms.
-   [ ] Implement 3D transforms.
-   [ ] Implement coordinate frames.
-   [ ] Implement bounding boxes.
-   [ ] Implement tolerance configuration.
-   [ ] Add numeric edge-case tests.

**Exit criteria:** Math types are documented, tested and independent of
UI frameworks.

### Milestone 3 --- Geometry foundation

-   [ ] Define curve protocols and parameter conventions.
-   [ ] Implement line segment.
-   [ ] Implement infinite line.
-   [ ] Implement circle.
-   [ ] Implement arc.
-   [ ] Implement polyline segment representation.
-   [ ] Implement polyline.
-   [ ] Implement ellipse.
-   [ ] Implement spline representation decision.
-   [ ] Implement point-on-curve tests.
-   [ ] Implement closest-point queries.
-   [ ] Implement line-line intersections.
-   [ ] Implement line-circle intersections.
-   [ ] Implement circle-circle intersections.
-   [ ] Implement line-arc intersections.
-   [ ] Implement arc-arc intersections.
-   [ ] Implement curve splitting.
-   [ ] Implement curve trimming.
-   [ ] Implement curve length.
-   [ ] Implement area for closed planar regions.
-   [ ] Add robustness and tolerance tests.

**Exit criteria:** Supported geometry can be queried and transformed
without a renderer.

### Milestone 4 --- Document and database

-   [ ] Define `DocumentID`, `EntityID`, `LayerID`, `StyleID`,
    `SketchID`.
-   [ ] Define document metadata.
-   [ ] Define entity metadata.
-   [ ] Define entity storage.
-   [ ] Implement insert/fetch/update/delete.
-   [ ] Implement type queries.
-   [ ] Implement layer queries.
-   [ ] Implement bounding-box queries.
-   [ ] Define stable iteration order.
-   [ ] Define entity reference validation.
-   [ ] Implement default layer.
-   [ ] Implement default styles.
-   [ ] Implement document validation.
-   [ ] Add database integrity tests.

**Exit criteria:** Entities can be created, queried, modified and
deleted without UI involvement.

### Milestone 5 --- Sketch model

-   [ ] Define sketch object.
-   [ ] Define sketch plane.
-   [ ] Define local coordinate frame.
-   [ ] Implement local/model coordinate conversion.
-   [ ] Define sketch entity ownership.
-   [ ] Add construction geometry flag.
-   [ ] Add sketch visibility and editability.
-   [ ] Add closed-profile detection.
-   [ ] Add self-intersection validation.
-   [ ] Add sketch validation report.
-   [ ] Add tests for default XY sketch.
-   [ ] Add tests for transformed sketch plane.

**Exit criteria:** A sketch is a persistent, validated model object that
can later be positioned in 3D.

### Milestone 6 --- Transaction and history system

-   [ ] Define transaction API.
-   [ ] Define change records.
-   [ ] Implement insert change.
-   [ ] Implement update change.
-   [ ] Implement delete change.
-   [ ] Implement compound transaction.
-   [ ] Implement commit.
-   [ ] Implement rollback.
-   [ ] Implement undo.
-   [ ] Implement redo.
-   [ ] Define history memory policy.
-   [ ] Test rollback after partial failure.
-   [ ] Test stable IDs through undo/redo.

**Exit criteria:** Every document mutation can be committed atomically
and reversed.

### Milestone 7 --- Command infrastructure

-   [ ] Define command category.
-   [ ] Define command metadata.
-   [ ] Define command protocol.
-   [ ] Define command session protocol.
-   [ ] Define command states.
-   [ ] Define typed input model.
-   [ ] Define prompt model.
-   [ ] Define option model.
-   [ ] Implement command registry.
-   [ ] Implement canonical-name lookup.
-   [ ] Implement alias lookup.
-   [ ] Implement command parser.
-   [ ] Implement coordinate parser.
-   [ ] Implement distance and angle parsing.
-   [ ] Implement option parsing.
-   [ ] Implement command history.
-   [ ] Implement autocomplete data API.
-   [ ] Implement cancellation.
-   [ ] Implement preview output.
-   [ ] Integrate command execution with transactions.
-   [ ] Add command framework tests.

**Exit criteria:** A test client can start a command, provide inputs,
receive prompts/previews and commit a transaction.

### Milestone 8 --- Basic Draw commands

Implement in this order:

-   [ ] `LINE`
-   [ ] `PLINE`
-   [ ] `CIRCLE`
-   [ ] `ARC`
-   [ ] `RECTANGLE`
-   [ ] `POINT`
-   [ ] `POLYGON`
-   [ ] `ELLIPSE`
-   [ ] `XLINE`
-   [ ] `RAY`
-   [ ] `SPLINE`

For each command:

-   [ ] Define command metadata.
-   [ ] Define prompts and keywords.
-   [ ] Define accepted input types.
-   [ ] Define validation rules.
-   [ ] Define preview geometry.
-   [ ] Implement geometry creation.
-   [ ] Implement transaction.
-   [ ] Implement cancellation.
-   [ ] Implement undo/redo tests.
-   [ ] Add documentation examples.

**Exit criteria:** The basic sketch can be created entirely through the
command API.

### Milestone 9 --- Viewport math and selection

-   [ ] Define viewport state.
-   [ ] Implement model/screen transforms.
-   [ ] Implement zoom.
-   [ ] Implement pan.
-   [ ] Implement zoom extents.
-   [ ] Implement point picking.
-   [ ] Implement entity hit testing.
-   [ ] Implement window selection.
-   [ ] Implement crossing selection.
-   [ ] Implement selection sets.
-   [ ] Implement selection filters.
-   [ ] Implement overlapping entity cycling.
-   [ ] Add selection tests at multiple zoom levels.

**Exit criteria:** A client can select model entities accurately
regardless of zoom.

### Milestone 10 --- Snapping and drafting aids

-   [ ] Implement endpoint snap.
-   [ ] Implement midpoint snap.
-   [ ] Implement center snap.
-   [ ] Implement quadrant snap.
-   [ ] Implement intersection snap.
-   [ ] Implement perpendicular snap.
-   [ ] Implement tangent snap.
-   [ ] Implement nearest snap.
-   [ ] Implement grid snap.
-   [ ] Implement Ortho constraints.
-   [ ] Implement polar tracking calculations.
-   [ ] Implement object tracking calculations.
-   [ ] Define snap priority.
-   [ ] Define snap tolerance.
-   [ ] Return structured snap metadata.
-   [ ] Add geometric snap tests.

**Exit criteria:** Draw commands can request and consume accurate snap
results.

### Milestone 11 --- Modify commands

Implement in dependency order:

-   [ ] `MOVE`
-   [ ] `COPY`
-   [ ] `ROTATE`
-   [ ] `SCALE`
-   [ ] `MIRROR`
-   [ ] `ERASE`
-   [ ] `OFFSET`
-   [ ] `TRIM`
-   [ ] `EXTEND`
-   [ ] `FILLET`
-   [ ] `CHAMFER`
-   [ ] `JOIN`
-   [ ] `EXPLODE`
-   [ ] `BREAK`
-   [ ] `STRETCH`
-   [ ] `LENGTHEN`
-   [ ] `PEDIT`
-   [ ] `ARRAY`
-   [ ] `MATCHPROP`
-   [ ] `ALIGN`
-   [ ] `DRAWORDER`

For every command, complete the shared command test template and
geometry edge-case suite.

**Exit criteria:** The initial command catalogue can edit geometry
reliably and every operation is undoable.

### Milestone 12 --- Layers and properties

-   [ ] Implement layer model.
-   [ ] Implement create/rename/delete.
-   [ ] Implement current layer.
-   [ ] Implement visibility.
-   [ ] Implement locking.
-   [ ] Implement layer color.
-   [ ] Implement linetype reference.
-   [ ] Implement lineweight.
-   [ ] Implement entity property queries.
-   [ ] Implement entity property updates.
-   [ ] Implement property inheritance.
-   [ ] Implement `LAYER` command.
-   [ ] Implement property editing API.
-   [ ] Test deleting layers with entities.

**Exit criteria:** Entity appearance and layer behavior are consistent
across all commands.

### Milestone 13 --- Annotation

-   [ ] Define text style.
-   [ ] Implement `TEXT`.
-   [ ] Implement `MTEXT`.
-   [ ] Implement text editing.
-   [ ] Define dimension entity model.
-   [ ] Define dimension style.
-   [ ] Implement linear dimension.
-   [ ] Implement aligned dimension.
-   [ ] Implement angular dimension.
-   [ ] Implement radius dimension.
-   [ ] Implement diameter dimension.
-   [ ] Implement leader.
-   [ ] Implement multileader.
-   [ ] Implement dimension formatting.
-   [ ] Implement associativity policy.
-   [ ] Test dimensions after geometry transforms.

**Exit criteria:** Text, leaders and dimensions are persistent semantic
entities.

### Milestone 14 --- Persistence

-   [ ] Choose native serialization representation.
-   [ ] Define schema version.
-   [ ] Implement document encoder.
-   [ ] Implement document decoder.
-   [ ] Implement ID persistence.
-   [ ] Implement schema validation.
-   [ ] Implement migrations.
-   [ ] Implement save.
-   [ ] Implement open.
-   [ ] Implement save-as.
-   [ ] Implement dirty-state tracking.
-   [ ] Implement autosave/recovery strategy.
-   [ ] Test large documents.
-   [ ] Test malformed documents.
-   [ ] Test save/reopen round trips.

**Exit criteria:** A document can be saved, reopened and validated
without loss of supported model data.

### Milestone 15 --- DXF interoperability

-   [ ] Select DXF version target.
-   [ ] Review supported DXF entity mappings.
-   [ ] Implement importer architecture.
-   [ ] Import units.
-   [ ] Import layers.
-   [ ] Import line and point.
-   [ ] Import circle and arc.
-   [ ] Import polyline.
-   [ ] Import ellipse and spline.
-   [ ] Import text and multiline text.
-   [ ] Import dimensions where feasible.
-   [ ] Implement unsupported entity reporting.
-   [ ] Implement exporter architecture.
-   [ ] Export supported geometry.
-   [ ] Export layers and styles.
-   [ ] Add round-trip test files.
-   [ ] Document known interoperability limitations.

**Exit criteria:** Supported 2D documents can be exchanged with a
documented fidelity report.

### Milestone 16 --- Constraint foundation

-   [ ] Define constraint entity references.
-   [ ] Define geometric constraint types.
-   [ ] Define dimensional constraint types.
-   [ ] Define solver result model.
-   [ ] Define degrees-of-freedom reporting.
-   [ ] Evaluate solver implementation or integration.
-   [ ] Implement coincident constraint.
-   [ ] Implement horizontal/vertical constraints.
-   [ ] Implement distance constraint.
-   [ ] Implement radius/diameter constraints.
-   [ ] Implement angle constraint.
-   [ ] Add solver stability tests.
-   [ ] Integrate solver changes with transactions.

**Exit criteria:** A constrained sketch can be solved, edited and
recomputed predictably.

### Milestone 17 --- 3D expansion preparation

-   [ ] Review 2D model for hidden 2D-only assumptions.
-   [ ] Verify sketch-plane transform behavior.
-   [ ] Define topology abstractions.
-   [ ] Evaluate B-rep requirements.
-   [ ] Evaluate external geometry kernel options.
-   [ ] Review licensing and distribution implications.
-   [ ] Define feature graph and recompute strategy.
-   [ ] Define 3D persistence extensions.
-   [ ] Prototype sketch extrusion without committing to a full UI.
-   [ ] Benchmark kernel options.

**Exit criteria:** A documented 3D architecture decision exists and a
sketch can be referenced by a prototype 3D feature.

### Milestone 18 --- Application integration

This milestone belongs to the future app, but the library should expose
the necessary APIs.

-   [ ] Build drawing canvas.
-   [ ] Build command line.
-   [ ] Build Draw toolbar.
-   [ ] Build Annotate toolbar.
-   [ ] Build Modify toolbar.
-   [ ] Build layer panel.
-   [ ] Build properties inspector.
-   [ ] Build status toggles for grid, snap, Ortho and polar.
-   [ ] Connect toolbar buttons to command registry.
-   [ ] Connect command line to parser/session manager.
-   [ ] Connect canvas events to typed command input.
-   [ ] Connect previews to renderer.
-   [ ] Connect selection state to inspector.
-   [ ] Test all workflows through the actual app.

**Exit criteria:** Every implemented toolbar command and command-line
keyword invokes the same library command.

------------------------------------------------------------------------

## 21. Command definition template

Every command should have a dedicated specification page using this
template.

``` text
Command:
Display name:
Canonical keyword:
Aliases:
Category:
Priority:
Status:
Description:

Toolbar:
- Icon identifier:
- Toolbar group:
- Default shortcut:

Preconditions:
- Required document state:
- Required selection:
- Required active layer:

Inputs:
1. Prompt:
   Accepted types:
   Default:
   Options:
   Validation:

2. Prompt:
   Accepted types:
   Default:
   Options:
   Validation:

Options:
- Keyword:
- Alias:
- Behavior:

Preview:
- Preview entities:
- Update rules:
- Cancellation behavior:

Execution:
- Geometry algorithm:
- Entity changes:
- Property inheritance:
- Transaction behavior:

Errors:
- Invalid input:
- Degenerate geometry:
- Unsupported selection:

Undo/redo:
- Undo behavior:
- Redo behavior:

Tests:
- Happy path:
- Alternate input:
- Invalid input:
- Escape:
- Preview:
- Geometry edge cases:
- Undo/redo:
- Save/reopen:

Documentation:
- Example workflow:
- Known limitations:
- Compatibility notes:
```

------------------------------------------------------------------------

## 22. Command registry data example

A registry definition can be represented as typed Swift data. This is
illustrative; the final implementation should use strongly typed models
rather than relying on unvalidated string dictionaries.

``` swift
struct CADCommandDefinition {
    let id: String
    let name: String
    let keyword: String
    let aliases: [String]
    let category: CADCommandCategory
    let description: String
    let priority: CommandPriority
    let status: CommandImplementationStatus
}
```

Example conceptual definition:

``` swift
CADCommandDefinition(
    id: "draw.line",
    name: "Line",
    keyword: "LINE",
    aliases: ["L"],
    category: .draw,
    description: "Creates line segments.",
    priority: .p0,
    status: .planned
)
```

Implementation status should be explicit:

-   Planned.
-   In progress.
-   Implemented.
-   Tested.
-   Documented.
-   Deprecated.

A command must not be marked complete merely because its toolbar icon
exists.

------------------------------------------------------------------------

## 23. Definition of done

A command is complete only when:

-   [ ] It is registered by canonical keyword.
-   [ ] Its aliases resolve correctly.
-   [ ] Its prompts are documented.
-   [ ] Its input types are validated.
-   [ ] Its options work.
-   [ ] Its preview works.
-   [ ] Its geometry algorithm is tested.
-   [ ] It handles invalid and degenerate cases.
-   [ ] It commits atomically.
-   [ ] It supports undo and redo.
-   [ ] It persists correctly.
-   [ ] It has a command reference page.
-   [ ] It is callable without a UI.
-   [ ] Its toolbar button, if present, invokes the same implementation.

A milestone is complete only when its exit criteria are met and tests
pass in CI.

------------------------------------------------------------------------

## 24. Risks and open decisions

  -----------------------------------------------------------------------
  Topic                               Risk / decision required
  ----------------------------------- -----------------------------------
  AutoCAD compatibility               Web and desktop command behavior
                                      may differ; maintain a versioned
                                      compatibility matrix

  Command aliases                     Aliases can vary by
                                      installation/language; support
                                      configurable alias maps

  Geometry robustness                 Trim, offset, fillet and
                                      intersections are numerically
                                      difficult

  Polyline representation             Decide how line and arc segments
                                      are stored before implementing
                                      advanced edits

  Sketch constraints                  A solver is a substantial separate
                                      subsystem

  DXF fidelity                        External formats may contain
                                      unsupported entities or behavior

  DWG                                 Requires a separate licensing/SDK
                                      strategy

  3D kernel                           Topology and solid modeling require
                                      a major architecture decision

  Swift concurrency                   Choose actor/threading boundaries
                                      for document mutation and
                                      background operations

  Persistence                         Version migrations must be designed
                                      before the format becomes widely
                                      used

  Rendering                           Keep rendering backend replaceable

  Performance                         Spatial indexing and incremental
                                      regeneration may be required for
                                      large documents
  -----------------------------------------------------------------------

### Decisions to confirm

1.  Initial platform: macOS first, or macOS and iPadOS together?
2.  Minimum Swift and OS versions?
3.  Is the first release primarily a drafting editor or a parametric
    sketcher?
4.  Should dimensions be associative in the first release?
5.  Which DXF version should be the first supported target?
6.  Should the native format be a directory/package or a single file?
7.  Should the command vocabulary prioritize AutoCAD Web, desktop
    AutoCAD or a documented StratumCAD subset?
8.  Should aliases be configurable per user/workspace?
9.  Should the first release support blocks?
10. Which 3D kernel strategy should be evaluated when the 3D milestone
    begins?

------------------------------------------------------------------------

## 25. Recommended first implementation sprint

Do not start by implementing every toolbar icon. Start with one vertical
slice that proves the architecture.

### Sprint A --- Draw one line end to end

1.  Create the Swift Package and targets.
2.  Implement `Point2D`, `Vector2D` and tolerance helpers.
3.  Implement `LineSegment`.
4.  Implement `CADDocument` and entity storage.
5.  Implement a default sketch and layer.
6.  Implement command registry.
7.  Register `LINE` and alias `L`.
8.  Implement a persistent line command session.
9.  Implement coordinate input parsing.
10. Implement a test input adapter that supplies points.
11. Generate preview geometry.
12. Commit the line through a transaction.
13. Undo the line.
14. Redo the line.
15. Save and reopen the document.
16. Verify the same line and ID are restored.
17. Write the command reference page.

**Sprint A acceptance test:**

A non-UI test client starts `LINE`, enters `0,0`, enters `100,50`,
presses Enter, verifies one line entity exists with the correct
geometry, undoes it, redoes it, saves the document, reloads it and
verifies the line remains correct.

### Sprint B --- Add circle and polyline

-   Implement circle geometry.
-   Implement center/radius circle command.
-   Implement polyline entity.
-   Implement line/arc segment representation decision.
-   Implement polyline command.
-   Add previews and command tests.
-   Test save/reopen and undo/redo.

### Sprint C --- Add the first editing workflow

-   Implement selection by ID in the test adapter.
-   Implement MOVE.
-   Implement COPY.
-   Implement ERASE.
-   Add transactions and regression tests.
-   Verify metadata inheritance.

### Sprint D --- Add viewport and snapping

-   Implement viewport transforms.
-   Implement hit testing.
-   Implement endpoint and midpoint snaps.
-   Connect canvas coordinates through a test adapter.
-   Verify model geometry remains independent of screen zoom.

At the end of these sprints, the architecture has been proven with a
useful, small CAD workflow. Only then should the full command catalogue
be expanded.

------------------------------------------------------------------------

## 26. Final product direction

StratumCAD should be treated as a CAD platform with a 2D sketch editor
as its first modeling environment.

The first release should be excellent at:

-   Precise 2D geometry.
-   Familiar command-line workflows.
-   Drawing and editing.
-   Snapping and selection.
-   Layers and properties.
-   Dimensions and annotations.
-   Undo/redo.
-   Native saving and DXF exchange.

The long-term architecture should allow those sketches to become inputs
to a 3D feature model. The same geometry, document identity, coordinate
frames, transactions and command infrastructure should be reusable as
the product grows.

**Core architectural rule:** build the 2D sketch editor as a real,
independent modeling subsystem---not as a collection of screen-drawing
tools. That is what will make the later transition to 3D practical.
