//
//  Workspace.swift
//  StratumCAD
//
//  The demo's model: it owns the `CADSession` and is the only thing that talks to it.
//  Everything that changes the drawing, a demo button, a typed command or a mouse click, ends up as
//  command text sent to `session.execute`; the rubber band while drawing comes from `session.preview`.
//

import SwiftUI
import StratumCAD

/// The ways to draw an arc with three clicks. Each one is sent as the matching ARC command.
enum ArcMode: String, CaseIterable, Identifiable {
    case threePoints, startCenterEnd, centerStartEnd

    var id: String {
        rawValue
    }

    var title: String {
        switch self {
        case .threePoints: "3 Points"
        case .startCenterEnd: "Start, Center, End"
        case .centerStartEnd: "Center, Start, End"
        }
    }

    /// What the click number `index` (0, 1 or 2) sets.
    func hint(clickIndex index: Int) -> String {
        let names: [String]
        switch self {
        case .threePoints: names = ["the start point", "a point on the arc", "the end point"]
        case .startCenterEnd: names = ["the start point", "the center", "the end (sets where the arc stops)"]
        case .centerStartEnd: names = ["the center", "the start point", "the end (sets where the arc stops)"]
        }
        return "Click " + names[Swift.min(index, 2)]
    }

    /// The ARC command for three clicked points.
    func command(_ points: [SIMD2<Double>]) -> String {
        let text = points.map { Demo.format($0) }
        switch self {
        case .threePoints: return "ARC " + text.joined(separator: " ")
        case .startCenterEnd: return "ARC \(text[0]) C \(text[1]) \(text[2])"
        case .centerStartEnd: return "ARC C " + text.joined(separator: " ")
        }
    }
}

/// The shapes that can be drawn with the mouse. Every shape is sent as its own command: LINE, PLINE, RECTANG,
/// POLYGON, SLOT, POINT, CIRCLE, ARC or SPLINE.
enum DrawTool: String, CaseIterable, Identifiable {
    case line, polyline, rectangle, polygon, slot, point, circle, arc, spline

    var id: String {
        rawValue
    }

    var title: String {
        switch self {
        case .line: "Line"
        case .polyline: "Polyline"
        case .rectangle: "Rectangle"
        case .polygon: "Polygon"
        case .slot: "Slot"
        case .point: "Point"
        case .circle: "Circle"
        case .arc: "Arc"
        case .spline: "Spline"
        }
    }

    var symbol: String {
        switch self {
        case .line: "line.diagonal"
        case .polyline: "waveform.path"
        case .rectangle: "rectangle"
        case .polygon: "hexagon"
        case .slot: "capsule"
        case .point: "smallcircle.filled.circle"
        case .circle: "circle"
        case .arc: "circle.bottomhalf.filled"
        case .spline: "scribble"
        }
    }

    /// How many clicks complete the shape. A line, polyline or spline has no fixed number: it goes on until it is finished.
    var clicksNeeded: Int {
        switch self {
        case .line, .polyline, .spline: return 0
        case .point: return 1
        case .rectangle, .polygon, .slot, .circle: return 2
        case .arc: return 3
        }
    }

    /// What to do next, given how many points were clicked.
    func hint(pointCount: Int) -> String {
        switch (self, pointCount) {
        case (.line, 0): "Click the first point"
        case (.line, _): "Click the next point | Right-click or Return to finish"
        case (.polyline, 0): "Click the first point"
        case (.polyline, _): "Click the next point | Right-click or Return to finish"
        case (.rectangle, 0): "Click the first corner"
        case (.rectangle, _): "Click the opposite corner"
        case (.polygon, 0): "Click the center"
        case (.polygon, _): "Click a corner (sets size and rotation)"
        case (.slot, 0): "Click the first end"
        case (.slot, _): "Click the second end (the width is set in the panel)"
        case (.point, _): "Click the location of the point"
        case (.circle, 0): "Click the center"
        case (.circle, _): "Click a point on the circle (sets the radius)"
        case (.arc, _): "Pick an arc mode, then click"
        case (.spline, 0): "Click the first fit point"
        case (.spline, _): "Click the next fit point | Right-click or Return to finish"
        }
    }
}

/// The tools of the title bar that change objects that are already drawn (phase 7). Each one is sent as its own
/// command: MOVE, COPY, ROTATE, SCALE, MIRROR, OFFSET, TRIM, EXTEND, FILLET or CHAMFER.
///
/// Move, Copy, Rotate, Scale and Mirror work on the selection and then take points. Offset, Trim, Extend, Fillet
/// and Chamfer take the objects from the clicks themselves (Trim and Extend use the selection as the boundary
/// edges when something is selected, and every drawn object when nothing is).
enum ModifyTool: String, CaseIterable, Identifiable {
    case move, copy, rotate, scale, mirror, offset, trim, extend, fillet, chamfer, drag

    var id: String {
        rawValue
    }

    var title: String {
        switch self {
        case .move: "Move"
        case .copy: "Copy"
        case .rotate: "Rotate"
        case .scale: "Scale"
        case .mirror: "Mirror"
        case .offset: "Offset"
        case .trim: "Trim"
        case .extend: "Extend"
        case .fillet: "Fillet"
        case .chamfer: "Chamfer"
        case .drag: "Drag"
        }
    }

    var symbol: String {
        switch self {
        case .move: "arrow.up.and.down.and.arrow.left.and.right"
        case .copy: "plus.square.on.square"
        case .rotate: "rotate.right"
        case .scale: "arrow.up.left.and.arrow.down.right"
        case .mirror: "arrow.left.and.right.righttriangle.left.righttriangle.right"
        case .offset: "square.dashed"
        case .trim: "scissors"
        case .extend: "arrow.right.to.line"
        case .fillet: "point.topleft.down.curvedto.point.bottomright.up"
        case .chamfer: "line.diagonal"
        case .drag: "hand.draw"
        }
    }

    var command: String {
        switch self {
        case .move: "MOVE"
        case .copy: "COPY"
        case .rotate: "ROTATE"
        case .scale: "SCALE"
        case .mirror: "MIRROR"
        case .offset: "OFFSET"
        case .trim: "TRIM"
        case .extend: "EXTEND"
        case .fillet: "FILLET"
        case .chamfer: "CHAMFER"
        case .drag: "DRAG"
        }
    }

    /// True for the tools that act on the selected objects and then take points.
    var usesSelection: Bool {
        switch self {
        case .move, .copy, .rotate, .scale, .mirror: true
        case .offset, .trim, .extend, .fillet, .chamfer, .drag: false
        }
    }

    /// The tooltip of the title bar button.
    var help: String {
        switch self {
        case .move: "Move: select objects, click a base point, then the second point"
        case .copy: "Copy: select objects, click a base point, then one or more second points"
        case .rotate: "Rotate: select objects, click a base point, then a point that sets the angle"
        case .scale: "Scale: select objects, click a base point, a reference point, then the new distance"
        case .mirror: "Mirror: select objects, then click the two points of the mirror line"
        case .offset: "Offset: set the distance, click an object, then the side to offset to"
        case .trim: "Trim: click the part of an object to cut away (selected objects are the edges)"
        case .extend: "Extend: click near the end of an object to run it on to an edge (selected objects are the edges)"
        case .fillet: "Fillet: set the radius, then click two lines on the parts to keep"
        case .chamfer: "Chamfer: set the distances, then click two lines on the parts to keep"
        case .drag: "Drag: click an end or center, move the mouse (the constraints are solved live), click to drop"
        }
    }
}

/// An object clicked for OFFSET, FILLET or CHAMFER: its reference (`#12`), the nearest point of it to the click
/// (a point that is on the object, as the commands want it) and its ID for highlighting.
struct ModifyPick: Equatable {
    let reference: String
    let point: SIMD2<Double>
    let entity: CAD.ID?
}

/// A point clicked for a modify tool: the command text of the click (`#11.center`, or `x,y` when nothing was
/// in reach) and where it is.
struct ModifyPoint: Equatable {
    let text: String
    let position: SIMD2<Double>
}

/// The cursor position for the status line. It is its own object so that moving the mouse only
/// redraws the small label that shows it, not the whole window.
@MainActor
final class CursorReadout: ObservableObject {
    @Published var point: SIMD2<Double>? = nil
    /// What the Pick tool found under the cursor, as one line. Nil when the tool is off.
    @Published var pick: String? = nil

    var text: String {
        guard let point else {
            return "X –   Y –"
        }
        return "X \(Demo.format(point.x))   Y \(Demo.format(point.y))"
    }
}

/// Hands the rubber band straight to the canvas, without going through SwiftUI.
/// The canvas sets `handler` when it is created.
@MainActor
final class PreviewChannel {
    var handler: (([GPUBatch]) -> Void)?
}

@MainActor
final class Workspace: ObservableObject {

    struct HistoryEntry: Identifiable {
        let id = UUID()
        let command: String
        let succeeded: Bool
        /// The faulty token's message for a failed command; the step that U or REDO undid or redid.
        let message: String?
    }

    // The commands that were sent, in order.
    @Published private(set) var history: [HistoryEntry] = []
    // What the canvas draws.
    @Published private(set) var documentBatches: [GPUBatch] = []
    /// The probes of a demo: a ring of the pick distance, and a line to the object found.
    @Published private(set) var overlayBatches: [GPUBatch] = []
    /// The selected objects, drawn over the document.
    @Published private(set) var selectionBatches: [GPUBatch] = []
    @Published private(set) var info = DemoInfo()
    @Published private(set) var errorMessage: String? = nil
    @Published private(set) var canUndo = false
    @Published private(set) var canRedo = false

    // Drawing with the mouse.
    /// The selected shape tool; nil means the mouse only pans, orbits and zooms.
    @Published var tool: DrawTool? = nil {
        didSet {
            if tool != oldValue {
                cancelDrawing()
            }
            if tool != nil && (picking || selecting || snapping) {
                picking = false
                selecting = false
                snapping = false
            }
            if tool != nil && modifyTool != nil {
                modifyTool = nil
            }
        }
    }
    /// The modify tool of the title bar (phase 7). Move, Copy, Rotate, Scale and Mirror work on the selection: with
    /// nothing selected the clicks choose the objects, then the clicks set the points. The others take their objects from the clicks.
    @Published var modifyTool: ModifyTool? = nil {
        didSet {
            guard modifyTool != oldValue else {
                return
            }
            if modifyTool != nil {
                tool = nil
                picking = false
                selecting = false
                snapping = false
            }
            modifyChoosing = false
            cancelDrawing()
            readout.pick = nil
            Task {
                await refresh()
            }
        }
    }
    /// The tool is asking for objects even though some are selected ("Change objects").
    @Published private(set) var modifyChoosing = false
    /// The base point of a modify tool (the first point of the mirror line), once it was clicked.
    @Published private(set) var modifyBase: ModifyPoint? = nil
    /// The second points of Copy clicked so far, as command text. Move sends its command at the first one.
    @Published private(set) var modifySeconds: [String] = []
    /// The reference point of Scale (step 7.2): its distance from the base point is a factor of 1.
    @Published private(set) var modifyReference: ModifyPoint? = nil
    /// The objects clicked so far by Offset (one) and Fillet and Chamfer (up to two).
    @Published private(set) var modifyPicks: [ModifyPick] = []
    /// Offset: the distance (step 7.3).
    @Published var offsetDistance = 10.0
    /// Fillet: the radius (step 7.5).
    @Published var filletRadius = 10.0
    /// Chamfer: the distances along the first and the second line (step 7.5).
    @Published var chamferFirst = 8.0
    @Published var chamferSecond = 8.0
    /// Mirror: erase the originals (`E`) instead of keeping them.
    @Published var mirrorErasesOriginals = false
    /// The Pick tool: the mouse finds the nearest object instead of drawing (step 6.2).
    @Published var picking = false {
        didSet {
            guard picking != oldValue else {
                return
            }
            if picking {
                tool = nil
                modifyTool = nil
                selecting = false
                snapping = false
            }
            cancelDrawing()
            pickBlock = nil
            readout.pick = nil
            Task {
                await refresh()
            }
        }
    }
    /// The Select tool: a click on an object selects it, a click on empty space starts a rectangle and the
    /// next click ends it (step 6.3). Left to right is a window, right to left is crossing.
    @Published var selecting = false {
        didSet {
            guard selecting != oldValue else {
                return
            }
            if selecting {
                tool = nil
                modifyTool = nil
                picking = false
                snapping = false
            }
            cancelDrawing()
            readout.pick = nil
            Task {
                await refresh()
            }
        }
    }
    /// The Snap tool: the mouse shows the snap under the cursor, with its marker (step 6.4). A click lists the
    /// snaps and sets the point that tangent and perpendicular snaps are measured from.
    @Published var snapping = false {
        didSet {
            guard snapping != oldValue else {
                return
            }
            if snapping {
                tool = nil
                modifyTool = nil
                picking = false
                selecting = false
            }
            cancelDrawing()
            snapOrigin = nil
            pickBlock = nil
            readout.pick = nil
            Task {
                await refresh()
            }
        }
    }
    /// The running snaps that are on.
    @Published var snapKinds = Set(CAD.SnapKind.allCases)
    /// The point being drawn from: the last click of the Snap tool.
    @Published private(set) var snapOrigin: SIMD2<Double>? = nil
    /// What the next result of the Select tool does to the selection.
    @Published var selectCombine = CAD.SelectionCombine.replace
    @Published private(set) var selection = CAD.Selection()
    /// The first corner of the rectangle being made, once the user clicked on empty space.
    @Published private(set) var selectCorner: SIMD2<Double>? = nil
    @Published var polygonSides = 6
    @Published var polygonCircumscribed = false
    @Published var arcMode = ArcMode.threePoints
    /// The polyline tool: the segments clicked from now on are arcs tangent to the previous segment.
    @Published var polylineArcs = false
    @Published var slotWidth = 10.0
    /// Slot tool: the two clicks are the outermost ends (overall) instead of the arc centers.
    @Published var slotOverall = false
    var drawing: Bool {
        tool != nil
    }
    /// True while a tool that works on the selection is waiting for the objects: nothing is selected, or
    /// "Change objects" was pressed.
    var modifyChoosingObjects: Bool {
        guard let modifyTool, modifyTool.usesSelection else {
            return false
        }
        return selection.isEmpty || modifyChoosing
    }
    /// True once the modify tool has something that Cancel would throw away.
    var modifyInProgress: Bool {
        modifyBase != nil || selectCorner != nil || !modifyPicks.isEmpty
    }
    /// What the modify tool wants next.
    var modifyHint: String {
        guard let modifyTool else {
            return ""
        }
        if modifyChoosingObjects {
            return "Click objects to add or remove them, or two corners for a box | Return when done"
        }
        switch modifyTool {
        case .move, .copy, .rotate, .scale, .mirror:
            if modifyBase == nil {
                return modifyTool == .mirror
                    ? "Click the first point of the mirror line (it snaps to ends, middles and centers)"
                    : "Click the base point (it snaps to ends, middles and centers)"
            }
            switch modifyTool {
            case .copy:
                return modifySeconds.isEmpty
                    ? "Click the second point of the first copy"
                    : "Click another second point | Right-click or Return to finish"
            case .rotate:
                return "Click a point: the angle is the direction from the base point"
            case .scale:
                return modifyReference == nil
                    ? "Click a reference point: its distance from the base point is a factor of 1"
                    : "Click the new distance: the factor is that distance over the reference"
            case .mirror:
                return "Click the second point of the mirror line"
            default:
                return "Click the second point"
            }
        case .offset:
            return modifyPicks.isEmpty
                ? "Click the object to offset (the distance is set in the panel)"
                : "Click the side to offset to"
        case .trim:
            return selection.isEmpty
                ? "Click the part to cut away | every drawn object is an edge (select objects to name the edges)"
                : "Click the part to cut away | the selected objects are the edges"
        case .extend:
            return selection.isEmpty
                ? "Click near the end to extend | every drawn object is an edge (select objects to name the edges)"
                : "Click near the end to extend | the selected objects are the edges"
        case .fillet, .chamfer:
            return modifyPicks.isEmpty
                ? "Click the first line, on the part that stays"
                : "Click the second line, on the part that stays"
        case .drag:
            return modifyBase == nil
                ? "Click the end or center to drag (it snaps to ends and centers)"
                : "Move the mouse: the constraints are solved as it moves | click to drop"
        }
    }
    @Published var snapToGrid = false
    @Published private(set) var pending: [SIMD2<Double>] = []

    let gridBatches: [GPUBatch]
    let readout = CursorReadout()
    let previewChannel = PreviewChannel()
    static let snapStep = 5.0
    /// The pick distance of the Pick tool, in screen points.
    static let pickAperture = CAD.defaultPickAperture
    /// Model units per screen point, reported by the canvas. Picking needs it to turn the pick distance
    /// in pixels into model units.
    var viewPixelSize = 0.2
    /// Model units per pixel the circles are flattened for. The canvas shows about 0.2 mm per pixel
    /// at the start, so this keeps circles round after zooming in a few times.
    static let flattenPixelSize = 0.05

    private let builder = Demo()
    private var session = CADSession()
    private var demoBlocks: [DemoInfo.Block] = []
    private var probes: [Demo.Probe] = []
    private var boxes: [Demo.SelectionBox] = []
    private var snapProbes: [Demo.SnapProbe] = []
    private var clickProbes: [Demo.ClickProbe] = []
    /// What the last click of the Pick tool found; cleared by the next command.
    private var pickBlock: DemoInfo.Block? = nil
    private var pickGeneration = 0
    private var cursor: SIMD2<Double>? = nil
    /// For the polyline tool: whether the segment that ends on each clicked point after the first is an arc.
    private var arcFlags: [Bool] = []
    /// Not published: a new rubber band goes to the canvas directly, so it never redraws the window.
    private var previewBatches: [GPUBatch] = [] {
        didSet {
            previewChannel.handler?(previewBatches)
        }
    }
    private var generation = 0
    private var previewRunning = false
    private var previewDirty = false

    init() {
        gridBatches = builder.gridBatches()
    }

    /// Everything the canvas draws, back to front.
    var canvasBatches: [GPUBatch] {
        gridBatches + documentBatches + selectionBatches + overlayBatches
    }

    // MARK: - Demos and commands

    /// Replays a demo's commands on a new, empty document.
    func run(_ demo: Demo.DemoResult) async {
        cancelDrawing()
        session = CADSession()
        history = []
        errorMessage = nil
        demoBlocks = demo.info.blocks
        probes = demo.probes
        boxes = demo.boxes
        snapProbes = demo.snaps
        clickProbes = demo.clicks
        pickBlock = nil
        selection = CAD.Selection()
        await applyParameters(demo)
        for command in demo.commands {
            await send(command)
        }
        await refresh()
    }

    /// Puts a demo's global parameters into the new session and adds a block that lists them with their
    /// values. A parameter that the library refuses is logged like a refused command.
    private func applyParameters(_ demo: Demo.DemoResult) async {
        if let json = demo.parametersJSON {
            do {
                try await session.loadParameters(json: json)
                history.append(HistoryEntry(command: "LOAD PARAMETERS file",
                                            succeeded: true,
                                            message: "parameters file read"))
            } catch {
                history.append(HistoryEntry(command: "LOAD PARAMETERS file",
                                            succeeded: false,
                                            message: "\(error)"))
            }
        }
        for parameter in demo.parameters {
            let text = "PARAMETER \(parameter.name) = \(parameter.expression) [\(parameter.unit.rawValue)]"
            do {
                try await session.setParameter(parameter)
                history.append(HistoryEntry(command: text, succeeded: true, message: nil))
            } catch {
                history.append(HistoryEntry(command: text, succeeded: false, message: "\(error)"))
            }
        }
        let parameters = await session.globalParameters
        guard !parameters.isEmpty else {
            return
        }
        var rows: [DemoInfo.Row] = []
        for parameter in parameters.all {
            var value = "?"
            if let q = parameters.value(of: parameter.name) {
                value = Demo.format(q)
            }
            rows.append(DemoInfo.Row(parameter.name, "\(parameter.expression) = \(value)"))
        }
        demoBlocks.append(DemoInfo.Block(title: "Parameters", rows: rows))
    }

    /// A command typed in the command field.
    func submit(_ text: String) async {
        let command = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !command.isEmpty else {
            return
        }
        await send(command)
        await refresh()
    }

    func undo() async {
        await submit("U")
    }
    func redo() async {
        await submit("REDO")
    }

    private func send(_ command: String) async {
        pickBlock = nil
        let result = await session.execute(command)
        if result.succeeded {
            errorMessage = nil
            history.append(HistoryEntry(command: command,
                                        succeeded: true,
                                        message: result.messages.first?.text))
        } else {
            let message = result.errorMessage ?? result.messages.first
            var text = message?.text ?? "The command failed"
            if let range = message?.range {
                text += " (column \(range.lowerBound + 1))"
            }
            errorMessage = text
            history.append(HistoryEntry(command: command, succeeded: false, message: text))
        }
    }

    /// Redraws the document from a fresh snapshot.
    private func refresh() async {
        let snapshot = await session.snapshot()
        let batch = snapshot.renderBatch(pixelSize: Workspace.flattenPixelSize, origin: .zero)
        documentBatches = builder.gpuBatches(from: batch)
            + builder.gpuBatches(from: snapshot.dimensionBatch(style: .drafting,
                                                               pixelSize: Workspace.flattenPixelSize))
        canUndo = await session.canUndo
        canRedo = await session.canRedo

        let space = snapshot.document.modelSpace
        let document = DemoInfo.Block(title: "Document", rows: [
            .init("Revision", "\(snapshot.revision)"),
            .init("Points", "\(space.points.count)"),
            .init("Objects", "\(space.entities.count)"),
            .init("Undo / Redo", "\(canUndo ? "yes" : "no") / \(canRedo ? "yes" : "no")")
        ])
        var blocks = demoBlocks + [document]
        if let probeBlock = await evaluateProbes() {
            blocks.append(probeBlock)
        }
        if let boxBlock = await evaluateBoxes() {
            blocks.append(boxBlock)
        }
        if let snapBlock = await evaluateSnapProbes() {
            blocks.append(snapBlock)
        }
        if let clickBlock = await evaluateClickProbes() {
            blocks.append(clickBlock)
        }
        selection = selection.pruned(in: snapshot.document)
        if selection.isEmpty {
            selectionBatches = []
        } else {
            let batch = snapshot.renderBatch(pixelSize: Workspace.flattenPixelSize,
                                             origin: .zero,
                                             entities: selection.ids)
            selectionBatches = builder.gpuBatches(from: batch, color: Demo.selectedColor)
        }
        if selecting || !selection.isEmpty {
            blocks.append(DemoInfo.Block(title: "Selection", rows: [
                .init("Objects", "\(selection.count)"),
                .init("References", selection.isEmpty ? "none" : Workspace.shortened(selection.references))
            ]))
        }
        if let modifyTool {
            var rows: [DemoInfo.Row] = []
            switch modifyTool {
            case .offset:
                rows.append(.init("Distance", Demo.format(offsetDistance)))
            case .fillet:
                rows.append(.init("Radius", Demo.format(filletRadius)))
            case .chamfer:
                rows.append(.init("Distances", "\(Demo.format(chamferFirst)) and \(Demo.format(chamferSecond))"))
            case .trim, .extend:
                rows.append(.init("Edges", selection.isEmpty ? "all drawn objects" : Workspace.shortened(selection.references)))
            case .drag:
                rows.append(.init("Point", modifyBase?.text ?? "none"))
            default:
                rows.append(.init("Objects", selection.isEmpty ? "none" : Workspace.shortened(selection.references)))
            }
            if let modifyBase, modifyTool != .drag {
                rows.append(.init(modifyTool == .mirror ? "Mirror line from" : "Base point", modifyBase.text))
            }
            if let modifyReference {
                rows.append(.init("Reference point", modifyReference.text))
            }
            if !modifyPicks.isEmpty {
                rows.append(.init("Clicked", modifyPicks.map { $0.reference }.joined(separator: " ")))
            }
            if !modifySeconds.isEmpty {
                rows.append(.init("Second points", Workspace.shortened(modifySeconds.joined(separator: " "))))
            }
            blocks.append(DemoInfo.Block(title: modifyTool.title, rows: rows))
        }
        if let pickBlock {
            blocks.append(pickBlock)
        }
        info = DemoInfo(blocks: blocks)
    }

    // MARK: - Picking

    /// Asks the library for every probe of the demo, draws the answers and returns them as a block for the panel.
    private func evaluateProbes() async -> DemoInfo.Block? {
        guard !probes.isEmpty else {
            overlayBatches = []
            return nil
        }
        let snapshot = await session.snapshot()
        var rows: [DemoInfo.Row] = []
        var vertices: [RenderVertex] = []
        for (index, probe) in probes.enumerated() {
            let found = await session.pickCandidates(at: probe.point,
                                                     aperture: probe.aperture,
                                                     pixelSize: probe.pixelSize)
            let label = "\(index + 1). \(probe.name)"
            guard let hit = found.first else {
                rows.append(DemoInfo.Row(label, "nothing within \(Demo.format(probe.radius)) mm"))
                vertices += Demo.ringVertices(center: probe.point, radius: probe.radius, color: Demo.probeMissColor)
                vertices += Demo.crossVertices(center: probe.point,
                                               size: probe.radius * 0.25,
                                               color: Demo.probeMissColor)
                continue
            }
            var value = "\(hit.reference) \(Workspace.kindName(of: hit.entity, in: snapshot)), \(Demo.format(hit.distance)) mm"
            if found.count > 1 {
                value += ", \(found.count) found"
            }
            rows.append(DemoInfo.Row(label, value))
            vertices += Demo.ringVertices(center: probe.point, radius: probe.radius, color: Demo.probeHitColor)
            vertices += Demo.crossVertices(center: probe.point, size: probe.radius * 0.25, color: Demo.probeHitColor)
            vertices += Demo.segmentVertices(from: probe.point, to: hit.point, color: Demo.pickColor)
        }
        if let batch = builder.makeBatch(vertices) {
            overlayBatches = [batch]
        } else {
            overlayBatches = []
        }
        return DemoInfo.Block(title: "Probes", rows: rows)
    }

    /// Draws each selection rectangle of the demo with the objects it selects, in the colour of the box,
    /// and returns the answers as a block for the panel. Adds to `overlayBatches`.
    private func evaluateBoxes() async -> DemoInfo.Block? {
        guard !boxes.isEmpty else {
            return nil
        }
        let snapshot = await session.snapshot()
        var rows: [DemoInfo.Row] = []
        for (index, box) in boxes.enumerated() {
            let mode = box.mode
            let found = await session.select(dragFrom: box.from, to: box.to)
            let name = mode == .window ? "window" : "crossing"
            let label = "\(index + 1). \(box.name)"
            if found.isEmpty {
                rows.append(DemoInfo.Row(label, "nothing (\(name))"))
            } else {
                let text = found.map { "#\($0)" }.joined(separator: " ")
                rows.append(DemoInfo.Row(label, "\(found.count): " + Workspace.shortened(text)))
                let batch = snapshot.renderBatch(pixelSize: Workspace.flattenPixelSize,
                                                 origin: .zero,
                                                 entities: Set(found))
                overlayBatches += builder.gpuBatches(from: batch, color: Demo.boxColor(mode))
            }
            let outline = Demo.rectangleVertices(from: box.from, to: box.to, color: Demo.boxColor(mode))
            if let b = builder.makeBatch(outline, isDashed: mode == .crossing, dashLength: 2) {
                overlayBatches.append(b)
            }
        }
        return DemoInfo.Block(title: "Selection boxes", rows: rows)
    }

    private static func shortened(_ text: String, limit: Int = 48) -> String {
        guard text.count > limit else {
            return text
        }
        return String(text.prefix(limit)) + "..."
    }

    private static func kindName(of entity: CAD.ID, in snapshot: CAD.Snapshot) -> String {
        guard let curve = snapshot.document.modelSpace.entities[entity]?.curve else {
            return "object"
        }
        return Demo.kindName(of: curve)
    }

    /// Finds the object under the cursor and draws it in the pick colour, with a ring of the pick distance.
    private func updatePick(whileSelecting: Bool = false) {
        pickGeneration += 1
        let token = pickGeneration
        guard picking || whileSelecting, let cursor else {
            previewBatches = []
            readout.pick = picking ? "Pick: move over the canvas" : nil
            return
        }
        let pixelSize = viewPixelSize
        Task {
            let snapshot = await session.snapshot()
            guard token == pickGeneration else {
                return
            }
            let radius = Workspace.pickAperture * pixelSize
            let hits = snapshot.pickCandidates(at: cursor,
                                               aperture: Workspace.pickAperture,
                                               pixelSize: pixelSize)
            var batches: [GPUBatch] = []
            var vertices: [RenderVertex] = []
            if let hit = hits.first {
                let batch = snapshot.renderBatch(pixelSize: Workspace.flattenPixelSize,
                                                 origin: .zero,
                                                 entities: [hit.entity])
                batches += builder.gpuBatches(from: batch, color: Demo.pickColor)
                vertices += Demo.ringVertices(center: cursor, radius: radius, color: Demo.probeHitColor)
                vertices += Demo.crossVertices(center: hit.point, size: radius * 0.5, color: Demo.pickColor)
                var text = "Pick \(hit.reference) \(Workspace.kindName(of: hit.entity, in: snapshot)), \(Demo.format(hit.distance)) mm"
                if hits.count > 1 {
                    text += ", \(hits.count) found"
                }
                readout.pick = text
            } else {
                vertices += Demo.ringVertices(center: cursor, radius: radius, color: Demo.probeMissColor)
                readout.pick = "Pick: nothing within \(Demo.format(Workspace.pickAperture)) px"
            }
            if let ring = builder.makeBatch(vertices) {
                batches.append(ring)
            }
            previewBatches = batches
        }
    }

    /// Draws the snap queries of the demo: a ring of the snap distance, the marker of the snap found and a
    /// line to it, and the origin of the tangent and perpendicular snaps. Adds to `overlayBatches`.
    private func evaluateSnapProbes() async -> DemoInfo.Block? {
        guard !snapProbes.isEmpty else {
            return nil
        }
        var rows: [DemoInfo.Row] = []
        var vertices: [RenderVertex] = []
        for (index, probe) in snapProbes.enumerated() {
            let found = await session.snapCandidates(at: probe.point,
                                                     aperture: probe.aperture,
                                                     pixelSize: probe.pixelSize,
                                                     from: probe.from,
                                                     kinds: probe.kinds ?? Set(CAD.SnapKind.allCases))
            let label = "\(index + 1). \(probe.name)"
            if let from = probe.from {
                vertices += Demo.crossVertices(center: from, size: probe.radius * 0.5, color: Demo.pickColor)
            }
            guard let best = found.first else {
                rows.append(DemoInfo.Row(label, "nothing within \(Demo.format(probe.radius)) mm"))
                vertices += Demo.ringVertices(center: probe.point, radius: probe.radius, color: Demo.probeMissColor)
                continue
            }
            var value = Demo.snapName(best.kind)
            if let reference = best.reference {
                value += " " + reference
            }
            if found.count > 1 {
                value += ", \(found.count) found"
            }
            rows.append(DemoInfo.Row(label, value))
            vertices += Demo.ringVertices(center: probe.point, radius: probe.radius, color: Demo.probeHitColor)
            vertices += Demo.segmentVertices(from: probe.point, to: best.point, color: Demo.probeHitColor)
            vertices += Demo.snapMarkerVertices(kind: best.kind,
                                                at: best.point,
                                                size: probe.radius * 0.4,
                                                color: Demo.snapColor)
            if let from = probe.from, best.kind == .tangent || best.kind == .perpendicular {
                vertices += Demo.segmentVertices(from: from, to: best.point, color: Demo.pickColor)
            }
        }
        if let batch = builder.makeBatch(vertices) {
            overlayBatches.append(batch)
        }
        return DemoInfo.Block(title: "Snaps", rows: rows)
    }

    /// Turns each click of the demo into command text with the library, previews the command with that text
    /// and draws the answer: a ring and the marker of the snap (or the picked object) for the click, the
    /// geometry the command would add in orange, and the objects it would erase in red. Adds to
    /// `overlayBatches`. Nothing is run: the document is not changed.
    private func evaluateClickProbes() async -> DemoInfo.Block? {
        guard !clickProbes.isEmpty else {
            return nil
        }
        let snapshot = await session.snapshot()
        var rows: [DemoInfo.Row] = []
        var vertices: [RenderVertex] = []
        var batches: [GPUBatch] = []
        for (index, probe) in clickProbes.enumerated() {
            let label = "\(index + 1). \(probe.name)"
            let click: CAD.ClickReference?
            switch probe.target {
            case .point:
                click = await session.pointReference(at: probe.point,
                                                     aperture: probe.aperture,
                                                     pixelSize: probe.pixelSize,
                                                     from: probe.from,
                                                     kinds: probe.kinds ?? Set(CAD.SnapKind.allCases))
            case .object:
                click = await session.objectReference(at: probe.point,
                                                      aperture: probe.aperture,
                                                      pixelSize: probe.pixelSize)
            }
            if let from = probe.from {
                vertices += Demo.crossVertices(center: from, size: probe.radius * 0.5, color: Demo.pickColor)
            }

            let text: String
            if let click {
                text = click.text
                vertices += Demo.ringVertices(center: probe.point, radius: probe.radius, color: Demo.probeHitColor)
                vertices += Demo.segmentVertices(from: probe.point, to: click.point, color: Demo.probeHitColor)
                if case .snap(let kind) = click.source {
                    vertices += Demo.snapMarkerVertices(kind: kind,
                                                        at: click.point,
                                                        size: probe.radius * 0.4,
                                                        color: Demo.snapColor)
                }
            } else if probe.target == .point {
                // Nothing to snap to: the click itself, as coordinates.
                text = Demo.format(probe.point)
                vertices += Demo.ringVertices(center: probe.point, radius: probe.radius, color: Demo.probeMissColor)
                vertices += Demo.crossVertices(center: probe.point, size: probe.radius * 0.25, color: Demo.probeMissColor)
            } else {
                rows.append(DemoInfo.Row(label, "nothing within \(Demo.format(probe.radius)) mm"))
                vertices += Demo.ringVertices(center: probe.point, radius: probe.radius, color: Demo.probeMissColor)
                continue
            }

            let command = probe.command.replacingOccurrences(of: "{}", with: text)
            var value = text
            if click == nil {
                value += " (no snap: the click)"
            } else if click?.isReference == false {
                value += " (coordinates)"
            }
            rows.append(DemoInfo.Row(label, value))
            let preview = await session.preview(command, pixelSize: Workspace.flattenPixelSize)
            if preview.succeeded {
                rows.append(DemoInfo.Row("   runs", command))
                batches += builder.gpuBatches(from: preview.batch, color: Demo.previewColor)
                if !preview.removedEntities.isEmpty {
                    let removed = snapshot.renderBatch(pixelSize: Workspace.flattenPixelSize,
                                                       origin: .zero,
                                                       entities: preview.removedEntities)
                    batches += builder.gpuBatches(from: removed, color: Demo.probeMissColor)
                }
            } else {
                rows.append(DemoInfo.Row("   refused", preview.messages.first?.text ?? command))
            }
        }
        if let batch = builder.makeBatch(vertices) {
            overlayBatches.append(batch)
        }
        overlayBatches += batches
        return DemoInfo.Block(title: "Clicks", rows: rows)
    }

    /// The Snap tool under the mouse: the snap marker, a ring of the snap distance, and a line from the origin.
    private func updateSnapHover() {
        pickGeneration += 1
        let token = pickGeneration
        guard snapping, let cursor else {
            previewBatches = []
            readout.pick = nil
            return
        }
        let pixelSize = viewPixelSize
        let origin = snapOrigin
        let kinds = snapKinds
        Task {
            let snapshot = await session.snapshot()
            guard token == pickGeneration else {
                return
            }
            let radius = CAD.defaultSnapAperture * pixelSize
            let best = snapshot.snap(at: cursor, pixelSize: pixelSize, from: origin, kinds: kinds)
            var vertices: [RenderVertex] = []
            if let origin {
                vertices += Demo.crossVertices(center: origin, size: radius * 0.5, color: Demo.pickColor)
                vertices += Demo.segmentVertices(from: origin, to: best?.point ?? cursor, color: Demo.previewColor)
            }
            if let best {
                vertices += Demo.ringVertices(center: cursor, radius: radius, color: Demo.probeHitColor)
                vertices += Demo.snapMarkerVertices(kind: best.kind,
                                                    at: best.point,
                                                    size: radius * 0.4,
                                                    color: Demo.snapColor)
                var text = "Snap " + Demo.snapName(best.kind)
                if let reference = best.reference {
                    text += " " + reference
                }
                readout.pick = text
            } else {
                vertices += Demo.ringVertices(center: cursor, radius: radius, color: Demo.probeMissColor)
                readout.pick = "Snap: nothing within \(Demo.format(CAD.defaultSnapAperture)) px"
            }
            if let batch = builder.makeBatch(vertices) {
                previewBatches = [batch]
            } else {
                previewBatches = []
            }
        }
    }

    /// A click of the Snap tool: lists the snaps within reach, and makes the snap (or the click) the origin
    /// of tangent and perpendicular snaps.
    private func clickSnap(_ point: SIMD2<Double>) {
        let pixelSize = viewPixelSize
        let origin = snapOrigin
        let kinds = snapKinds
        Task {
            let snapshot = await session.snapshot()
            let found = snapshot.snapCandidates(at: point, pixelSize: pixelSize, from: origin, kinds: kinds)
            var rows: [DemoInfo.Row] = [.init("At", Demo.format(point))]
            if let origin {
                rows.append(.init("From", Demo.format(origin)))
            }
            if let best = found.first {
                rows.append(.init("Snap", Demo.snapName(best.kind)))
                rows.append(.init("Point", Demo.format(best.point)))
                rows.append(.init("Reference", best.reference ?? "none"))
                rows.append(.init("Command text", best.commandText))
                rows.append(.init("Candidates", Workspace.shortened(found.map { Demo.snapName($0.kind) }.joined(separator: ", "))))
                snapOrigin = best.point
            } else {
                rows.append(.init("Snap", "nothing within \(Demo.format(CAD.defaultSnapAperture)) px"))
                snapOrigin = point
            }
            pickBlock = DemoInfo.Block(title: "Snap", rows: rows)
            await refresh()
        }
    }

    func clearSnapOrigin() {
        snapOrigin = nil
    }

    /// The Select tool under the mouse: the rectangle being made, with the objects it would select, or
    /// (before the first corner) the object a click would select.
    private func updateSelectHover() {
        pickGeneration += 1
        let token = pickGeneration
        guard selecting || modifyChoosingObjects, let cursor else {
            previewBatches = []
            readout.pick = nil
            return
        }
        guard let corner = selectCorner else {
            updatePick(whileSelecting: true)
            return
        }
        Task {
            let snapshot = await session.snapshot()
            guard token == pickGeneration else {
                return
            }
            let mode = CAD.BoxSelectionMode.forDrag(from: corner, to: cursor)
            let found = snapshot.select(dragFrom: corner, to: cursor)
            var batches: [GPUBatch] = []
            if !found.isEmpty {
                let batch = snapshot.renderBatch(pixelSize: Workspace.flattenPixelSize,
                                                 origin: .zero,
                                                 entities: Set(found))
                batches += builder.gpuBatches(from: batch, color: Demo.pickColor)
            }
            let outline = Demo.rectangleVertices(from: corner, to: cursor, color: Demo.boxColor(mode))
            if let b = builder.makeBatch(outline, isDashed: mode == .crossing, dashLength: 2) {
                batches.append(b)
            }
            readout.pick = "\(mode == .window ? "Window" : "Crossing"): \(found.count) objects"
            previewBatches = batches
        }
    }

    /// A click of the Select tool: on an object it selects it, on empty space it starts a rectangle,
    /// and with a rectangle started it ends it. The result is combined as `selectCombine` says.
    private func clickSelect(_ point: SIMD2<Double>, combine: CAD.SelectionCombine? = nil) {
        let pixelSize = viewPixelSize
        let how = combine ?? selectCombine
        Task {
            let snapshot = await session.snapshot()
            if let corner = selectCorner {
                selectCorner = nil
                selection.apply(snapshot.select(dragFrom: corner, to: point), how)
                previewBatches = []
            } else if let hit = snapshot.pick(at: point, aperture: Workspace.pickAperture, pixelSize: pixelSize) {
                selection.apply(hit, how)
            } else {
                selectCorner = point
            }
            await refresh()
        }
    }

    func clearSelection() {
        selection.clear()
        Task {
            await refresh()
        }
    }

    /// A click of the Pick tool: lists what is within the pick distance, nearest first.
    private func clickPick(_ point: SIMD2<Double>) {
        let pixelSize = viewPixelSize
        Task {
            let snapshot = await session.snapshot()
            let hits = snapshot.pickCandidates(at: point,
                                               aperture: Workspace.pickAperture,
                                               pixelSize: pixelSize)
            guard let hit = hits.first else {
                pickBlock = DemoInfo.Block(title: "Pick", rows: [
                    .init("At", Demo.format(point)),
                    .init("Found", "nothing within \(Demo.format(Workspace.pickAperture)) px")
                ])
                await refresh()
                return
            }
            pickBlock = DemoInfo.Block(title: "Pick", rows: [
                .init("At", Demo.format(point)),
                .init("Object", "\(hit.reference) \(Workspace.kindName(of: hit.entity, in: snapshot))"),
                .init("Nearest point", Demo.format(hit.point)),
                .init("Distance", "\(Demo.format(hit.distance)) mm = \(Demo.format(hit.distance / pixelSize)) px"),
                .init("Candidates", hits.map { $0.reference }.joined(separator: " "))
            ])
            await refresh()
        }
    }

    // MARK: - Saving

    /// The document as the native JSON file.
    func savedJSON() async -> String {
        (try? await session.save()) ?? ""
    }

    /// Saves the document to JSON and opens that text again, to show that the line survives a reload.
    /// Undo and redo start over, as they do after opening any file.
    func reloadFromJSON() async {
        do {
            let text = try await session.save()
            try await session.load(json: text)
            errorMessage = nil
            history.append(HistoryEntry(command: "(saved to JSON and loaded again)",
                                        succeeded: true,
                                        message: "\(text.utf8.count) bytes; undo and redo start over"))
            await refresh()
        } catch {
            errorMessage = "\(error)"
        }
    }

    // MARK: - Drawing with the mouse

    private func snapped(_ p: SIMD2<Double>) -> SIMD2<Double> {
        guard snapToGrid else {
            return p
        }
        let s = Workspace.snapStep
        return SIMD2((p.x / s).rounded() * s, (p.y / s).rounded() * s)
    }

    func hover(_ point: SIMD2<Double>?) {
        cursor = point.map(snapped)
        readout.point = cursor
        if snapping {
            updateSnapHover()
        } else if selecting || modifyChoosingObjects {
            updateSelectHover()
        } else if picking {
            updatePick()
        } else {
            updatePreview()
        }
    }

    func click(_ point: SIMD2<Double>) {
        if snapping {
            clickSnap(point)
            return
        }
        if selecting {
            clickSelect(point)
            return
        }
        if picking {
            clickPick(point)
            return
        }
        if let modifyTool {
            clickModify(modifyTool, point)
            return
        }
        guard let tool else {
            return
        }
        let p = snapped(point)
        if let last = pending.last, last.distance(to: p) < 1e-9 {
            return
        }
        if tool == .polyline && !pending.isEmpty {
            arcFlags.append(polylineArcs)
        }
        pending.append(p)

        // A point is complete after one click, an arc after three, the other shapes after two;
        // a line, polyline or spline goes on until it is finished.
        if tool.clicksNeeded > 0 && pending.count == tool.clicksNeeded {
            guard let command = shapeCommand(tool, pending) else {
                pending.removeLast()
                return
            }
            cancelDrawing()
            Task {
                await send(command)
                await refresh()
            }
            return
        }
        updatePreview()
    }

    /// Sends the points clicked so far as one LINE, PLINE or SPLINE command, which is one undo step.
    /// With `close`, the last segment goes back to the first point. Only the line, polyline and spline tools use this.
    func finish(close: Bool = false) async {
        if let modifyTool {
            await finishModify(modifyTool)
            return
        }
        guard tool == .line || tool == .polyline || tool == .spline, pending.count >= 2 else {
            cancelDrawing()
            return
        }
        var command: String
        if tool == .polyline {
            command = Workspace.plineCommand(pending, arcs: arcFlags)
        } else if tool == .spline {
            command = Workspace.splineCommand(pending)
        } else {
            command = Workspace.lineCommand(pending)
        }
        if close && pending.count >= 3 {
            command += " C"
        }
        cancelDrawing()
        await send(command)
        await refresh()
    }

    func cancelDrawing() {
        generation += 1
        selectCorner = nil
        pending = []
        arcFlags = []
        modifyBase = nil
        modifySeconds = []
        modifyReference = nil
        modifyPicks = []
        previewBatches = []
    }

    // MARK: - Modify tools (phase 7)

    /// The text and place of a click for a modify tool: the best snap in reach as the library writes it
    /// (`#11.center`), or the click itself as coordinates.
    private func modifyHit(at point: SIMD2<Double>,
                           from origin: SIMD2<Double>?) async -> (text: String, position: SIMD2<Double>, kind: CAD.SnapKind?) {
        let click = await session.pointReference(at: point,
                                                 aperture: CAD.defaultSnapAperture,
                                                 pixelSize: viewPixelSize,
                                                 from: origin,
                                                 kinds: snapKinds)
        guard let click else {
            return (Demo.format(point), point, nil)
        }
        var kind: CAD.SnapKind? = nil
        if case .snap(let found) = click.source {
            kind = found
        }
        return (click.text, click.point, kind)
    }

    /// A click of a modify tool. For the tools that work on the selection, a click first toggles objects in the
    /// selection (a click on empty space starts a box) and then sets points. The others click their objects.
    private func clickModify(_ modify: ModifyTool, _ raw: SIMD2<Double>) {
        if modifyChoosingObjects {
            clickSelect(raw, combine: .toggle)
            return
        }
        let point = snapped(raw)
        if modify == .drag {
            clickDrag(point)
        } else if modify.usesSelection {
            clickModifyPoint(modify, point)
        } else {
            clickModifyObject(modify, point)
        }
    }

    /// Move, Copy, Rotate, Scale and Mirror: the first click is the base point (the first point of the mirror
    /// line). Move, Rotate, Scale (after a reference point) and Mirror send their command at the next click; Copy
    /// collects second points until it is finished.
    private func clickModifyPoint(_ modify: ModifyTool, _ point: SIMD2<Double>) {
        Task {
            let hit = await modifyHit(at: point, from: modifyBase?.position)
            guard let base = modifyBase else {
                modifyBase = ModifyPoint(text: hit.text, position: hit.position)
                await refresh()
                updatePreview()
                return
            }
            if modify == .scale && modifyReference == nil {
                guard base.position.distance(to: hit.position) > 1e-9 else {
                    return
                }
                modifyReference = ModifyPoint(text: hit.text, position: hit.position)
                await refresh()
                updatePreview()
                return
            }
            if modify == .copy {
                modifySeconds.append(hit.text)
                await refresh()
                updatePreview()
                return
            }
            guard let command = pointCommand(modify, base: base, hit: (hit.text, hit.position)) else {
                return
            }
            await sendModify(command)
        }
    }

    /// The command of a tool that works on the selection, with `hit` as the newest click. Nil while a click is
    /// still missing or the click can not make a value (a factor or an angle needs a distance from the base point).
    private func pointCommand(_ modify: ModifyTool,
                              base: ModifyPoint,
                              hit: (text: String, position: SIMD2<Double>)) -> String? {
        let objects = selection.references
        switch modify {
        case .move, .copy:
            let seconds = (modify == .copy ? modifySeconds : []) + [hit.text]
            return "\(modify.command) \(objects) \(base.text) " + seconds.joined(separator: " ")
        case .rotate:
            let d = hit.position - base.position
            guard base.position.distance(to: hit.position) > 1e-9 else {
                return nil
            }
            let degrees = atan2(d.y, d.x) * 180 / Double.pi
            return "ROTATE \(objects) \(base.text) \(Demo.format(degrees))"
        case .scale:
            guard let reference = modifyReference else {
                return nil
            }
            let r = base.position.distance(to: reference.position)
            let t = base.position.distance(to: hit.position)
            guard r > 1e-9, t > 1e-9 else {
                return nil
            }
            return "SCALE \(objects) \(base.text) \(Demo.format(t / r))"
        case .mirror:
            return "MIRROR \(objects) \(base.text) \(hit.text)" + (mirrorErasesOriginals ? " E" : "")
        default:
            return nil
        }
    }

    /// Drag (step 9.7): the first click takes a point of the model (`#4.end`, `#11.center`); the second drops it
    /// where the mouse is, with `DRAG #4.end x,y`.
    private func clickDrag(_ point: SIMD2<Double>) {
        Task {
            guard let base = modifyBase else {
                let hit = await modifyHit(at: point, from: nil)
                guard hit.kind != nil, hit.text.hasPrefix("#") else {
                    return
                }
                modifyBase = ModifyPoint(text: hit.text, position: hit.position)
                await refresh()
                updatePreview()
                return
            }
            await sendModify("DRAG \(base.text) \(Demo.format(point))")
        }
    }

    /// Drag: before the click, a ring on the point a click would take; after it, `DRAG` previewed at the
    /// cursor, which is the live solve.
    private func previewDrag(cursor: SIMD2<Double>, token: Int) async {
        var vertices: [RenderVertex] = []
        var batches: [GPUBatch] = []
        if let base = modifyBase {
            vertices += Demo.segmentVertices(from: base.position, to: cursor, color: Demo.pickColor)
            let result = await session.preview("DRAG \(base.text) \(Demo.format(cursor))",
                                               pixelSize: Workspace.flattenPixelSize)
            guard token == generation else {
                return
            }
            if result.succeeded {
                batches += builder.gpuBatches(from: result.batch, color: Demo.previewColor)
            }
        } else {
            let hit = await modifyHit(at: cursor, from: nil)
            guard token == generation else {
                return
            }
            if let kind = hit.kind, hit.text.hasPrefix("#") {
                let radius = CAD.defaultSnapAperture * viewPixelSize
                vertices += Demo.snapMarkerVertices(kind: kind, at: hit.position, size: radius * 0.4, color: Demo.snapColor)
            }
        }
        if let marker = builder.makeBatch(vertices) {
            batches.append(marker)
        }
        previewBatches = batches
    }

    /// Offset, Trim, Extend, Fillet and Chamfer: every click is on an object. Offset then wants a click on the
    /// side (any point); Trim and Extend send at once; Fillet and Chamfer send at the second line.
    private func clickModifyObject(_ modify: ModifyTool, _ point: SIMD2<Double>) {
        Task {
            if modify == .offset, let first = modifyPicks.first {
                await sendModify("OFFSET \(Demo.format(offsetDistance)) \(first.reference) \(Demo.format(point))")
                return
            }
            let snapshot = await session.snapshot()
            guard let hit = snapshot.objectReference(at: point,
                                                     aperture: Workspace.pickAperture,
                                                     pixelSize: viewPixelSize) else {
                return
            }
            let pick = ModifyPick(reference: hit.text, point: hit.point, entity: hit.entity)
            switch modify {
            case .trim, .extend:
                await sendModify(edgeCommand(modify, object: pick))
            case .fillet, .chamfer:
                if let first = modifyPicks.first {
                    await sendModify(cornerCommand(modify, first, pick))
                } else {
                    modifyPicks = [pick]
                    await refresh()
                    updatePreview()
                }
            default:
                modifyPicks = [pick]
                await refresh()
                updatePreview()
            }
        }
    }

    /// `TRIM #4 #6 #9 30,5`: the selected objects are the edges, the clicked object comes last, then the click.
    /// With nothing selected no edge is named and every drawn object is one.
    private func edgeCommand(_ modify: ModifyTool, object: ModifyPick) -> String {
        let edges = selection.sorted.map { "#\($0)" }.filter { $0 != object.reference }
        return ([modify.command] + edges + [object.reference, Demo.format(object.point)]).joined(separator: " ")
    }

    /// `FILLET 10 #4 20,0 #6 60,30` or `CHAMFER 8 8 #4 20,0 #6 60,30`.
    private func cornerCommand(_ modify: ModifyTool, _ a: ModifyPick, _ b: ModifyPick) -> String {
        let sizes = modify == .fillet
            ? Demo.format(filletRadius)
            : "\(Demo.format(chamferFirst)) \(Demo.format(chamferSecond))"
        return "\(modify.command) \(sizes) \(a.reference) \(Demo.format(a.point)) \(b.reference) \(Demo.format(b.point))"
    }

    /// Return or a right click: ends the choice of objects, or sends the COPY with the second points so far.
    /// For the other tools it drops what was clicked so far.
    private func finishModify(_ modify: ModifyTool) async {
        if modifyChoosingObjects {
            guard !selection.isEmpty else {
                return
            }
            modifyChoosing = false
            cancelDrawing()
            await refresh()
            updatePreview()
            return
        }
        if modify == .copy, let base = modifyBase, !modifySeconds.isEmpty {
            await sendModify("COPY \(selection.references) \(base.text) " + modifySeconds.joined(separator: " "))
            return
        }
        cancelDrawing()
        await refresh()
    }

    /// Goes back to choosing the objects, with the selection as it is.
    func chooseModifyObjects() {
        modifyChoosing = true
        cancelDrawing()
        Task {
            await refresh()
        }
    }

    private func sendModify(_ command: String) async {
        cancelDrawing()
        await send(command)
        await refresh()
        updatePreview()
    }

    /// The rubber band of a modify tool, in orange.
    private func previewModify(_ modify: ModifyTool, token: Int) async {
        guard let cursor, !modifyChoosingObjects else {
            previewBatches = []
            return
        }
        if modify == .drag {
            await previewDrag(cursor: cursor, token: token)
        } else if modify.usesSelection {
            await previewPointModify(modify, cursor: cursor, token: token)
        } else {
            await previewObjectModify(modify, cursor: cursor, token: token)
        }
    }

    /// Move, Copy, Rotate, Scale, Mirror: a ring on the snap in reach, a line from the base point, and the
    /// command with the cursor as the newest click.
    private func previewPointModify(_ modify: ModifyTool, cursor: SIMD2<Double>, token: Int) async {
        let base = modifyBase
        let hit = await modifyHit(at: cursor, from: base?.position)
        guard token == generation else {
            return
        }
        let radius = CAD.defaultSnapAperture * viewPixelSize
        var vertices: [RenderVertex] = []
        var batches: [GPUBatch] = []
        if let kind = hit.kind {
            vertices += Demo.snapMarkerVertices(kind: kind, at: hit.position, size: radius * 0.4, color: Demo.snapColor)
        }
        if let base {
            vertices += Demo.segmentVertices(from: base.position, to: hit.position, color: Demo.pickColor)
            if let reference = modifyReference {
                vertices += Demo.segmentVertices(from: base.position, to: reference.position, color: Demo.snapColor)
            }
            if let command = pointCommand(modify, base: base, hit: (hit.text, hit.position)) {
                let result = await session.preview(command, pixelSize: Workspace.flattenPixelSize)
                guard token == generation else {
                    return
                }
                if result.succeeded {
                    batches += builder.gpuBatches(from: result.batch, color: Demo.previewColor)
                }
            }
        }
        if let marker = builder.makeBatch(vertices) {
            batches.append(marker)
        }
        previewBatches = batches
    }

    /// Offset, Trim, Extend, Fillet, Chamfer: the object under the cursor in cyan (the one a click would take),
    /// an object already clicked in blue, and the command with the cursor as its newest click in orange.
    private func previewObjectModify(_ modify: ModifyTool, cursor: SIMD2<Double>, token: Int) async {
        let snapshot = await session.snapshot()
        guard token == generation else {
            return
        }
        // Offset, once its object is clicked, wants a side and not another object.
        let wantsObject = !(modify == .offset && !modifyPicks.isEmpty)
        var hovered: ModifyPick? = nil
        if wantsObject, let hit = snapshot.objectReference(at: cursor,
                                                          aperture: Workspace.pickAperture,
                                                          pixelSize: viewPixelSize) {
            hovered = ModifyPick(reference: hit.text, point: hit.point, entity: hit.entity)
        }
        var batches: [GPUBatch] = []
        for pick in modifyPicks {
            if let entity = pick.entity {
                let batch = snapshot.renderBatch(pixelSize: Workspace.flattenPixelSize, origin: .zero, entities: [entity])
                batches += builder.gpuBatches(from: batch, color: Demo.selectedColor)
            }
        }
        if let entity = hovered?.entity {
            let batch = snapshot.renderBatch(pixelSize: Workspace.flattenPixelSize, origin: .zero, entities: [entity])
            batches += builder.gpuBatches(from: batch, color: Demo.pickColor)
        }
        var command: String? = nil
        switch modify {
        case .offset:
            if let first = modifyPicks.first {
                command = "OFFSET \(Demo.format(offsetDistance)) \(first.reference) \(Demo.format(cursor))"
            }
        case .trim, .extend:
            if let hovered {
                command = edgeCommand(modify, object: hovered)
            }
        case .fillet, .chamfer:
            if let first = modifyPicks.first, let hovered {
                command = cornerCommand(modify, first, hovered)
            }
        default:
            break
        }
        if let command {
            let result = await session.preview(command, pixelSize: Workspace.flattenPixelSize)
            guard token == generation else {
                return
            }
            if result.succeeded {
                batches += builder.gpuBatches(from: result.batch, color: Demo.previewColor)
            }
        }
        previewBatches = batches
    }

    private static func lineCommand(_ points: [SIMD2<Double>]) -> String {
        "LINE " + points.map { Demo.format($0) }.joined(separator: " ")
    }

    private static func splineCommand(_ points: [SIMD2<Double>]) -> String {
        "SPLINE " + points.map { Demo.format($0) }.joined(separator: " ")
    }

    /// A PLINE command. `arcs[i]` says whether the segment that ends on `points[i + 1]` is an arc tangent
    /// to the one before it. The mode word (A or L) is only written when the kind of segment changes.
    private static func plineCommand(_ points: [SIMD2<Double>], arcs: [Bool]) -> String {
        var parts = ["PLINE", Demo.format(points[0])]
        var isArcMode = false
        for (index, point) in points.dropFirst().enumerated() {
            let wantsArc = index < arcs.count ? arcs[index] : false
            if wantsArc != isArcMode {
                parts.append(wantsArc ? "A" : "L")
                isArcMode = wantsArc
            }
            parts.append(Demo.format(point))
        }
        return parts.joined(separator: " ")
    }

    /// The command that draws a shape from its clicked points, or nil when they make no shape
    /// (a rectangle with no width or height, a polygon with no size).
    /// `points` are the line's points so far, or the two clicks of a rectangle or polygon.
    private func shapeCommand(_ tool: DrawTool, _ points: [SIMD2<Double>]) -> String? {
        switch tool {
        case .line:
            return points.count >= 2 ? Workspace.lineCommand(points) : nil
        case .polyline:
            guard points.count >= 2 else {
                return nil
            }
            // While drawing, the last point is the cursor, whose segment follows the toggle.
            var flags = arcFlags
            while flags.count < points.count - 1 {
                flags.append(polylineArcs)
            }
            return Workspace.plineCommand(points, arcs: flags)
        case .rectangle:
            guard points.count == 2 else {
                return nil
            }
            let a = points[0], b = points[1]
            guard abs(a.x - b.x) > 1e-9, abs(a.y - b.y) > 1e-9 else {
                return nil
            }
            return "RECTANG \(Demo.format(a)) \(Demo.format(b))"
        case .polygon:
            guard points.count == 2, polygonSides >= 3 else {
                return nil
            }
            // The second click is the radius point: a corner, or the middle of a side when circumscribed.
            guard points[0].distance(to: points[1]) > 0.001 else {
                return nil
            }
            let mode = polygonCircumscribed ? "C" : "I"
            return "POLYGON \(polygonSides) \(Demo.format(points[0])) \(mode) \(Demo.format(points[1]))"
        case .slot:
            guard points.count == 2, points[0].distance(to: points[1]) > 0.001 else {
                return nil
            }
            let type = slotOverall ? "O" : "C"
            return "SLOT \(type) \(Demo.format(points[0])) \(Demo.format(points[1])) \(Demo.format(slotWidth))"
        case .spline:
            return points.count >= 2 ? Workspace.splineCommand(points) : nil
        case .point:
            guard points.count == 1 else {
                return nil
            }
            return "POINT " + Demo.format(points[0])
        case .circle:
            guard points.count == 2 else {
                return nil
            }
            let radius = points[0].distance(to: points[1])
            guard radius > 0.001 else {
                return nil
            }
            return "CIRCLE \(Demo.format(points[0])) \(Demo.format(radius))"
        case .arc:
            // With two points so far the rubber band is the line to the cursor.
            if points.count == 2 {
                return Workspace.lineCommand(points)
            }
            guard points.count == 3 else {
                return nil
            }
            return arcMode.command(points)
        }
    }

    /// The rubber band: the command with the cursor as its last point, drawn by `preview`.
    /// While one preview is being computed, newer mouse moves are not queued one by one: when it
    /// finishes, only the latest cursor position is used.
    private func updatePreview() {
        previewDirty = true
        guard !previewRunning else {
            return
        }
        previewRunning = true
        Task {
            while previewDirty {
                previewDirty = false
                let token = generation
                if let modifyTool {
                    await previewModify(modifyTool, token: token)
                    continue
                }
                guard let tool, let cursor, !pending.isEmpty || tool == .point,
                      let command = shapeCommand(tool, pending + [cursor]) else {
                    previewBatches = []
                    continue
                }
                let result = await session.preview(command,
                                                   pixelSize: Workspace.flattenPixelSize,
                                                   dimensionStyle: .drafting)
                guard token == generation else {
                    continue
                }
                // The shape in orange, with its live dimensions (step 10.3) as Fusion 360 shows them.
                previewBatches = result.succeeded
                    ? builder.gpuBatches(from: result.batch, color: Demo.previewColor)
                        + builder.gpuBatches(from: result.liveDimensionBatch)
                    : []
            }
            previewRunning = false
        }
    }
}
