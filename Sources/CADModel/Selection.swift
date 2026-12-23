//
//  Selection.swift
//  StratumCAD
//
//  Selection sets (step 6.3): pick, window and crossing queries, and a set that the app combines
//  their results into (replace, add, remove, toggle).
//

import CADGeometry

extension CAD {
    /// How a selection rectangle chooses objects.
    public enum BoxSelectionMode: Sendable, Equatable {
        /// Objects that lie fully inside the rectangle (drag from left to right).
        case window
        /// Objects that touch the rectangle: inside it, or crossing its sides (drag from right to left).
        case crossing
    }

    /// What a new result does to the selection it is applied to.
    public enum SelectionCombine: Sendable, Equatable {
        /// The result becomes the selection.
        case replace
        /// The result is added.
        case add
        /// The result is taken out.
        case remove
        /// Objects of the result that are selected are taken out, and the others are added.
        case toggle
    }

    /// A set of object IDs. It belongs to the app, not to the document: it has no undo step and
    /// no revision. After the document changes, `pruned(in:)` drops the IDs that no longer exist.
    public struct Selection: Sendable, Equatable {
        public private(set) var ids: Set<ID>

        public init() {
            self.ids = []
        }

        public init(_ ids: some Sequence<ID>) {
            self.ids = Set(ids)
        }

        public var isEmpty: Bool {
            ids.isEmpty
        }

        public var count: Int {
            ids.count
        }

        /// The IDs in ascending order.
        public var sorted: [ID] {
            ids.sorted()
        }

        /// The selection as it is written in command text: `#12 #15`.
        public var references: String {
            sorted.map { "#\($0)" }.joined(separator: " ")
        }

        public func contains(_ id: ID) -> Bool {
            ids.contains(id)
        }

        public mutating func clear() {
            ids.removeAll()
        }

        /// Applies the result of a query: `replace` makes it the selection, the others change it.
        public mutating func apply(_ result: some Sequence<ID>, _ combine: SelectionCombine = .replace) {
            switch combine {
            case .replace:
                ids = Set(result)
            case .add:
                ids.formUnion(result)
            case .remove:
                ids.subtract(result)
            case .toggle:
                let incoming = Set(result)
                ids = ids.symmetricDifference(incoming)
            }
        }

        /// Applies the result of a pick. Nothing found clears the selection when replacing, and does
        /// nothing for the other ways of combining, so a missed click cannot lose a selection by accident.
        public mutating func apply(_ hit: PickHit?, _ combine: SelectionCombine = .replace) {
            if let hit {
                apply([hit.entity], combine)
            } else if combine == .replace {
                clear()
            }
        }

        /// The same selection without the IDs that are not objects of the model space any more
        /// (erased, or never made because a command was undone).
        public func pruned(in document: Document) -> Selection {
            Selection(ids.filter { document.modelSpace.entities[$0] != nil })
        }
    }
}

extension CAD.Document {
    /// The objects that are drawn, with their shape. Hidden objects, objects on a hidden or frozen layer, and
    /// objects with no shape are left out, as in `pickCandidates`.
    func drawnShapes() -> [(id: CAD.ID, shape: CAD.Primitive)] {
        var out: [(id: CAD.ID, shape: CAD.Primitive)] = []
        for (id, entity) in modelSpace.entities {
            guard entity.isVisible,
                  let layer = tables.layers[entity.layer],
                  !layer.isHidden,
                  !layer.isFrozen,
                  let shape = entity.curve.primitive(position: { self.position(of: $0) }) else {
                continue
            }
            out.append((id: id, shape: shape))
        }
        return out
    }

    /// The objects chosen by a rectangle, in ascending ID order.
    ///
    /// - `window`: the whole object is inside. An object that lies on a side of the rectangle is inside.
    /// - `crossing`: the object is inside, or touches the rectangle. Curves are tested as short segments
    ///   whose chords stay within the join tolerance of the curve.
    ///
    /// The same objects are left out as in picking: hidden ones, ones on hidden or frozen layers, and ones
    /// with no shape. Objects on a locked layer and construction geometry are included.
    public func select(box: CAD.Bounds, mode: CAD.BoxSelectionMode) -> [CAD.ID] {
        let tolerance = header.tolerances.join
        let area = CAD.Bounds(min: pointwiseMin(box.min, box.max), max: pointwiseMax(box.min, box.max))
        var found: [CAD.ID] = []
        for (id, shape) in drawnShapes() {
            let bounds = shape.bounds
            switch mode {
            case .window:
                if area.contains(bounds.min, tolerance: tolerance) && area.contains(bounds.max, tolerance: tolerance) {
                    found.append(id)
                }
            case .crossing:
                if Self.touches(shape, bounds: bounds, area: area, tolerance: tolerance) {
                    found.append(id)
                }
            }
        }
        // Text is chosen by the box around its lines: a window takes it when the whole box is inside, crossing
        // when the box is inside or one of its sides touches the rectangle.
        for (id, entity) in modelSpace.entities {
            guard case .text(let text) = entity.curve,
                  entity.isVisible,
                  let layer = tables.layers[entity.layer],
                  !layer.isHidden,
                  !layer.isFrozen,
                  let layout = textLayout(text) else {
                continue
            }
            let corners = layout.corners
            let allInside = corners.allSatisfy { area.contains($0, tolerance: tolerance) }
            switch mode {
            case .window:
                if allInside {
                    found.append(id)
                }
            case .crossing:
                var touched = allInside
                for i in 0..<4 where !touched {
                    touched = Self.segmentTouches(corners[i], corners[(i + 1) % 4], area: area, tolerance: tolerance)
                }
                // A rectangle drawn inside the text's box touches it too.
                if !touched && layout.boxContains(area.min) {
                    touched = true
                }
                if touched {
                    found.append(id)
                }
            }
        }
        return found.sorted()
    }

    private static func touches(_ shape: CAD.Primitive,
                                bounds: CAD.Bounds,
                                area: CAD.Bounds,
                                tolerance: Double) -> Bool {
        // Boxes that do not overlap cannot touch.
        guard bounds.max.x >= area.min.x - tolerance, bounds.min.x <= area.max.x + tolerance,
              bounds.max.y >= area.min.y - tolerance, bounds.min.y <= area.max.y + tolerance else {
            return false
        }
        // The box of the object inside the rectangle: the object is inside.
        if area.contains(bounds.min, tolerance: tolerance) && area.contains(bounds.max, tolerance: tolerance) {
            return true
        }
        let flat = shape.flattened(maxError: tolerance)
        let points = flat.points
        if points.count == 1 {
            return area.contains(points[0], tolerance: tolerance)
        }
        let segments = flat.isClosed ? points.count : points.count - 1
        for i in 0..<segments {
            if segmentTouches(points[i], points[(i + 1) % points.count], area: area, tolerance: tolerance) {
                return true
            }
        }
        return false
    }

    /// Liang-Barsky: whether the segment from `a` to `b` has a part in the rectangle grown by `tolerance`.
    private static func segmentTouches(_ a: SIMD2<Double>,
                                       _ b: SIMD2<Double>,
                                       area: CAD.Bounds,
                                       tolerance: Double) -> Bool {
        let d = b - a
        let p = [-d.x, d.x, -d.y, d.y]
        let q = [a.x - (area.min.x - tolerance),
                 (area.max.x + tolerance) - a.x,
                 a.y - (area.min.y - tolerance),
                 (area.max.y + tolerance) - a.y]
        var low = 0.0
        var high = 1.0
        for i in 0..<4 {
            if p[i] == 0 {
                if q[i] < 0 {
                    return false
                }
            } else {
                let t = q[i] / p[i]
                if p[i] < 0 {
                    low = Swift.max(low, t)
                } else {
                    high = Swift.min(high, t)
                }
                if low > high {
                    return false
                }
            }
        }
        return true
    }
}

extension CAD.Snapshot {
    /// The objects chosen by a rectangle (see `CAD.Document.select(box:mode:)`). `corner` and `opposite`
    /// are the two corners the user gave, in any order.
    public func select(window corner: SIMD2<Double>,
                       _ opposite: SIMD2<Double>,
                       mode: CAD.BoxSelectionMode) -> [CAD.ID] {
        document.select(box: CAD.Bounds(min: corner, max: opposite), mode: mode)
    }

    /// A rectangle dragged from `start` to `end`: left to right is a window, right to left is crossing.
    /// A drag straight up or down, with no width, is crossing.
    public func select(dragFrom start: SIMD2<Double>, to end: SIMD2<Double>) -> [CAD.ID] {
        select(window: start, end, mode: CAD.BoxSelectionMode.forDrag(from: start, to: end))
    }
}

extension CAD.BoxSelectionMode {
    /// The mode a drag from `start` to `end` stands for: left to right is a window, otherwise crossing.
    public static func forDrag(from start: SIMD2<Double>, to end: SIMD2<Double>) -> CAD.BoxSelectionMode {
        end.x > start.x ? .window : .crossing
    }
}
