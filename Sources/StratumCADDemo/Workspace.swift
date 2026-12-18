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
    @Published private(set) var previewBatches: [GPUBatch] = []
    @Published private(set) var info = DemoInfo()
    @Published private(set) var errorMessage: String? = nil
    @Published private(set) var canUndo = false
    @Published private(set) var canRedo = false

    // Drawing with the mouse.
    @Published var drawing = false {
        didSet { if !drawing { cancelDrawing() } }
    }
    @Published var snapToGrid = true
    @Published private(set) var cursor: SIMD2<Double>? = nil
    @Published private(set) var pending: [SIMD2<Double>] = []

    let gridBatches: [GPUBatch]
    static let snapStep = 5.0

    private let builder = Demo()
    private var session = CADSession()
    private var demoBlocks: [DemoInfo.Block] = []
    private var previewToken = 0

    init() {
        gridBatches = builder.gridBatches()
    }

    /// Everything the canvas draws, back to front.
    var canvasBatches: [GPUBatch] {
        gridBatches + documentBatches + previewBatches
    }

    var cursorText: String {
        guard let cursor else { return "X –   Y –" }
        return "X \(Demo.format(cursor.x))   Y \(Demo.format(cursor.y))"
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
        guard !command.isEmpty else { return }
        await send(command)
        await refresh()
    }

    func undo() async { await submit("U") }
    func redo() async { await submit("REDO") }

    private func send(_ command: String) async {
        let result = await session.execute(command)
        if result.succeeded {
            errorMessage = nil
            history.append(HistoryEntry(command: command, succeeded: true,
                                        message: result.messages.first?.text))
        } else {
            let message = result.errorMessage ?? result.messages.first
            var text = message?.text ?? "The command failed"
            if let range = message?.range { text += " (column \(range.lowerBound + 1))" }
            errorMessage = text
            history.append(HistoryEntry(command: command, succeeded: false, message: text))
        }
    }

    /// Redraws the document from a fresh snapshot.
    private func refresh() async {
        let snapshot = await session.snapshot()
        let batch = snapshot.renderBatch(pixelSize: 1, origin: .zero)
        documentBatches = builder.gpuBatches(from: batch)
        canUndo = await session.canUndo
        canRedo = await session.canRedo

        let space = snapshot.document.modelSpace
        let document = DemoInfo.Block(title: "Document", rows: [
            .init("Revision", "\(snapshot.revision)"),
            .init("Points", "\(space.points.count)"),
            .init("Lines", "\(space.entities.count)"),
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
            history.append(HistoryEntry(command: "(saved to JSON and loaded again)", succeeded: true,
                                        message: "\(text.utf8.count) bytes; undo and redo start over"))
            await refresh()
        } catch {
            errorMessage = "\(error)"
        }
    }

    // MARK: - Drawing with the mouse

    private func snapped(_ p: SIMD2<Double>) -> SIMD2<Double> {
        guard snapToGrid else { return p }
        let s = Workspace.snapStep
        return SIMD2((p.x / s).rounded() * s, (p.y / s).rounded() * s)
    }

    func hover(_ point: SIMD2<Double>?) {
        cursor = point.map(snapped)
        updatePreview()
    }

    func click(_ point: SIMD2<Double>) {
        guard drawing else { return }
        let p = snapped(point)
        if let last = pending.last, last.distance(to: p) < 1e-9 { return }
        pending.append(p)
        updatePreview()
    }

    /// Sends the points clicked so far as one LINE command, which is one undo step.
    /// With `close`, the last segment goes back to the first point.
    func finish(close: Bool = false) async {
        guard pending.count >= 2 else {
            cancelDrawing()
            return
        }
        var command = Workspace.lineCommand(pending)
        if close && pending.count >= 3 { command += " C" }
        cancelDrawing()
        await send(command)
        await refresh()
    }

    func cancelDrawing() {
        previewToken += 1
        pending = []
        previewBatches = []
    }

    private static func lineCommand(_ points: [SIMD2<Double>]) -> String {
        "LINE " + points.map { Demo.format($0) }.joined(separator: " ")
    }

    /// The rubber band: the command with the cursor as its last point, drawn by `preview`.
    /// Answers can come back out of order, so only the newest one is used.
    private func updatePreview() {
        previewToken += 1
        let token = previewToken
        guard drawing, let cursor, !pending.isEmpty else {
            previewBatches = []
            return
        }
        let command = Workspace.lineCommand(pending + [cursor])
        Task {
            let result = await session.preview(command)
            guard token == previewToken else { return }
            previewBatches = result.succeeded
                ? builder.gpuBatches(from: result.batch, color: Demo.previewColor)
                : []
        }
    }
}
