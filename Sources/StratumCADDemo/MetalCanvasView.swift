//
//  MetalCanvasView.swift
//  StratumCAD
//
//  The Metal canvas. Drag pans, Shift + drag orbits, the scroll wheel zooms towards the cursor.
//  Hover, click and right-click are reported in model coordinates (mm), so the app can turn them
//  into commands.
//

import SwiftUI
import MetalKit

// Custom MTKView subclass to capture scroll wheel, hover and right-click events directly
class InteractiveMTKView: MTKView {
    var onScroll: ((NSEvent) -> Void)?
    var onMouseMoved: ((CGPoint) -> Void)?
    var onMouseExited: (() -> Void)?
    var onRightClick: (() -> Void)?

    private var hoverArea: NSTrackingArea?

    override func scrollWheel(with event: NSEvent) {
        onScroll?(event)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let hoverArea {
            removeTrackingArea(hoverArea)
        }
        let area = NSTrackingArea(rect: .zero,
                                  options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
                                  owner: self,
                                  userInfo: nil)
        addTrackingArea(area)
        hoverArea = area
    }

    override func mouseMoved(with event: NSEvent) {
        onMouseMoved?(convert(event.locationInWindow, from: nil))
    }

    override func mouseExited(with event: NSEvent) {
        onMouseExited?()
    }

    override func rightMouseDown(with event: NSEvent) {
        onRightClick?()
    }
}

struct MetalCanvasView: NSViewRepresentable {
    let batches: [GPUBatch]
    /// Where the rubber band arrives; it goes to the renderer without a SwiftUI update.
    var previewChannel: PreviewChannel? = nil
    /// Changing this value puts the camera back to the top view.
    var resetViewToken: Int = 0
    /// The mouse moved over the canvas (model coordinates), or left it (nil).
    var onHover: (SIMD2<Double>?) -> Void = { _ in }
    var onClick: (SIMD2<Double>) -> Void = { _ in }
    /// Model units per screen point, reported before every hover and click. Picking needs it.
    var onScale: (Double) -> Void = { _ in }
    var onRightClick: () -> Void = {}

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeNSView(context: Context) -> MTKView {
        let mtkView = InteractiveMTKView()
        guard let renderer = MetalRenderer(metalView: mtkView) else {
            return mtkView
        }

        context.coordinator.renderer = renderer
        context.coordinator.view = mtkView
        mtkView.delegate = renderer
        mtkView.isPaused = false
        mtkView.enableSetNeedsDisplay = false
        mtkView.preferredFramesPerSecond = 60
        previewChannel?.handler = { [weak renderer] batches in renderer?.previewBatches = batches }

        // Handle Scroll Wheel / Pinch for Zooming
        mtkView.onScroll = { [weak coordinator = context.coordinator] event in
            coordinator?.handleScroll(event)
        }
        mtkView.onMouseMoved = { [weak coordinator = context.coordinator] location in
            coordinator?.handleHover(location)
        }
        mtkView.onMouseExited = { [weak coordinator = context.coordinator] in
            coordinator?.parent.onHover(nil)
        }
        mtkView.onRightClick = { [weak coordinator = context.coordinator] in
            coordinator?.parent.onRightClick()
        }

        // Setup Gesture Recognizers for Pan / Orbit and Click
        let panGesture = NSPanGestureRecognizer(target: context.coordinator,
                                                action: #selector(Coordinator.handlePan(_:)))
        mtkView.addGestureRecognizer(panGesture)
        let clickGesture = NSClickGestureRecognizer(target: context.coordinator,
                                                    action: #selector(Coordinator.handleClick(_:)))
        mtkView.addGestureRecognizer(clickGesture)

        return mtkView
    }

    func updateNSView(_ nsView: MTKView, context: Context) {
        let coordinator = context.coordinator
        coordinator.parent = self          // the callbacks must be the latest ones
        coordinator.renderer?.updateGeometry(batches: batches)
        if coordinator.lastResetToken != resetViewToken {
            coordinator.lastResetToken = resetViewToken
            coordinator.renderer?.camera.reset()
        }
    }

    class Coordinator: NSObject {
        var parent: MetalCanvasView
        var renderer: MetalRenderer?
        weak var view: MTKView?
        var lastResetToken = 0

        init(_ parent: MetalCanvasView) {
            self.parent = parent
            self.lastResetToken = parent.resetViewToken
        }

        /// The model point under a position in the view (view coordinates, y up).
        private func modelPoint(at location: CGPoint) -> SIMD2<Double>? {
            guard let camera = renderer?.camera, let view, view.bounds.width > 0, view.bounds.height > 0 else {
                return nil
            }
            camera.aspectRatio = Float(view.bounds.width / view.bounds.height)
            let ndc = SIMD2<Float>(Float(location.x / view.bounds.width) * 2 - 1,
                                   Float(location.y / view.bounds.height) * 2 - 1)
            return camera.modelPoint(ndc: ndc)
        }

        /// Tells the app how many model units one screen point is worth at the current zoom.
        private func reportScale() {
            guard let camera = renderer?.camera, let view else {
                return
            }
            parent.onScale(Double(camera.unitsPerPoint(viewHeight: Float(view.bounds.height))))
        }

        func handleHover(_ location: CGPoint) {
            reportScale()
            parent.onHover(modelPoint(at: location))
        }

        @objc func handlePan(_ gesture: NSPanGestureRecognizer) {
            guard let camera = renderer?.camera, let view = gesture.view else {
                return
            }
            let translation = gesture.translation(in: view)

            if NSEvent.modifierFlags.contains(.shift) {
                // Shift + Drag: orbit the camera
                let sensitivity: Float = 0.005
                camera.rotation.y -= Float(translation.x) * sensitivity
                camera.rotation.x = max(-.pi/2, min(.pi/2, camera.rotation.x + Float(translation.y) * sensitivity))
            } else {
                // Drag: pan. The drawing follows the cursor at any zoom level.
                let scale = camera.unitsPerPoint(viewHeight: Float(view.bounds.height))
                camera.target.x -= Float(translation.x) * scale
                camera.target.y -= Float(translation.y) * scale
            }
            gesture.setTranslation(.zero, in: view)
        }

        @objc func handleClick(_ gesture: NSClickGestureRecognizer) {
            guard let point = modelPoint(at: gesture.location(in: gesture.view)) else {
                return
            }
            reportScale()
            parent.onClick(point)
        }

        func handleScroll(_ event: NSEvent) {
            guard let camera = renderer?.camera, let view else {
                return
            }
            let location = view.convert(event.locationInWindow, from: nil)
            let before = modelPoint(at: location)

            // Adjust zoom sensitivity (scrolling deltaY)
            let zoomSensitivity: Float = 0.5
            let delta = Float(event.scrollingDeltaY) * zoomSensitivity

            // Smooth zoom exponential scaling or linear step
            if event.hasPreciseScrollingDeltas {
                camera.distance -= delta * (camera.distance * 0.02)
            } else {
                camera.distance -= delta * 2.0
            }

            // Clamp distance to prevent zooming into the plane or out into infinity
            camera.distance = max(Camera.minDistance, min(Camera.maxDistance, camera.distance))

            // Zoom towards the cursor: keep the model point under it where it was
            if let before, let after = modelPoint(at: location) {
                camera.target.x += Float(before.x - after.x)
                camera.target.y += Float(before.y - after.y)
            }
        }
    }
}
