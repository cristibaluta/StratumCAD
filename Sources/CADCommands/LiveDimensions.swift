import Foundation
import CADModel

/// The live dimensions of a preview (step 10.3): the sizes of the shape a drawing command would make, shown
/// next to it while the user moves the mouse, as Fusion 360 does. They are measured on the document the
/// preview made, so they are exactly the sizes `execute` would give.
enum LiveDimensions {
    static func of(_ command: any CADCommand,
                   _ invocation: Invocation,
                   output: CommandOutput,
                   in document: CAD.Document,
                   context: CAD.LiveDimensionContext) -> [CAD.LiveDimension] {
        let space = document.modelSpace
        let entities = output.createdIDs.compactMap { id in space.entities[id].map { (id, $0.curve) } }
        func position(_ id: CAD.ID) -> SIMD2<Double>? {
            document.position(of: id)
        }
        func hasWord(_ words: [String]) -> Bool {
            invocation.parsed.arguments.contains { argument in
                if case .word(let w) = argument.value {
                    return words.contains(w.uppercased())
                }
                return false
            }
        }

        switch command.spec.name {
        case "LINE", "PLINE":
            // The segment being drawn: the last one made.
            for (_, curve) in entities.reversed() {
                switch curve {
                case let .line(s, e):
                    guard let a = position(s), let b = position(e) else {
                        return []
                    }
                    return CAD.LiveDimension.line(from: a, to: b, context: context)
                case let .arc(c, s, e, _):
                    guard let center = position(c), let start = position(s), let end = position(e) else {
                        return []
                    }
                    return [CAD.LiveDimension.round(center: center, radius: center.distance(to: start),
                                                    diameter: false, toward: end, context: context)]
                default:
                    continue
                }
            }
            return []

        case "CIRCLE":
            guard case let .circle(c, r)? = entities.first?.1, let center = position(c) else {
                return []
            }
            return [CAD.LiveDimension.round(center: center, radius: r, diameter: hasWord(["D", "DIAMETER"]),
                                            context: context)]

        case "ARC":
            guard case let .arc(c, s, e, ccw)? = entities.first?.1,
                  let center = position(c), let start = position(s), let end = position(e) else {
                return []
            }
            let radius = center.distance(to: start)
            let a0 = ccw ? (start - center).angle : (end - center).angle
            let a1 = ccw ? (end - center).angle : (start - center).angle
            let sweep = CAD.ccwSweep(from: a0, to: a1)
            let middle = SIMD2<Double>.polar(radius: 1, angle: a0 + sweep / 2)
            var out = [CAD.LiveDimension.round(center: center, radius: radius, diameter: false,
                                               toward: center + middle, context: context)]
            if sweep < Double.pi * 0.999 {
                out.append(CAD.LiveDimension(role: .sweep,
                                             kind: .angle,
                                             value: sweep,
                                             measurement: .angle(first: (center, start), second: (center, end)),
                                             label: center + middle * (radius * 0.5),
                                             context: context))
            }
            return out

        case "RECTANG":
            var corners: [SIMD2<Double>] = []
            for (_, curve) in entities {
                if case let .line(s, _) = curve, let p = position(s) {
                    corners.append(p)
                }
            }
            guard corners.count == 4 else {
                return []
            }
            var low = corners[0]
            var high = corners[0]
            for p in corners {
                low = pointwiseMin(low, p)
                high = pointwiseMax(high, p)
            }
            let bottomRight = SIMD2(high.x, low.y)
            return [
                CAD.LiveDimension(role: .width,
                                  kind: .horizontalDistance,
                                  value: high.x - low.x,
                                  measurement: .horizontal(low, bottomRight),
                                  label: SIMD2((low.x + high.x) / 2, low.y - context.offset),
                                  context: context),
                CAD.LiveDimension(role: .height,
                                  kind: .verticalDistance,
                                  value: high.y - low.y,
                                  measurement: .vertical(bottomRight, high),
                                  label: SIMD2(high.x + context.offset, (low.y + high.y) / 2),
                                  context: context)
            ]

        case "POLYGON":
            var corners: [SIMD2<Double>] = []
            for (_, curve) in entities {
                if case let .line(s, _) = curve, let p = position(s) {
                    corners.append(p)
                }
            }
            guard corners.count >= 3, case let .line(s, e)? = entities.first?.1,
                  let first = position(s), let second = position(e) else {
                return []
            }
            let center = corners.reduce(SIMD2<Double>(0, 0), +) / Double(corners.count)
            let to = hasWord(["C", "CIRCUMSCRIBED"]) ? (first + second) / 2 : first
            let radius = center.distance(to: to)
            guard let u = (to - center).normalized else {
                return []
            }
            return [CAD.LiveDimension(role: .radius,
                                      kind: .distance,
                                      value: radius,
                                      measurement: .aligned(center, to),
                                      label: (center + to) / 2 + u.perpendicular * context.offset,
                                      context: context)]

        case "SLOT":
            var centers: [SIMD2<Double>] = []
            var ends: (SIMD2<Double>, SIMD2<Double>)?
            for (_, curve) in entities {
                if case let .arc(c, s, e, _) = curve, let center = position(c) {
                    centers.append(center)
                    if ends == nil, let a = position(s), let b = position(e) {
                        ends = (a, b)
                    }
                }
            }
            guard centers.count == 2, let ends else {
                return []
            }
            var out: [CAD.LiveDimension] = []
            if let u = (centers[1] - centers[0]).normalized {
                out.append(CAD.LiveDimension(role: .length,
                                             kind: .distance,
                                             value: centers[0].distance(to: centers[1]),
                                             measurement: .aligned(centers[0], centers[1]),
                                             label: (centers[0] + centers[1]) / 2 - u.perpendicular * context.offset,
                                             context: context))
            }
            out.append(CAD.LiveDimension(role: .width,
                                         kind: .distance,
                                         value: ends.0.distance(to: ends.1),
                                         measurement: .aligned(ends.0, ends.1),
                                         label: (ends.0 + ends.1) / 2,
                                         context: context))
            return out

        default:
            return []
        }
    }
}
