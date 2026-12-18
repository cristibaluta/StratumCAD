//
//  ContentView.swift
//  StratumCAD
//
//  Created by Cristian Baluta on 11.09.2026.
//

import SwiftUI
import MetalKit
import StratumCAD

@MainActor
struct ContentView: View {
    @StateObject private var workspace = Workspace()
    @State private var selectedDemoID: String? = nil
    @State private var commandText: String = ""
    @State private var showInfo: Bool = true
    @State private var resetViewToken: Int = 0

    var body: some View {
        NavigationSplitView {
            // Sidebar Controls & Test Cases
            List {
                Section("Lines") {
                    demoButton("Single Line") { DemoLines().demoSingleLine() }
                    demoButton("Relative and Polar Points") { DemoLines().demoRelativeAndPolar() }
                    demoButton("Closed Triangle") { DemoLines().demoClosedTriangle() }
                    demoButton("Inch Input") { DemoLines().demoInches() }
                    demoButton("Shared Points (References)") { DemoLines().demoSharedPoints() }
                    demoButton("Star") { DemoLines().demoStar() }
                    demoButton("Fan (12 Commands)") { DemoLines().demoFan() }
                    demoButton("Undo and Redo") { DemoLines().demoUndoRedo() }
                    demoButton("Bad Input") { DemoLines().demoBadInput() }
                }
                Section("Sandbox") {
                    demoButton("Empty Drawing") { DemoLines().demoEmpty() }
                }
            }
            .navigationTitle("StratumCAD Demo")
        } content: {
            // The commands sent so far, and a command line
            VStack(spacing: 0) {
                ScrollViewReader { proxy in
                    ScrollView {
                        if workspace.history.isEmpty {
                            Text("No commands yet. Run a demo from the sidebar, type a command below, or turn on Draw lines.")
                                .font(.system(.caption, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .padding(8)
                        } else {
                            // Lazy: only the visible lines are laid out.
                            LazyVStack(alignment: .leading, spacing: 4) {
                                ForEach(Array(workspace.history.enumerated()), id: \.element.id) { index, entry in
                                    historyRow(index: index, entry: entry)
                                }
                            }
                            .padding(8)
                        }
                    }
                    .onChange(of: workspace.history.count) { _ in
                        if let last = workspace.history.last {
                            proxy.scrollTo(last.id, anchor: .bottom)
                        }
                    }
                }
                Divider()
                HStack(spacing: 6) {
                    Text(">")
                        .foregroundStyle(.secondary)
                    TextField("LINE 0,0 @100,0", text: $commandText)
                        .textFieldStyle(.plain)
                        .autocorrectionDisabled()
                        .onSubmit {
                            let text = commandText
                            commandText = ""
                            Task { await workspace.submit(text) }
                        }
                }
                .font(.system(.body, design: .monospaced))
                .padding(8)
            }
            .navigationTitle("Commands")
            .toolbar {
                ToolbarItem {
                    Button("Undo") { Task { await workspace.undo() } }
                        .disabled(!workspace.canUndo)
                }
                ToolbarItem {
                    Button("Redo") { Task { await workspace.redo() } }
                        .disabled(!workspace.canRedo)
                }
                ToolbarItem {
                    Button("Copy JSON") {
                        Task {
                            let json = await workspace.savedJSON()
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(json, forType: .string)
                        }
                    }
                }
                ToolbarItem {
                    Button("Save + Reload") { Task { await workspace.reloadFromJSON() } }
                        .help("Save the document to JSON and open that text again")
                }
            }
            .frame(minWidth: 260, idealWidth: 320)
        } detail: {
            // Interactive Metal Canvas
            MetalCanvasView(batches: workspace.canvasBatches,
                            resetViewToken: resetViewToken,
                            onHover: { workspace.hover($0) },
                            onClick: { workspace.click($0) },
                            onRightClick: { Task { await workspace.finish() } })
                .overlay(alignment: .top) {
                    if let message = workspace.errorMessage {
                        Label(message, systemImage: "exclamationmark.triangle.fill")
                            .font(.callout.weight(.semibold))
                            .foregroundStyle(.white)
                            .multilineTextAlignment(.leading)
                            .padding(10)
                            .background(Color.red.opacity(0.85), in: RoundedRectangle(cornerRadius: 6))
                            .padding()
                    }
                }
                .overlay(alignment: .topLeading) {
                    if showInfo && !workspace.info.isEmpty {
                        DemoInfoOverlay(title: selectedDemoID, info: workspace.info)
                    }
                }
                .toolbar {
                    ToolbarItem {
                        Toggle(isOn: $showInfo) {
                            Label("Info", systemImage: "info.circle")
                        }
                        .toggleStyle(.button)
                        .help("Show the demo and the document")
                    }
                }
                .overlay(alignment: .bottomLeading) {
                    drawingPanel
                }
        }
        .onAppear {
            selectedDemoID = "Closed Triangle"
            Task { await workspace.run(DemoLines().demoClosedTriangle()) }
        }
    }

    // MARK: - Pieces

    private var drawingPanel: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Toggle(isOn: $workspace.drawing) {
                    Label("Draw lines", systemImage: "pencil.line")
                }
                .toggleStyle(.button)
                Toggle(isOn: $workspace.snapToGrid) {
                    Text("Snap \(Demo.format(Workspace.snapStep)) mm")
                }
                .toggleStyle(.button)
                Button("Reset View") { resetViewToken += 1 }
            }
            if workspace.drawing {
                HStack(spacing: 8) {
                    Button("Finish") { Task { await workspace.finish() } }
                        .keyboardShortcut(.return, modifiers: [])
                        .disabled(workspace.pending.count < 2)
                    Button("Close") { Task { await workspace.finish(close: true) } }
                        .disabled(workspace.pending.count < 3)
                    Button("Cancel") { workspace.cancelDrawing() }
                        .keyboardShortcut(.cancelAction)
                        .disabled(workspace.pending.isEmpty)
                    Text(workspace.pending.isEmpty
                         ? "Click the first point"
                         : "Click the next point | Right-click or Return to finish")
                        .font(.caption)
                }
            }
            Text(workspace.cursorText)
                .font(.system(.caption, design: .monospaced))
            Text("Controls: Drag to Pan | Shift + Drag to Orbit | Scroll to Zoom")
                .font(.caption)
        }
        .padding(8)
        .background(.ultraThinMaterial)
        .cornerRadius(6)
        .padding()
    }

    private func historyRow(index: Int, entry: Workspace.HistoryEntry) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("\(index + 1)")
                    .foregroundStyle(.secondary)
                    .frame(minWidth: 18, alignment: .trailing)
                Text(entry.command)
                    .foregroundStyle(entry.succeeded ? Color.primary : Color.red)
            }
            if let message = entry.message {
                Text(message)
                    .foregroundStyle(entry.succeeded ? Color.secondary : Color.red)
                    .padding(.leading, 24)
            }
        }
        .font(.system(.caption, design: .monospaced))
        .frame(maxWidth: .infinity, alignment: .leading)
        .id(entry.id)
    }

    private func demoButton(_ title: String, make: @escaping () -> Demo.DemoResult) -> some View {
        let isSelected = selectedDemoID == title

        return Button {
            selectedDemoID = title
            Task { await workspace.run(make()) }
        } label: {
            Text(title)
                .fontWeight(isSelected ? .semibold : .regular)
                .foregroundStyle(isSelected ? Color.accentColor : Color.primary)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .listRowBackground(isSelected ? Color.accentColor.opacity(0.15) : Color.clear)
    }
}
