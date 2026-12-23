//
//  LiveDimension.swift
//  StratumCAD
//
//  Live dimensions (step 10.3): the sizes of a shape while it is being drawn, as Fusion 360 shows them next
//  to the rubber band. A preview returns them with the shapes, laid out like the dimensions of the drawing.
//

import Foundation
import CADGeometry

extension CAD {
    /// What a live dimension stands for, so the app can let the user type it (as Fusion 360 does) and knows
    /// which part of the command text the typed value replaces.
    public enum LiveDimensionRole: String, Sendable, Equatable, CaseIterable {
        /// The length of a line or segment: `@length<angle`.
        case length
        /// The direction of a line or segment from +X, in degrees: `@length<angle`.
        case angle
        /// The width of a rectangle (`REC p D width height`), or of a slot.
        case width
        /// The height of a rectangle.
        case height
        /// A radius: a circle (`CIRCLE p r`), an arc, a polygon (`POL n p I r`).
        case radius
        /// A diameter: a circle (`CIRCLE p D d`).
        case diameter
        /// The included angle of an arc, in degrees.
        case sweep
    }

    /// The sizes and settings live dimensions are laid out with: the app's dimension style and zoom.
    public struct LiveDimensionContext: Sendable, Equatable {
        public var style: DimensionStyle
        public var pixelSize: Double
        public var units: LengthUnit

        public init(style: DimensionStyle = .standard, pixelSize: Double = 1, units: LengthUnit = .millimetre) {
            self.style = style
            self.pixelSize = pixelSize
            self.units = units
        }

        /// How far from the shape a live dimension sits, in model units: three text heights.
        public var offset: Double {
            3 * style.textHeight.inModel(pixelSize: pixelSize)
        }
    }

    /// One size of a shape being drawn.
    public struct LiveDimension: Sendable, Equatable {
        public var role: LiveDimensionRole
        public var kind: Constraint.Kind
        /// mm, or radians for an angle.
        public var value: Double
        /// The value as the user would type it: in the drawing unit, or in degrees, with no sign.
        public var typedValue: Double
        public var measurement: DimensionMeasurement
        public var labelPosition: SIMD2<Double>
        /// The dimension laid out for drawing; `graphic.text` is its text.
        public var graphic: DimensionGraphic

        public init(role: LiveDimensionRole,
                    kind: Constraint.Kind,
                    value: Double,
                    measurement: DimensionMeasurement,
                    label: SIMD2<Double>,
                    context: LiveDimensionContext) {
            self.role = role
            self.kind = kind
            self.value = value
            self.measurement = measurement
            self.labelPosition = label
            if kind == .angle {
                self.typedValue = abs(value) * 180 / Double.pi
            } else {
                self.typedValue = abs(value) / context.units.millimetresPerUnit
            }
            self.graphic = DimensionLayout.graphic(measurement,
                                                   kind: kind,
                                                   value: value,
                                                   label: label,
                                                   units: context.units,
                                                   style: context.style,
                                                   pixelSize: context.pixelSize)
        }

        /// The length and the direction of a line from `a` to `b`. The length sits on the right of the line as it
        /// is drawn, and the angle from +X at `a`.
        public static func line(from a: SIMD2<Double>,
                                to b: SIMD2<Double>,
                                context: LiveDimensionContext) -> [LiveDimension] {
            guard let u = (b - a).normalized else {
                return []
            }
            let length = a.distance(to: b)
            let side = -u.perpendicular
            let lengthLabel = (a + b) / 2 + side * context.offset
            let angle = (b - a).angle
            let arcRadius = Swift.min(length * 0.5, context.offset * 2)
            let middle = SIMD2<Double>.polar(radius: 1, angle: angle / 2)
            return [
                LiveDimension(role: .length,
                              kind: .distance,
                              value: length,
                              measurement: .aligned(a, b),
                              label: lengthLabel,
                              context: context),
                LiveDimension(role: .angle,
                              kind: .angle,
                              value: abs(angle),
                              measurement: .direction(start: a, end: b),
                              label: a + middle * arcRadius,
                              context: context)
            ]
        }

        /// A radius or diameter of a circle or arc, with its label outside, up and to the right of the center
        /// (or towards `toward`).
        public static func round(center: SIMD2<Double>,
                                 radius: Double,
                                 diameter: Bool,
                                 toward: SIMD2<Double>? = nil,
                                 context: LiveDimensionContext) -> LiveDimension {
            let direction = toward.flatMap { ($0 - center).normalized } ?? SIMD2(1, 1) / 2.squareRoot()
            let label = center + direction * (radius + context.offset)
            if diameter {
                return LiveDimension(role: .diameter,
                                     kind: .diameter,
                                     value: radius * 2,
                                     measurement: .diameter(center: center, radius: radius),
                                     label: label,
                                     context: context)
            }
            return LiveDimension(role: .radius,
                                 kind: .radius,
                                 value: radius,
                                 measurement: .radius(center: center, radius: radius),
                                 label: label,
                                 context: context)
        }
    }
}

extension CAD.Document {
    /// The sizes of finished objects, laid out like live dimensions: the length of every line, the diameter of
    /// every circle and the radius of every arc. They are annotations only, not constraints: nothing is stored.
    /// Objects that are hidden, on a hidden or frozen layer, or construction geometry are left out, and so are
    /// sizes a dimension constraint already shows. `ids` limits them to some objects.
    public func objectDimensions(of ids: Set<CAD.ID>? = nil,
                                 context: CAD.LiveDimensionContext) -> [CAD.LiveDimension] {
        // What the dimension constraints already show: an object (a radius, a line's length) or a pair of points
        var shownObjects = Set<CAD.ID>()
        var shownPairs = Set<[CAD.ID]>()
        for constraint in modelSpace.constraints.values where constraint.kind.isDimension {
            if constraint.refs.count == 1 {
                shownObjects.insert(constraint.refs[0])
            } else {
                shownPairs.insert(constraint.refs.sorted())
            }
        }

        var out: [CAD.LiveDimension] = []
        let keys = (ids.map { Array($0) } ?? Array(modelSpace.entities.keys)).sorted()
        for id in keys {
            guard let entity = modelSpace.entities[id],
                  entity.isVisible,
                  !entity.isConstruction,
                  let layer = tables.layers[entity.layer],
                  !layer.isHidden,
                  !layer.isFrozen,
                  !shownObjects.contains(id) else {
                continue
            }
            switch entity.curve {
            case let .line(s, e):
                guard !shownPairs.contains([s, e].sorted()),
                      let a = position(of: s),
                      let b = position(of: e),
                      a.distance(to: b) > 1e-9 else {
                    continue
                }
                if let length = CAD.LiveDimension.line(from: a, to: b, context: context).first {
                    out.append(length)
                }
            case let .circle(c, r):
                guard let center = position(of: c) else {
                    continue
                }
                out.append(CAD.LiveDimension.round(center: center, radius: r, diameter: true, context: context))
            case let .arc(c, s, e, ccw):
                guard let center = position(of: c), let start = position(of: s), let end = position(of: e) else {
                    continue
                }
                let a0 = ccw ? (start - center).angle : (end - center).angle
                let a1 = ccw ? (end - center).angle : (start - center).angle
                let sweep = CAD.ccwSweep(from: a0, to: a1)
                let middle = SIMD2<Double>.polar(radius: 1, angle: a0 + sweep / 2)
                out.append(CAD.LiveDimension.round(center: center,
                                                   radius: center.distance(to: start),
                                                   diameter: false,
                                                   toward: center + middle,
                                                   context: context))
            default:
                continue
            }
        }
        return out
    }
}

extension CAD.Snapshot {
    /// `CAD.Document.objectDimensions` as a render batch: `dimensions` runs (with their `role`) and filled arrow
    /// `triangles`. Entity runs are empty.
    public func objectDimensionBatch(of ids: Set<CAD.ID>? = nil,
                                     context: CAD.LiveDimensionContext,
                                     origin: SIMD2<Double> = .zero) -> CAD.RenderBatch {
        var batch = CAD.RenderBatch(origin: origin, pixelSize: context.pixelSize)
        for dimension in document.objectDimensions(of: ids, context: context) {
            batch.append(dimension.graphic, role: dimension.role)
        }
        return batch
    }
}
