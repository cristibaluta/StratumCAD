import CADGeometry

extension CAD {
    /// Everything a GPU canvas needs to draw a document, as flat arrays that can go straight into
    /// Metal buffers (step 4.4).
    ///
    /// - Vertices are `Float` and relative to `origin`: the origin is subtracted in `Double` first, so
    ///   drawings far from (0, 0) stay accurate. The app adds `origin` back in its view transform.
    /// - Indices form a line list: every two indices are one segment.
    /// - Each `Run` is one entity's range of indices, with the properties the app needs to style it.
    ///   Colour, linetype and lineweight are already resolved from the layer ("by layer").
    /// - Standalone points (POINT objects) are not lines, so they are listed separately.
    ///
    /// Points, lines, circles, arcs and splines are drawn. Circles, arcs and splines are flattened into short segments,
    /// with the chord error kept under about a quarter of a pixel at `pixelSize`. `undrawn` lists the
    /// visible entities that cannot be drawn (raw records, or a curve with a missing point), so nothing
    /// disappears silently.
    public struct RenderBatch: Sendable, Equatable {
        public struct Run: Sendable, Equatable {
            public var entity: ID
            public var layer: ID
            public var color: Color
            public var linetype: ID?
            public var lineweight: Double?
            /// Construction geometry is drawn by the app in its own style and never sent to CAM.
            public var isConstruction: Bool
            /// Range inside `RenderBatch.indices`.
            public var indexRange: Range<Int>
        }

        /// One dimension annotation: its lines (extension and dimension lines, arrow outlines and text strokes)
        /// in `indices`, and its filled arrowheads in `triangles`.
        public struct DimensionRun: Sendable, Equatable {
            /// The dimension constraint; nil for a live dimension of a preview.
            public var constraint: ID?
            public var kind: Constraint.Kind
            /// Driving dimensions set the geometry, driven ones report it. Apps usually colour them apart.
            public var isDriving: Bool
            /// What a live dimension stands for; nil for the dimensions of the drawing.
            public var role: LiveDimensionRole?
            /// Range inside `RenderBatch.indices` (a line list).
            public var indexRange: Range<Int>
            /// Range inside `RenderBatch.triangles` (a triangle list).
            public var triangleRange: Range<Int>
        }

        public struct PointMarker: Sendable, Equatable {
            public var entity: ID
            public var layer: ID
            public var color: Color
            public var position: SIMD2<Float>
        }

        /// Model coordinates that vertex (0, 0) stands for.
        public var origin: SIMD2<Double>
        /// Model units per screen pixel this batch was made for. Used from phase 5 on to keep the
        /// chord error of flattened arcs under about a quarter of a pixel.
        public var pixelSize: Double
        public var vertices: [SIMD2<Float>]
        public var indices: [UInt32]
        /// One run per drawn entity, in ascending entity ID order.
        public var runs: [Run]
        public var points: [PointMarker]
        /// Visible entities that this version cannot draw yet.
        public var undrawn: [ID]
        /// Dimension annotations (step 10.3), drawn from `indices` like the runs. Empty in the batch of the
        /// drawing's entities: see `Snapshot.dimensionBatch` and `PreviewResult.liveDimensionBatch`.
        public var dimensions: [DimensionRun]
        /// Triangle list (three indices a triangle) that fills the arrowheads of `dimensions`.
        public var triangles: [UInt32]

        public var isEmpty: Bool {
            runs.isEmpty && points.isEmpty && dimensions.isEmpty
        }

        public init(origin: SIMD2<Double> = .zero, pixelSize: Double = 1) {
            self.origin = origin
            self.pixelSize = pixelSize
            self.vertices = []
            self.indices = []
            self.runs = []
            self.points = []
            self.undrawn = []
            self.dimensions = []
            self.triangles = []
        }

        /// Builds the batch for `document`.
        ///
        /// - Parameters:
        ///   - visible: the part of the model space on screen, in model coordinates. Entities fully
        ///     outside it are left out. Nil draws everything.
        ///   - pixelSize: model units per screen pixel.
        ///   - origin: the model point that vertex (0, 0) stands for.
        ///   - entities: only these entities. Used to rebuild just the runs a change set touched
        ///     (see `ChangeSet.entitiesToRebuild(in:)`). Nil draws every entity.
        ///
        /// Hidden entities and entities on hidden or frozen layers are not drawn.
        public init(document: Document,
                    visible: Bounds? = nil,
                    pixelSize: Double = 1,
                    origin: SIMD2<Double> = .zero,
                    entities: Set<ID>? = nil) {
            self.init(origin: origin, pixelSize: pixelSize)

            func local(_ p: SIMD2<Double>) -> SIMD2<Float> {
                let d = p - origin
                return SIMD2<Float>(Float(d.x), Float(d.y))
            }

            // A quarter of a pixel; a batch made without a usable pixel size falls back to the document tolerance.
            let chordError = (pixelSize > 0 && pixelSize.isFinite)
                ? 0.25 * pixelSize
                : document.header.tolerances.curve

            let space = document.modelSpace
            let ids = (entities.map { Array($0) } ?? Array(space.entities.keys)).sorted()
            for id in ids {
                guard let entity = space.entities[id],
                      let layer = document.tables.layers[entity.layer] else { continue }
                guard entity.isVisible, !layer.isHidden, !layer.isFrozen else {
                    continue
                }
                if case .text(let text) = entity.curve {
                    // Text is drawn as the strokes of its glyphs, all in one run.
                    guard let layout = document.textLayout(text) else {
                        undrawn.append(id)
                        continue
                    }
                    if let visible {
                        let b = layout.bounds
                        if b.max.x < visible.min.x || b.min.x > visible.max.x
                            || b.max.y < visible.min.y || b.min.y > visible.max.y { continue }
                    }
                    let from = indices.count
                    appendStrokes(layout.strokes)
                    runs.append(Run(entity: id,
                                    layer: entity.layer,
                                    color: entity.color == .byLayer ? layer.color : entity.color,
                                    linetype: entity.linetype ?? layer.linetype,
                                    lineweight: entity.lineweight ?? layer.lineweight,
                                    isConstruction: entity.isConstruction,
                                    indexRange: from..<indices.count))
                    continue
                }
                guard let shape = entity.curve.primitive(position: { document.position(of: $0) }) else {
                    undrawn.append(id)
                    continue
                }
                if let visible {
                    let b = shape.bounds
                    if b.max.x < visible.min.x || b.min.x > visible.max.x
                        || b.max.y < visible.min.y || b.min.y > visible.max.y { continue }
                }

                let color = entity.color == .byLayer ? layer.color : entity.color
                var polyline: [SIMD2<Double>] = []
                var isClosed = false
                switch shape {
                case let .point(p):
                    points.append(PointMarker(entity: id, layer: entity.layer, color: color, position: local(p)))
                    continue
                case let .line(start, end):
                    polyline = [start, end]
                case .circle, .arc, .spline:
                    let flat = shape.flattened(maxError: chordError)
                    polyline = flat.points
                    isClosed = flat.isClosed
                }

                let first = UInt32(vertices.count)
                for p in polyline {
                    vertices.append(local(p))
                }
                let from = indices.count
                let segments = isClosed ? polyline.count : polyline.count - 1
                for i in 0..<segments {
                    indices.append(first + UInt32(i))
                    indices.append(first + UInt32((i + 1) % polyline.count))
                }
                runs.append(Run(entity: id,
                                layer: entity.layer,
                                color: color,
                                linetype: entity.linetype ?? layer.linetype,
                                lineweight: entity.lineweight ?? layer.lineweight,
                                isConstruction: entity.isConstruction,
                                indexRange: from..<indices.count))
            }
        }
    }
}

extension CAD.RenderBatch {
    func local(_ p: SIMD2<Double>) -> SIMD2<Float> {
        let d = p - origin
        return SIMD2<Float>(Float(d.x), Float(d.y))
    }

    /// Adds open polylines to the vertices and the line list.
    mutating func appendStrokes(_ strokes: [[SIMD2<Double>]]) {
        for stroke in strokes where stroke.count >= 2 {
            let first = UInt32(vertices.count)
            for p in stroke {
                vertices.append(local(p))
            }
            for i in 0..<(stroke.count - 1) {
                indices.append(first + UInt32(i))
                indices.append(first + UInt32(i + 1))
            }
        }
    }

    /// Adds a dimension annotation as one `DimensionRun`: its lines, the outlines of its arrows and the strokes of
    /// its text as lines, and its arrows as filled triangles.
    public mutating func append(_ graphic: CAD.DimensionGraphic, role: CAD.LiveDimensionRole? = nil) {
        let from = indices.count
        appendStrokes(graphic.segments.map { [$0.start, $0.end] })
        appendStrokes(graphic.arrows.map { $0 + [$0[0]] })
        appendStrokes(graphic.label.strokes)
        let triangleStart = triangles.count
        for arrow in graphic.arrows where arrow.count == 3 {
            let first = UInt32(vertices.count)
            for p in arrow {
                vertices.append(local(p))
            }
            triangles += [first, first + 1, first + 2]
        }
        dimensions.append(DimensionRun(constraint: graphic.constraint,
                                       kind: graphic.kind,
                                       isDriving: graphic.isDriving,
                                       role: role,
                                       indexRange: from..<indices.count,
                                       triangleRange: triangleStart..<triangles.count))
    }
}

extension CAD.Snapshot {
    /// Vertices, indices and per-entity runs for a GPU canvas. See `CAD.RenderBatch`.
    public func renderBatch(visible: CAD.Bounds? = nil,
                            pixelSize: Double = 1,
                            origin: SIMD2<Double> = .zero,
                            entities: Set<CAD.ID>? = nil) -> CAD.RenderBatch {
        CAD.RenderBatch(document: document,
                        visible: visible,
                        pixelSize: pixelSize,
                        origin: origin,
                        entities: entities)
    }
}

extension CAD.ChangeSet {
    /// Entities whose runs must be rebuilt after this change: the ones added or modified, and the
    /// ones on a layer that changed (its colour or visibility may have changed). A full reload
    /// rebuilds everything. Pass the result as `entities:` to `renderBatch`. Entities in
    /// `removedEntityIDs` must be dropped from the app's buffers.
    public func entitiesToRebuild(in document: CAD.Document) -> Set<CAD.ID> {
        if isFullReload {
            return Set(document.modelSpace.entities.keys)
        }
        var out = changedEntityIDs
        // Moving a point changes every entity that uses it, though only the point is in the change set.
        var movedPoints = Set<CAD.ID>()
        for r in modified {
            if case let .point(id) = r {
                movedPoints.insert(id)
            }
        }
        if !movedPoints.isEmpty {
            for (id, e) in document.modelSpace.entities where !movedPoints.isDisjoint(with: e.curve.pointIDs) {
                out.insert(id)
            }
        }
        var layers = Set<CAD.ID>()
        for r in added.union(modified) {
            if case let .layer(id) = r {
                layers.insert(id)
            }
        }
        if !layers.isEmpty {
            for (id, e) in document.modelSpace.entities where layers.contains(e.layer) {
                out.insert(id)
            }
        }
        return out.filter { document.modelSpace.entities[$0] != nil }
    }
}
