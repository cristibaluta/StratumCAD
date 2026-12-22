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
    @FocusState private var commandFieldFocused: Bool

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
                Section("Points and Circles") {
                    demoButton("Points") { DemoCircles().demoPoints() }
                    demoButton("Circle: Center and Radius") { DemoCircles().demoCenterRadius() }
                    demoButton("Circle: Center and Diameter") { DemoCircles().demoCenterDiameter() }
                    demoButton("Circle: Two Points") { DemoCircles().demoTwoPoints() }
                    demoButton("Circle: Three Points") { DemoCircles().demoThreePoints() }
                    demoButton("Shared Centers (References)") { DemoCircles().demoSharedCenters() }
                    demoButton("Inch Input (Circles)") { DemoCircles().demoInches() }
                    demoButton("Flower") { DemoCircles().demoFlower() }
                    demoButton("Undo and Redo (Circles)") { DemoCircles().demoUndoRedo() }
                    demoButton("Bad Input (Circles)") { DemoCircles().demoBadInput() }
                }
                Section("Arcs") {
                    demoButton("Arc: Three Points") { DemoArcs().demoThreePoints() }
                    demoButton("Arc: Start, Center, End") { DemoArcs().demoStartCenterEnd() }
                    demoButton("Arc: Center, Radius, Angles") { DemoArcs().demoCenterRadiusAngles() }
                    demoButton("Arc: Included Angle") { DemoArcs().demoIncludedAngle() }
                    demoButton("Arc: Center, Start, End") { DemoArcs().demoCenterFirst() }
                    demoButton("Arc: Start, End, Angle") { DemoArcs().demoStartEndAngle() }
                    demoButton("Arc: Start, End, Radius") { DemoArcs().demoStartEndRadius() }
                    demoButton("Shared End Points (Arcs)") { DemoArcs().demoSharedEndpoints() }
                    demoButton("Arc From a Line (Center)") { DemoArcs().demoCenterFromReferences() }
                    demoButton("Slot From Lines and Arcs") { DemoArcs().demoSlot() }
                    demoButton("Rainbow") { DemoArcs().demoRainbow() }
                    demoButton("Inch Input (Arcs)") { DemoArcs().demoInches() }
                    demoButton("Undo and Redo (Arcs)") { DemoArcs().demoUndoRedo() }
                    demoButton("Bad Input (Arcs)") { DemoArcs().demoBadInput() }
                }
                Section("Rectangles") {
                    demoButton("Rectangle: Two Corners") { DemoRectangles().demoTwoCorners() }
                    demoButton("Rectangle: Width and Height") { DemoRectangles().demoWidthAndHeight() }
                    demoButton("Shared Corners (Rectangles)") { DemoRectangles().demoSharedCorners() }
                    demoButton("Inch Input (Rectangles)") { DemoRectangles().demoInches() }
                    demoButton("Nested Squares") { DemoRectangles().demoNested() }
                    demoButton("Undo and Redo (Rectangles)") { DemoRectangles().demoUndoRedo() }
                    demoButton("Bad Input (Rectangles)") { DemoRectangles().demoBadInput() }
                }
                Section("Polygons") {
                    demoButton("Inscribed and Circumscribed") { DemoPolygons().demoInscribedAndCircumscribed() }
                    demoButton("Polygons: 3 to 8 Sides") { DemoPolygons().demoSides() }
                    demoButton("Polygon: Radius Point") { DemoPolygons().demoRadiusPoint() }
                    demoButton("Rotated Squares") { DemoPolygons().demoRotated() }
                    demoButton("Shared Corner (Polygons)") { DemoPolygons().demoSharedCorner() }
                    demoButton("Inch Input (Polygons)") { DemoPolygons().demoInches() }
                    demoButton("Undo and Redo (Polygons)") { DemoPolygons().demoUndoRedo() }
                    demoButton("Bad Input (Polygons)") { DemoPolygons().demoBadInput() }
                }
                Section("Slots") {
                    demoButton("Slot: Center to Center") { DemoSlots().demoCenterToCenter() }
                    demoButton("Slot: Overall") { DemoSlots().demoOverall() }
                    demoButton("Both Types Compared") { DemoSlots().demoBothTypes() }
                    demoButton("Angled Slots") { DemoSlots().demoAngled() }
                    demoButton("Slot Widths") { DemoSlots().demoWidths() }
                    demoButton("Shared Centers (Slots)") { DemoSlots().demoSharedCenters() }
                    demoButton("Inch Input (Slots)") { DemoSlots().demoInches() }
                    demoButton("Undo and Redo (Slots)") { DemoSlots().demoUndoRedo() }
                    demoButton("Bad Input (Slots)") { DemoSlots().demoBadInput() }
                }
                Section("Splines") {
                    demoButton("Spline: Open") { DemoSplines().demoOpen() }
                    demoButton("Spline: Closed") { DemoSplines().demoClosed() }
                    demoButton("Two and Three Points") { DemoSplines().demoFewPoints() }
                    demoButton("Relative and Polar (Splines)") { DemoSplines().demoRelativeAndPolar() }
                    demoButton("Uneven Spacing") { DemoSplines().demoUnevenSpacing() }
                    demoButton("Spline Compared With Lines") { DemoSplines().demoComparedWithLines() }
                    demoButton("Spline Flower") { DemoSplines().demoFlower() }
                    demoButton("Shared Points (Splines)") { DemoSplines().demoSharedPoints() }
                    demoButton("Circle Centers (Splines)") { DemoSplines().demoCircleCenters() }
                    demoButton("Start, Mid and End") { DemoSplines().demoReferences() }
                    demoButton("Inch Input (Splines)") { DemoSplines().demoInches() }
                    demoButton("Undo and Redo (Splines)") { DemoSplines().demoUndoRedo() }
                    demoButton("Bad Input (Splines)") { DemoSplines().demoBadInput() }
                }
                Section("Polylines") {
                    demoButton("Open and Closed") { DemoPolylines().demoOpenAndClosed() }
                    demoButton("Relative and Polar (Polylines)") { DemoPolylines().demoRelativeAndPolar() }
                    demoButton("Tangent Arcs") { DemoPolylines().demoTangentArcs() }
                    demoButton("Rounded Rectangle") { DemoPolylines().demoRoundedRectangle() }
                    demoButton("Arc Through a Point") { DemoPolylines().demoThroughAPoint() }
                    demoButton("Arc Around a Center") { DemoPolylines().demoCenter() }
                    demoButton("Arc: Angle, Radius, Direction") { DemoPolylines().demoAngleRadiusDirection() }
                    demoButton("Shared Points (Polylines)") { DemoPolylines().demoSharedPoints() }
                    demoButton("Inch Input (Polylines)") { DemoPolylines().demoInches() }
                    demoButton("Undo and Redo (Polylines)") { DemoPolylines().demoUndoRedo() }
                    demoButton("Bad Input (Polylines)") { DemoPolylines().demoBadInput() }
                }
                Section("Intersections") {
                    demoButton("Line and Line") { DemoIntersections().demoLines() }
                    demoButton("Line and Circle") { DemoIntersections().demoLineAndCircle() }
                    demoButton("Circle and Circle") { DemoIntersections().demoCircles() }
                    demoButton("Arcs") { DemoIntersections().demoArcs() }
                }
                Section("Picking") {
                    demoButton("Nearest Object") { DemoPicking().demoNearestObject() }
                    demoButton("Crowded Lines") { DemoPicking().demoCrowdedLines() }
                    demoButton("Pick Distance in Pixels") { DemoPicking().demoAperture() }
                    demoButton("Equal Distances") { DemoPicking().demoTies() }
                    demoButton("Crowded Drawing") { DemoPicking().demoCrowdedDrawing() }
                }
                Section("Selection") {
                    demoButton("Window and Crossing") { DemoSelection().demoWindowAndCrossing() }
                    demoButton("Edge Cases (Selection)") { DemoSelection().demoEdgeCases() }
                    demoButton("Crowded (Selection)") { DemoSelection().demoCrowded() }
                }
                Section("Snapping") {
                    demoButton("Ends, Middles, Centers") { DemoSnapping().demoEndsMiddlesCenters() }
                    demoButton("Snap Priority") { DemoSnapping().demoPriority() }
                    demoButton("Tangent and Perpendicular") { DemoSnapping().demoTangentPerpendicular() }
                }
                Section("Modify") {
                    demoButton("Move") { DemoModify().demoMove() }
                    demoButton("Move a Path") { DemoModify().demoMovePath() }
                    demoButton("Move Shared Points") { DemoModify().demoMoveShared() }
                    demoButton("Move and Undo") { DemoModify().demoMoveUndo() }
                    demoButton("Copy") { DemoModify().demoCopy() }
                    demoButton("Copy Shared Points") { DemoModify().demoCopyShared() }
                    demoButton("Clicks to Move and Copy") { DemoModify().demoClickToModify() }
                    demoButton("Rotate") { DemoModify().demoRotate() }
                    demoButton("Rotate a Path") { DemoModify().demoRotatePath() }
                    demoButton("Rotate Shared Points") { DemoModify().demoRotateShared() }
                    demoButton("Scale") { DemoModify().demoScale() }
                    demoButton("Scale a Path") { DemoModify().demoScalePath() }
                    demoButton("Mirror") { DemoModify().demoMirror() }
                    demoButton("Mirror Arcs") { DemoModify().demoMirrorArcs() }
                    demoButton("Mirror and Erase Originals") { DemoModify().demoMirrorErase() }
                    demoButton("Rotate, Scale, Mirror, Undo") { DemoModify().demoTransformUndo() }
                    demoButton("Bad Input (Rotate, Scale, Mirror)") { DemoModify().demoBadTransforms() }
                    demoButton("Offset a Line") { DemoModify().demoOffsetLine() }
                    demoButton("Offset a Circle") { DemoModify().demoOffsetCircle() }
                    demoButton("Offset an Arc") { DemoModify().demoOffsetArc() }
                    demoButton("Offset a Polyline") { DemoModify().demoOffsetPath() }
                    demoButton("Offset a Closed Polyline") { DemoModify().demoOffsetClosed() }
                    demoButton("Offset Tangent Arcs") { DemoModify().demoOffsetTangentArcs() }
                    demoButton("Offset a Slot") { DemoModify().demoOffsetSlot() }
                    demoButton("Offset and Undo") { DemoModify().demoOffsetUndo() }
                    demoButton("Bad Input (Offset)") { DemoModify().demoBadOffset() }
                    demoButton("Trim the Ends of a Line") { DemoModify().demoTrimEnds() }
                    demoButton("Trim the Middle of a Line") { DemoModify().demoTrimMiddle() }
                    demoButton("Trim with All Objects as Edges") { DemoModify().demoTrimAllEdges() }
                    demoButton("Trim and Shared Points") { DemoModify().demoTrimShared() }
                    demoButton("Trim a Circle") { DemoModify().demoTrimCircle() }
                    demoButton("Trim an Arc") { DemoModify().demoTrimArc() }
                    demoButton("Extend a Line") { DemoModify().demoExtendLine() }
                    demoButton("Extend an Arc") { DemoModify().demoExtendArc() }
                    demoButton("Extend and Shared Points") { DemoModify().demoExtendShared() }
                    demoButton("Trim, Extend, Undo") { DemoModify().demoTrimExtendUndo() }
                    demoButton("Bad Input (Trim, Extend)") { DemoModify().demoBadTrimExtend() }
                    demoButton("Fillet") { DemoModify().demoFillet() }
                    demoButton("Fillet a Rectangle") { DemoModify().demoFilletRectangle() }
                    demoButton("Fillet and Extend") { DemoModify().demoFilletExtend() }
                    demoButton("Fillet with Radius 0") { DemoModify().demoFilletSharp() }
                    demoButton("Chamfer") { DemoModify().demoChamfer() }
                    demoButton("Fillet, Chamfer, Undo") { DemoModify().demoFilletChamferUndo() }
                    demoButton("Bad Input (Fillet, Chamfer)") { DemoModify().demoBadFilletChamfer() }
                }
                Section("References") {
                    demoButton("Clicks Become References") { DemoReferences().demoClicks() }
                    demoButton("Erase") { DemoReferences().demoErase() }
                    demoButton("Erase a Segment") { DemoReferences().demoEraseSegment() }
                    demoButton("Shared Points (Erase)") { DemoReferences().demoSharedPoints() }
                    demoButton("Erase Everything, Undo") { DemoReferences().demoSharedPointsUndo() }
                    demoButton("Undo and Redo (Erase)") { DemoReferences().demoUndoRedo() }
                    demoButton("Bad References") { DemoReferences().demoBadReferences() }
                }
                Section("Layers") {
                    demoButton("Current Layer") { DemoLayers().demoCurrentLayer() }
                    demoButton("Hide and Freeze") { DemoLayers().demoHideAndFreeze() }
                    demoButton("Lock a Layer") { DemoLayers().demoLock() }
                    demoButton("Change Properties") { DemoLayers().demoChangeProperties() }
                    demoButton("Construction Geometry") { DemoLayers().demoConstruction() }
                    demoButton("Rename and Delete Layers") { DemoLayers().demoRenameAndDelete() }
                    demoButton("Bad Input (Layers)") { DemoLayers().demoBadInput() }
                }
                Section("Constraints") {
                    demoButton("Horizontal and Vertical") { DemoConstraints().demoHorizontalVertical() }
                    demoButton("Parallel and Perpendicular") { DemoConstraints().demoParallelPerpendicular() }
                    demoButton("Tangent") { DemoConstraints().demoTangent() }
                    demoButton("Coincident and Concentric") { DemoConstraints().demoCoincidentConcentric() }
                    demoButton("Symmetric, Equal, Midpoint") { DemoConstraints().demoSymmetricEqualMidpoint() }
                    demoButton("Fix") { DemoConstraints().demoFix() }
                    demoButton("Conflicts (Constraints)") { DemoConstraints().demoConflicts() }
                }
                Section("Dimensions") {
                    demoButton("Plate Sized by Dimensions") { DemoDimensions().demoPlate() }
                    demoButton("Angle") { DemoDimensions().demoAngle() }
                    demoButton("Radius, Diameter, Spacing") { DemoDimensions().demoCircles() }
                    demoButton("Driving and Driven") { DemoDimensions().demoDriven() }
                    demoButton("Units and Parameters") { DemoDimensions().demoValues() }
                    demoButton("Bad Input (Dimensions)") { DemoDimensions().demoBadInput() }
                }
                Section("Inferred Constraints") {
                    demoButton("Rectangle From Typed Sizes") { DemoInference().demoRectangle() }
                    demoButton("Typed and Nearly Straight Lines") { DemoInference().demoLines() }
                    demoButton("Midpoint Snap") { DemoInference().demoMidpointSnap() }
                    demoButton("Sizes From Parameters") { DemoInference().demoParameters() }
                    demoButton("Switching Inference") { DemoInference().demoSwitches() }
                }
                Section("Parameters") {
                    demoButton("Plate With a Pocket") { DemoParameters().demoPlate() }
                    demoButton("Angles and Units") { DemoParameters().demoAnglesAndUnits() }
                    demoButton("From a Parameters File") { DemoParameters().demoFromFile() }
                    demoButton("Bad Input (Parameters)") { DemoParameters().demoBadInput() }
                }
                Section("Drawing Parameters") {
                    demoButton("Plate Follows Its Parameters") { DemoDrawingParameters().demoPlate() }
                    demoButton("Arm Length and Angle") { DemoDrawingParameters().demoArm() }
                    demoButton("Holes and Pitch") { DemoDrawingParameters().demoHoles() }
                    demoButton("Bad Input (Drawing Parameters)") { DemoDrawingParameters().demoBadInput() }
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
                            Text("No commands yet. Run a demo from the sidebar, type a command below, or pick a shape in the top bar.")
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
                        .focused($commandFieldFocused)
                        .onSubmit {
                            let text = commandText
                            commandText = ""
                            Task { await workspace.submit(text) }
                            commandFieldFocused = true
                        }
                }
                .font(.system(.body, design: .monospaced))
                .padding(8)
                .contentShape(Rectangle())
                .onTapGesture { commandFieldFocused = true }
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
                            previewChannel: workspace.previewChannel,
                            resetViewToken: resetViewToken,
                            onHover: { workspace.hover($0) },
                            onClick: { workspace.click($0) },
                            onScale: { workspace.viewPixelSize = $0 },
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
                    ToolbarItem(placement: .principal) {
                        Picker("Tool", selection: $workspace.tool) {
                            Label("Pan", systemImage: "hand.draw").tag(DrawTool?.none)
                            ForEach(DrawTool.allCases) { tool in
                                Label(tool.title, systemImage: tool.symbol).tag(DrawTool?.some(tool))
                            }
                        }
                        .pickerStyle(.segmented)
                        .help("Pick a shape, then click on the canvas to draw it")
                    }
                    ToolbarItemGroup {
                        ForEach(ModifyTool.allCases) { tool in
                            Toggle(isOn: modifyBinding(tool)) {
                                Label(tool.title, systemImage: tool.symbol)
                            }
                            .toggleStyle(.button)
                            .help(tool.help)
                        }
                    }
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
            commandFieldFocused = true
            Task { await workspace.run(DemoLines().demoClosedTriangle()) }
        }
    }

    // MARK: - Pieces

    private var drawingPanel: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Toggle(isOn: $workspace.snapToGrid) {
                    Text("Snap \(Demo.format(Workspace.snapStep)) mm")
                }
                .toggleStyle(.button)
                Button("Reset View") { resetViewToken += 1 }
                Toggle(isOn: $workspace.picking) {
                    Label("Pick", systemImage: "scope")
                }
                .toggleStyle(.button)
                .help("Hover to find the nearest object within \(Demo.format(Workspace.pickAperture)) px, click to list it")
            }
            if workspace.picking {
                Text("Hover: the nearest object turns cyan | Click: list it in the panel")
                    .font(.caption)
            }
            HStack(spacing: 8) {
                Toggle(isOn: $workspace.selecting) {
                    Label("Select", systemImage: "selection.pin.in.out")
                }
                .toggleStyle(.button)
                .help("Click an object, or click empty space twice for a rectangle")
                if workspace.selecting {
                    Picker("Combine", selection: $workspace.selectCombine) {
                        Text("Replace").tag(CAD.SelectionCombine.replace)
                        Text("Add").tag(CAD.SelectionCombine.add)
                        Text("Remove").tag(CAD.SelectionCombine.remove)
                        Text("Toggle").tag(CAD.SelectionCombine.toggle)
                    }
                    .pickerStyle(.menu)
                    .fixedSize()
                    Button("Cancel box") { workspace.cancelDrawing() }
                        .disabled(workspace.selectCorner == nil)
                }
                Button("Clear selection") { workspace.clearSelection() }
                    .disabled(workspace.selection.isEmpty)
            }
            HStack(spacing: 8) {
                Toggle(isOn: $workspace.snapping) {
                    Label("Snap", systemImage: "dot.viewfinder")
                }
                .toggleStyle(.button)
                .help("Hover to see the snap under the cursor, click to list it and use it as the point to draw from")
                if workspace.snapping {
                    Menu("Kinds") {
                        ForEach(CAD.SnapKind.allCases, id: \.self) { kind in
                            Toggle(Demo.snapName(kind), isOn: snapKindBinding(kind))
                        }
                    }
                    .fixedSize()
                    Button("Clear origin") { workspace.clearSnapOrigin() }
                        .disabled(workspace.snapOrigin == nil)
                }
            }
            if workspace.snapping {
                Text("Hover: the snap marker | Click: list the snaps and draw from that point (tangent, perpendicular)")
                    .font(.caption)
            }
            if workspace.selecting {
                Text(workspace.selectCorner == nil
                     ? "Click an object, or empty space to start a rectangle"
                     : "Click the opposite corner | right of the first corner: window, left: crossing")
                    .font(.caption)
            }
            if let tool = workspace.tool {
                HStack(spacing: 8) {
                    if tool == .line || tool == .polyline || tool == .spline {
                        Button("Finish") { Task { await workspace.finish() } }
                            .keyboardShortcut(.return, modifiers: [])
                            .disabled(workspace.pending.count < 2)
                        Button("Close") { Task { await workspace.finish(close: true) } }
                            .disabled(workspace.pending.count < 3)
                    }
                    if tool == .polyline {
                        Toggle("Tangent arcs", isOn: $workspace.polylineArcs)
                            .toggleStyle(.button)
                    }
                    if tool == .arc {
                        Picker("Arc", selection: $workspace.arcMode) {
                            ForEach(ArcMode.allCases) { mode in
                                Text(mode.title).tag(mode)
                            }
                        }
                        .pickerStyle(.menu)
                        .fixedSize()
                    }
                    if tool == .slot {
                        Stepper("Width: \(Demo.format(workspace.slotWidth))", value: $workspace.slotWidth, in: 1...100)
                        Toggle("Overall", isOn: $workspace.slotOverall)
                            .toggleStyle(.button)
                    }
                    if tool == .polygon {
                        Stepper("Sides: \(workspace.polygonSides)", value: $workspace.polygonSides, in: 3...12)
                        Toggle("Circumscribed", isOn: $workspace.polygonCircumscribed)
                            .toggleStyle(.button)
                    }
                    Button("Cancel") { workspace.cancelDrawing() }
                        .keyboardShortcut(.cancelAction)
                        .disabled(workspace.pending.isEmpty)
                    Text(tool == .arc
                         ? workspace.arcMode.hint(clickIndex: workspace.pending.count)
                         : tool.hint(pointCount: workspace.pending.count))
                        .font(.caption)
                }
            }
            if let modify = workspace.modifyTool {
                HStack(spacing: 8) {
                    if workspace.modifyChoosingObjects {
                        Button("Done") { Task { await workspace.finish() } }
                            .keyboardShortcut(.return, modifiers: [])
                            .disabled(workspace.selection.isEmpty)
                    } else {
                        if modify == .copy {
                            Button("Finish") { Task { await workspace.finish() } }
                                .keyboardShortcut(.return, modifiers: [])
                                .disabled(workspace.modifySeconds.isEmpty)
                        }
                        if modify.usesSelection {
                            Button("Change objects") { workspace.chooseModifyObjects() }
                        }
                    }
                    switch modify {
                    case .mirror:
                        Toggle("Erase originals", isOn: $workspace.mirrorErasesOriginals)
                            .toggleStyle(.button)
                    case .offset:
                        Stepper("Distance: \(Demo.format(workspace.offsetDistance))",
                                value: $workspace.offsetDistance, in: 0.5...100, step: 0.5)
                    case .fillet:
                        Stepper("Radius: \(Demo.format(workspace.filletRadius))",
                                value: $workspace.filletRadius, in: 0...100, step: 1)
                    case .chamfer:
                        Stepper("First: \(Demo.format(workspace.chamferFirst))",
                                value: $workspace.chamferFirst, in: 0...100, step: 1)
                        Stepper("Second: \(Demo.format(workspace.chamferSecond))",
                                value: $workspace.chamferSecond, in: 0...100, step: 1)
                    case .trim, .extend:
                        Button("Clear edges") { workspace.clearSelection() }
                            .disabled(workspace.selection.isEmpty)
                    default:
                        EmptyView()
                    }
                    Button("Cancel") { workspace.cancelDrawing() }
                        .keyboardShortcut(.cancelAction)
                        .disabled(!workspace.modifyInProgress)
                    Text(workspace.modifyHint)
                        .font(.caption)
                }
            }
            CursorLabel(readout: workspace.readout)
            Text("Controls: Drag to Pan | Shift + Drag to Orbit | Scroll to Zoom")
                .font(.caption)
        }
        .padding(8)
        .background(.ultraThinMaterial)
        .cornerRadius(6)
        .padding()
    }

    private func modifyBinding(_ tool: ModifyTool) -> Binding<Bool> {
        Binding(get: { workspace.modifyTool == tool },
                set: { workspace.modifyTool = $0 ? tool : nil })
    }

    private func snapKindBinding(_ kind: CAD.SnapKind) -> Binding<Bool> {
        Binding(get: { workspace.snapKinds.contains(kind) },
                set: { isOn in
                    if isOn {
                        workspace.snapKinds.insert(kind)
                    } else {
                        workspace.snapKinds.remove(kind)
                    }
                })
    }

    private func historyRow(index: Int, entry: Workspace.HistoryEntry) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("\(index + 1)")
                    .foregroundStyle(.secondary)
                    .frame(minWidth: 18, alignment: .trailing)
                Text(entry.command)
                    .foregroundStyle(entry.succeeded ? Color.primary : Color.red)
                    .textSelection(.enabled)
            }
            if let message = entry.message {
                Text(message)
                    .foregroundStyle(entry.succeeded ? Color.secondary : Color.red)
                    .textSelection(.enabled)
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

/// Shows the cursor position. Only this view redraws when the mouse moves.
private struct CursorLabel: View {
    @ObservedObject var readout: CursorReadout

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(readout.text)
            if let pick = readout.pick {
                Text(pick)
            }
        }
        .font(.system(.caption, design: .monospaced))
    }
}
