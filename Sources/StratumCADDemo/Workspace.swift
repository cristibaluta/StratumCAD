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

/// The shapes that can be drawn with the mouse. Points, rectangles, circles and arcs are sent as POINT,
/// RECTANG, CIRCLE and ARC; the library has no POLYGON yet, so that is sent as one closed LINE command (`C`).
enum DrawTool: String, CaseIterable, Identifiable {
    case line, rectangle, polygon, point, circle, arc

    var id: String {
        rawValue
    }

    var title: String {
        switch self {
        case .line: "Line"
        case .rectangle: "Rectangle"
        case .polygon: "Polygon"
        case .point: "Point"
        case .circle: "Circle"
        case .arc: "Arc"
        }
    }

    var symbol: String {
        switch self {
        case .line: "line.diagonal"
        case .rectangle: "rectangle"
        case .polygon: "hexagon"
        case .point: "smallcircle.filled.circle"
        case .circle: "circle"
        case .arc: "circle.bottomhalf.filled"
        }
    }

    /// How many clicks complete the shape. A line has no fixed number: it goes on until it is finished.
    var clicksNeeded: Int {
        switch self {
        case .line: return 0
        case .point: return 1
        case .rectangle, .polygon, .circle: return 2
        case .arc: return 3
        }
    }

    /// What to do next, given how many points were clicked.
    func hint(pointCount: Int) -> String {
        switch (self, pointCount) {
        case (.line, 0): "Click the first point"
        case (.line, _): "Click the next point | Right-click or Return to finish"
        case (.rectangle, 0): "Click the first corner"
        case (.rectangle, _): "Click the opposite corner"
        case (.polygon, 0): "Click the center"
        case (.polygon, _): "Click a corner (sets size and rotation)"
        case (.point, _): "Click the location of the point"
        case (.circle, 0): "Click the center"
        case (.circle, _): "Click a point on the circle (sets the radius)"
        case (.arc, _): "Pick an arc mode, then click"
        }
    }
}

/// The cursor position for the status line. It is its own object so that moving the mouse only
/// redraws the small label that shows it, not the whole window.
@MainActor
final class CursorReadout: ObservableObject {
    @Published var point: SIMD2<Double>? = nil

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
        }
    }
    @Published var polygonSides = 6
    @Published var arcMode = ArcMode.threePoints
    var drawing: Bool {
        tool != nil
    }
    @Published var snapToGrid = false
    @Published private(set) var pending: [SIMD2<Double>] = []

    let gridBatches: [GPUBatch]
    let readout = CursorReadout()
    let previewChannel = PreviewChannel()
    static let snapStep = 5.0
    /// Model units per pixel the circles are flattened for. The canvas shows about 0.2 mm per pixel
    /// at the start, so this keeps circles round after zooming in a few times.
    static let flattenPixelSize = 0.05

    private let builder = Demo()
    private var session = CADSession()
    private var demoBlocks: [DemoInfo.Block] = []
    private var cursor: SIMD2<Double>? = nil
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
        gridBatches + documentBatches
    }

    // MARK: - Demos and commands

    /// Replays a demo's commands on a new, empty document.
    func run(_ demo: Demo.DemoResult) async {
        cancelDrawing()
        session = CADSession()
        history = []
        errorMessage = nil
        demoBlocks = demo.info.blocks
        for command in demo.commands {
            await send(command)
        }
        await refresh()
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
        canUndo = await session.canUndo
        canRedo = await session.canRedo

        let space = snapshot.document.modelSpace
        let document = DemoInfo.Block(title: "Document", rows: [
            .init("Revision", "\(snapshot.revision)"),
            .init("Points", "\(space.points.count)"),
            .init("Objects", "\(space.entities.count)"),
            .init("Undo / Redo", "\(canUndo ? "yes" : "no") / \(canRedo ? "yes" : "no")")
        ])
        info = DemoInfo(blocks: demoBlocks + [document])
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
        updatePreview()
    }

    func click(_ point: SIMD2<Double>) {
        guard let tool else {
            return
        }
        let p = snapped(point)
        if let last = pending.last, last.distance(to: p) < 1e-9 {
            return
        }
        pending.append(p)

        // A point is complete after one click, an arc after three, the other shapes after two;
        // a line goes on until it is finished.
        if tool != .line && pending.count == tool.clicksNeeded {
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

    /// Sends the points clicked so far as one LINE command, which is one undo step.
    /// With `close`, the last segment goes back to the first point. Only the line tool uses this.
    func finish(close: Bool = false) async {
        guard tool == .line, pending.count >= 2 else {
            cancelDrawing()
            return
        }
        var command = Workspace.lineCommand(pending)
        if close && pending.count >= 3 {
            command += " C"
        }
        cancelDrawing()
        await send(command)
        await refresh()
    }

    func cancelDrawing() {
        generation += 1
        pending = []
        previewBatches = []
    }

    private static func lineCommand(_ points: [SIMD2<Double>]) -> String {
        "LINE " + points.map { Demo.format($0) }.joined(separator: " ")
    }

    /// The command that draws a shape from its clicked points, or nil when they make no shape
    /// (a rectangle with no width or height, a polygon with no size).
    /// `points` are the line's points so far, or the two clicks of a rectangle or polygon.
    private func shapeCommand(_ tool: DrawTool, _ points: [SIMD2<Double>]) -> String? {
        switch tool {
        case .line:
            return points.count >= 2 ? Workspace.lineCommand(points) : nil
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
            let center = points[0], corner = points[1]
            let radius = center.distance(to: corner)
            guard radius > 1e-9 else {
                return nil
            }
            let start = atan2(corner.y - center.y, corner.x - center.x)
            let step = 2 * Double.pi / Double(polygonSides)
            let corners = (0..<polygonSides).map { i in
                SIMD2(center.x + radius * cos(start + Double(i) * step),
                      center.y + radius * sin(start + Double(i) * step))
            }
            return Workspace.lineCommand(corners) + " C"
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
                guard let tool, let cursor, !pending.isEmpty || tool == .point,
                      let command = shapeCommand(tool, pending + [cursor]) else {
                    previewBatches = []
                    continue
                }
                let result = await session.preview(command, pixelSize: Workspace.flattenPixelSize)
                guard token == generation else {
                    continue
                }
                previewBatches = result.succeeded
                    ? builder.gpuBatches(from: result.batch, color: Demo.previewColor)
                    : []
            }
            previewRunning = false
        }
    }
}
