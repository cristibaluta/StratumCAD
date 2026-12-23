//
//  Demo.swift
//  StratumCAD
//
//  Base class of the demos. A demo is a transcript: a list of complete commands that is replayed on
//  an empty document (spec "Transcripts"). This class also turns the library's `CAD.RenderBatch`
//  (Float vertices, indices and runs) into Metal buffers, which is all the canvas needs.
//

import Foundation
import MetalKit
import simd
import StratumCAD

class Demo {

    let device = MTLCreateSystemDefaultDevice()!

    /// What a demo button hands to the workspace.
    struct DemoResult {
        /// Complete commands, replayed in order on an empty document.
        let commands: [String]
        var info: DemoInfo = DemoInfo()
        /// Points to pick at once the commands have run (step 6.2). They are asked again after every change.
        var probes: [Probe] = []
        /// Selection rectangles to apply once the commands have run (step 6.3). Asked again after every change.
        var boxes: [SelectionBox] = []
        /// Snap queries to run once the commands have run (step 6.4). Asked again after every change.
        var snaps: [SnapProbe] = []
        /// Clicks that become command text (step 6.5). Asked again after every change.
        var clicks: [ClickProbe] = []
        /// Global parameters set in the session, in this order, before the commands run (a refused one is
        /// logged and skipped).
        var parameters: [CAD.Parameter] = []
        /// A parameters file, loaded before `parameters`.
        var parametersJSON: String? = nil
    }

    /// One click that a demo turns into command text with the library (step 6.5), and the command it then
    /// previews with that text. The canvas draws a ring around the click, the marker of the snap (or the
    /// object picked), and what the command would do: new geometry in orange, erased objects in red.
    struct ClickProbe {
        enum Target {
            /// A point argument: `session.pointReference(at:)`, or the coordinates when nothing snaps.
            case point
            /// An object argument: `session.objectReference(at:)`.
            case object
        }

        let name: String
        let point: SIMD2<Double>
        /// The command, with `{}` where the click goes.
        let command: String
        var target: Target = .point
        /// The point being drawn from, for tangent and perpendicular snaps.
        var from: SIMD2<Double>? = nil
        var kinds: Set<CAD.SnapKind>? = nil
        var aperture: Double = CAD.defaultSnapAperture
        var pixelSize: Double = 0.25

        var radius: Double {
            aperture * pixelSize
        }
    }

    /// One snap query that a demo asks the library, and the canvas draws: a ring of the snap distance
    /// around the point, the marker of the snap found, and a line from the point being drawn from.
    struct SnapProbe {
        let name: String
        let point: SIMD2<Double>
        /// The point being drawn from, for tangent and perpendicular snaps.
        var from: SIMD2<Double>? = nil
        /// The running snaps that are on; nil is all of them.
        var kinds: Set<CAD.SnapKind>? = nil
        var aperture: Double = CAD.defaultSnapAperture
        var pixelSize: Double = 0.25

        var radius: Double {
            aperture * pixelSize
        }
    }

    /// One selection rectangle that a demo asks the library about. Dragging from left to right makes a
    /// window, from right to left a crossing selection, like in the app.
    struct SelectionBox {
        let name: String
        let from: SIMD2<Double>
        let to: SIMD2<Double>

        var mode: CAD.BoxSelectionMode {
            CAD.BoxSelectionMode.forDrag(from: from, to: to)
        }
    }

    /// One pick query that a demo asks the library, and the canvas draws: a ring of the pick distance
    /// around the point, and a line to the object that was found.
    struct Probe {
        let name: String
        let point: SIMD2<Double>
        /// The pick distance in screen pixels.
        var aperture: Double = CAD.defaultPickAperture
        /// Model units per screen pixel the query is made for.
        var pixelSize: Double = 0.5

        /// The pick distance in model units, which is the radius of the ring.
        var radius: Double {
            aperture * pixelSize
        }
    }

    // MARK: - Colors

    static let documentColor = SIMD4<Float>(0.92, 0.93, 0.95, 1.0)
    /// Half the width of the cross that marks a POINT object, in model units (mm).
    static let pointMarkerSize: Float = 1.5
    static let previewColor = SIMD4<Float>(1.0, 0.6, 0.1, 1.0)
    /// The object under the cursor in the Pick tool, and the line from a probe to the object it found.
    static let pickColor = SIMD4<Float>(0.2, 0.9, 1.0, 1.0)
    /// A probe that found an object, and one that found nothing.
    static let probeHitColor = SIMD4<Float>(1.0, 0.9, 0.2, 1.0)
    static let probeMissColor = SIMD4<Float>(1.0, 0.3, 0.3, 1.0)

    /// AutoCAD colour indices 1 to 7 on a dark background; anything else is a neutral grey.
    static func color(_ c: CAD.Color) -> SIMD4<Float> {
        switch c {
        case .index(1): return SIMD4(1.0, 0.25, 0.25, 1)
        case .index(2): return SIMD4(1.0, 1.0, 0.3, 1)
        case .index(3): return SIMD4(0.3, 1.0, 0.3, 1)
        case .index(4): return SIMD4(0.3, 1.0, 1.0, 1)
        case .index(5): return SIMD4(0.4, 0.55, 1.0, 1)
        case .index(6): return SIMD4(1.0, 0.4, 1.0, 1)
        case .index(7), .byLayer, .byBlock: return documentColor
        case .index: return SIMD4(0.6, 0.6, 0.6, 1)
        case let .trueColor(r, g, b): return SIMD4(Float(r) / 255, Float(g) / 255, Float(b) / 255, 1)
        }
    }

    // MARK: - Number formatting for command text

    /// `12.5`, `-3`, `0`: up to four decimals, a point as the separator, no trailing zeros.
    static func format(_ v: Double) -> String {
        var s = String(format: "%.4f", v)
        while s.hasSuffix("0") {
            s.removeLast()
        }
        if s.hasSuffix(".") {
            s.removeLast()
        }
        return (s == "-0" || s.isEmpty) ? "0" : s
    }

    static func format(_ p: SIMD2<Double>) -> String {
        "\(format(p.x)),\(format(p.y))"
    }

    /// `280 mm`, `90 deg` or `6`: a parameter value in the units it is kept in.
    static func format(_ q: CAD.Quantity) -> String {
        switch q.kind {
        case .length: return "\(format(q.value)) mm"
        case .angle: return "\(format(q.value)) deg"
        case .scalar: return format(q.value)
        }
    }

    // MARK: - Picking overlays

    /// A ring of `radius` around `center`, as a line list.
    static func ringVertices(center: SIMD2<Double>,
                             radius: Double,
                             color: SIMD4<Float>,
                             segments: Int = 32) -> [RenderVertex] {
        var out: [RenderVertex] = []
        for i in 0..<segments {
            let a0 = 2 * Double.pi * Double(i) / Double(segments)
            let a1 = 2 * Double.pi * Double(i + 1) / Double(segments)
            let p0 = center + SIMD2(cos(a0), sin(a0)) * radius
            let p1 = center + SIMD2(cos(a1), sin(a1)) * radius
            out.append(RenderVertex(position: SIMD3(Float(p0.x), Float(p0.y), 0), color: color, dist: 0))
            out.append(RenderVertex(position: SIMD3(Float(p1.x), Float(p1.y), 0), color: color, dist: 0))
        }
        return out
    }

    /// The marker of a snap.
    static let snapColor = SIMD4<Float>(0.3, 1.0, 0.3, 1.0)
    /// The colour of the selected objects in the Select tool.
    static let selectedColor = SIMD4<Float>(0.4, 0.7, 1.0, 1.0)
    /// The outline of a window (fully inside) and of a crossing (touching) selection.
    static let windowColor = SIMD4<Float>(0.3, 0.5, 1.0, 1.0)
    static let crossingColor = SIMD4<Float>(0.3, 0.9, 0.4, 1.0)

    static func boxColor(_ mode: CAD.BoxSelectionMode) -> SIMD4<Float> {
        mode == .window ? windowColor : crossingColor
    }

    /// The outline of the rectangle with corners `a` and `b`, as a line list of four segments.
    static func rectangleVertices(from a: SIMD2<Double>,
                                  to b: SIMD2<Double>,
                                  color: SIMD4<Float>) -> [RenderVertex] {
        let corners = [SIMD2(a.x, a.y), SIMD2(b.x, a.y), SIMD2(b.x, b.y), SIMD2(a.x, b.y)]
        var out: [RenderVertex] = []
        for i in 0..<4 {
            let start = corners[i]
            let end = corners[(i + 1) % 4]
            let length = Float(start.distance(to: end))
            out.append(RenderVertex(position: SIMD3(Float(start.x), Float(start.y), 0), color: color, dist: 0))
            out.append(RenderVertex(position: SIMD3(Float(end.x), Float(end.y), 0), color: color, dist: length))
        }
        return out
    }

    static func snapName(_ kind: CAD.SnapKind) -> String {
        switch kind {
        case .endpoint: return "endpoint"
        case .midpoint: return "midpoint"
        case .center: return "center"
        case .intersection: return "intersection"
        case .tangent: return "tangent"
        case .perpendicular: return "perpendicular"
        case .nearest: return "nearest"
        }
    }

    /// The marker of a snap kind, `size` being its half width: a square for an endpoint, a triangle for a
    /// midpoint, a circle for a center, an X for an intersection, a circle on a line for a tangent, a right
    /// angle for a perpendicular and an hourglass for the nearest point.
    static func snapMarkerVertices(kind: CAD.SnapKind,
                                   at c: SIMD2<Double>,
                                   size s: Double,
                                   color: SIMD4<Float>) -> [RenderVertex] {
        func seg(_ ax: Double, _ ay: Double, _ bx: Double, _ by: Double) -> [RenderVertex] {
            segmentVertices(from: c + SIMD2(ax, ay), to: c + SIMD2(bx, by), color: color)
        }
        switch kind {
        case .endpoint:
            return seg(-s, -s, s, -s) + seg(s, -s, s, s) + seg(s, s, -s, s) + seg(-s, s, -s, -s)
        case .midpoint:
            return seg(-s, -s, s, -s) + seg(s, -s, 0, s) + seg(0, s, -s, -s)
        case .center:
            return ringVertices(center: c, radius: s, color: color, segments: 16)
        case .intersection:
            return seg(-s, -s, s, s) + seg(-s, s, s, -s)
        case .tangent:
            return ringVertices(center: c, radius: s * 0.8, color: color, segments: 16) + seg(-s, -s, s, -s)
        case .perpendicular:
            return seg(-s, -s, -s, s) + seg(-s, -s, s, -s) + seg(-s, 0, 0, 0) + seg(0, 0, 0, -s)
        case .nearest:
            return seg(-s, s, s, s) + seg(s, s, -s, -s) + seg(-s, -s, s, -s) + seg(s, -s, -s, s)
        }
    }

    /// A segment from `a` to `b`, as a line list.
    static func segmentVertices(from a: SIMD2<Double>,
                                to b: SIMD2<Double>,
                                color: SIMD4<Float>) -> [RenderVertex] {
        [RenderVertex(position: SIMD3(Float(a.x), Float(a.y), 0), color: color, dist: 0),
         RenderVertex(position: SIMD3(Float(b.x), Float(b.y), 0), color: color, dist: 0)]
    }

    /// A small plus sign at `center`, `size` being the length of each arm.
    static func crossVertices(center: SIMD2<Double>,
                              size: Double,
                              color: SIMD4<Float>) -> [RenderVertex] {
        segmentVertices(from: center - SIMD2(size, 0), to: center + SIMD2(size, 0), color: color)
            + segmentVertices(from: center - SIMD2(0, size), to: center + SIMD2(0, size), color: color)
    }

    /// What kind of object an entity is, for the info panel.
    static func kindName(of curve: CAD.Curve) -> String {
        switch curve {
        case .point: return "point"
        case .line: return "line"
        case .circle: return "circle"
        case .arc: return "arc"
        case .spline: return "spline"
        case .text(let t): return t.isMultiline ? "multiline text" : "text"
        case .raw: return "raw record"
        }
    }

    // MARK: - Library render batch to GPU buffers

    /// Turns the runs and point markers of a `CAD.RenderBatch` into line-list GPU batches: one for solid
    /// lines and one for construction geometry, which is drawn dashed. The batch's vertices are relative to its
    /// `origin`; the demo always asks for `origin: .zero`, so they are model coordinates.
    ///
    /// - Parameter color: Draws everything in this colour (used for the preview) instead of the
    ///   colour of each run.
    func gpuBatches(from batch: CAD.RenderBatch,
                    color override: SIMD4<Float>? = nil,
                    dashLength: Float = 3.0) -> [GPUBatch] {
        var solid: [RenderVertex] = []
        var dashed: [RenderVertex] = []

        for run in batch.runs {
            let color = override ?? Demo.color(run.color)
            var i = run.indexRange.lowerBound
            while i + 1 < run.indexRange.upperBound {
                let a = batch.vertices[Int(batch.indices[i])]
                let b = batch.vertices[Int(batch.indices[i + 1])]
                let pa = SIMD3<Float>(a.x, a.y, 0)
                let pb = SIMD3<Float>(b.x, b.y, 0)
                let segment = [RenderVertex(position: pa, color: color, dist: 0),
                               RenderVertex(position: pb, color: color, dist: simd_distance(pa, pb))]
                if run.isConstruction {
                    dashed += segment
                } else {
                    solid += segment
                }
                i += 2
            }
        }

        // Dimension annotations (step 10.3): their lines, arrow outlines and text, in amber (driven ones grey).
        for run in batch.dimensions {
            let color = override ?? (run.isDriving ? SIMD4<Float>(0.95, 0.72, 0.3, 1) : SIMD4<Float>(0.6, 0.62, 0.66, 1))
            var i = run.indexRange.lowerBound
            while i + 1 < run.indexRange.upperBound {
                let a = batch.vertices[Int(batch.indices[i])]
                let b = batch.vertices[Int(batch.indices[i + 1])]
                let pa = SIMD3<Float>(a.x, a.y, 0)
                let pb = SIMD3<Float>(b.x, b.y, 0)
                solid += [RenderVertex(position: pa, color: color, dist: 0),
                          RenderVertex(position: pb, color: color, dist: simd_distance(pa, pb))]
                i += 2
            }
        }

        // POINT objects are not lines: each one is drawn as a small X.
        let h = Demo.pointMarkerSize
        for marker in batch.points {
            let color = override ?? Demo.color(marker.color)
            let c = marker.position
            let ends = [SIMD2<Float>(c.x - h, c.y - h), SIMD2<Float>(c.x + h, c.y + h),
                        SIMD2<Float>(c.x - h, c.y + h), SIMD2<Float>(c.x + h, c.y - h)]
            for e in ends {
                solid.append(RenderVertex(position: SIMD3<Float>(e.x, e.y, 0), color: color, dist: 0))
            }
        }

        var out: [GPUBatch] = []
        if let b = makeBatch(solid) {
            out.append(b)
        }
        if let b = makeBatch(dashed, isDashed: true, dashLength: dashLength) {
            out.append(b)
        }
        return out
    }

    /// Builds one GPU batch. Returns nil for no vertices: an empty `makeBuffer` call is invalid.
    func makeBatch(_ vertices: [RenderVertex],
                   type: MTLPrimitiveType = .line,
                   isDashed: Bool = false,
                   dashLength: Float = 5.0) -> GPUBatch? {
        guard !vertices.isEmpty,
              let buffer = device.makeBuffer(bytes: vertices,
                                             length: vertices.count * MemoryLayout<RenderVertex>.stride,
                                             options: .storageModeShared) else {
            return nil
        }
        return GPUBatch(vertexBuffer: buffer,
                        vertexCount: vertices.count,
                        primitiveType: type,
                        isDashed: isDashed,
                        dashLength: dashLength)
    }

    // MARK: - Grid

    /// A grid with a line every `step` mm (a stronger one every `majorEvery`), and the X axis in red
    /// and the Y axis in green. Built once.
    func gridBatches(extent: Float = 1000, step: Float = 10, majorEvery: Int = 5) -> [GPUBatch] {
        var minor: [RenderVertex] = []
        var major: [RenderVertex] = []
        var axes: [RenderVertex] = []

        func line(_ a: SIMD2<Float>, _ b: SIMD2<Float>, _ color: SIMD4<Float>, into array: inout [RenderVertex]) {
            array.append(RenderVertex(position: SIMD3(a.x, a.y, 0), color: color, dist: 0))
            array.append(RenderVertex(position: SIMD3(b.x, b.y, 0), color: color, dist: 0))
        }

        let minorColor = SIMD4<Float>(0.17, 0.18, 0.21, 1)
        let majorColor = SIMD4<Float>(0.24, 0.25, 0.29, 1)
        let n = Int(extent / step)
        for i in -n...n where i != 0 {
            let v = Float(i) * step
            if i % majorEvery == 0 {
                line(SIMD2(v, -extent), SIMD2(v, extent), majorColor, into: &major)
                line(SIMD2(-extent, v), SIMD2(extent, v), majorColor, into: &major)
            } else {
                line(SIMD2(v, -extent), SIMD2(v, extent), minorColor, into: &minor)
                line(SIMD2(-extent, v), SIMD2(extent, v), minorColor, into: &minor)
            }
        }
        line(SIMD2(-extent, 0), SIMD2(extent, 0), SIMD4(0.7, 0.2, 0.2, 1), into: &axes)
        line(SIMD2(0, -extent), SIMD2(0, extent), SIMD4(0.2, 0.6, 0.2, 1), into: &axes)

        return [makeBatch(minor), makeBatch(major), makeBatch(axes)].compactMap { $0 }
    }
}
