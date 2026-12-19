//
//  ClickReference.swift
//  StratumCAD
//
//  Step 6.5: the queries an app uses to turn a click into command text. A click on an object becomes `#12`
//  (pick), a click near a snap becomes `#12.end`, `#12.mid` or `#12.center` (snap), and a snap that has no
//  name (intersection, tangent, perpendicular, nearest) or a click on empty space becomes coordinates. The
//  text goes straight into a command, which shares the existing point instead of copying it.
//

import CADModel

extension CAD {
    /// What a click means in command text.
    public struct ClickReference: Sendable, Equatable {
        public enum Source: Sendable, Equatable {
            /// A snap of this kind (`pointReference`).
            case snap(SnapKind)
            /// A picked object (`objectReference`).
            case object
        }

        /// The click as command text: `#12.end`, `#12.mid`, `#12.center`, `#12`, or `x,y` for a snap that
        /// names nothing in the model.
        public var text: String
        /// Where it is, in model units.
        public var point: SIMD2<Double>
        /// The object the click is on. For an intersection, the one with the lower ID.
        public var entity: ID?
        /// For an intersection, the other object.
        public var otherEntity: ID?
        /// The existing point of the model that the click is on, if there is one.
        public var pointID: ID?
        public var source: Source

        /// True when `text` names something in the model (`#12...`), so a command shares it instead of
        /// copying a position.
        public var isReference: Bool {
            text.hasPrefix("#")
        }
    }
}

enum CommandText {
    /// `12.5,-3`: up to four decimals, a point as the separator. Four decimals are within 0.00005 mm,
    /// far inside the join tolerance.
    static func point(_ p: SIMD2<Double>) -> String {
        "\(NumberText.format(p.x)),\(NumberText.format(p.y))"
    }
}

extension CAD.SnapResult {
    /// The snap as it is written in command text: its `reference` when it has one, else its coordinates.
    public var commandText: String {
        reference ?? CommandText.point(point)
    }
}

extension CAD.PickHit {
    /// The picked object as it is written in command text (`#12`).
    public var commandText: String {
        reference
    }
}

extension CAD.Snapshot {
    /// A click on a point: the best snap within `aperture` screen pixels, as command text. Nil when there is
    /// no snap in reach, so the app sends the coordinates of the click itself (or use `commandPoint`).
    /// The arguments are those of `snap(at:aperture:pixelSize:from:kinds:)`.
    public func pointReference(at point: SIMD2<Double>,
                               aperture: Double = CAD.defaultSnapAperture,
                               pixelSize: Double = 1,
                               from origin: SIMD2<Double>? = nil,
                               kinds: Set<CAD.SnapKind> = Set(CAD.SnapKind.allCases)) -> CAD.ClickReference? {
        guard let found = snap(at: point, aperture: aperture, pixelSize: pixelSize, from: origin, kinds: kinds) else {
            return nil
        }
        return CAD.ClickReference(text: found.commandText,
                                  point: found.point,
                                  entity: found.entity,
                                  otherEntity: found.otherEntity,
                                  pointID: found.pointID,
                                  source: .snap(found.kind))
    }

    /// A click on an object: the nearest object within `aperture` screen pixels, as `#12`. Nil when nothing
    /// is in reach. The arguments are those of `pick(at:aperture:pixelSize:)`.
    public func objectReference(at point: SIMD2<Double>,
                                aperture: Double = CAD.defaultPickAperture,
                                pixelSize: Double = 1) -> CAD.ClickReference? {
        guard let hit = pick(at: point, aperture: aperture, pixelSize: pixelSize) else {
            return nil
        }
        return CAD.ClickReference(text: hit.commandText,
                                  point: hit.point,
                                  entity: hit.entity,
                                  otherEntity: nil,
                                  pointID: nil,
                                  source: .object)
    }

    /// The text of a click that is a point argument, always: a snap reference (`#12.end`), the coordinates of
    /// a snap that names nothing, or the coordinates of the click when nothing is in reach.
    public func commandPoint(at point: SIMD2<Double>,
                             aperture: Double = CAD.defaultSnapAperture,
                             pixelSize: Double = 1,
                             from origin: SIMD2<Double>? = nil,
                             kinds: Set<CAD.SnapKind> = Set(CAD.SnapKind.allCases)) -> String {
        pointReference(at: point, aperture: aperture, pixelSize: pixelSize, from: origin, kinds: kinds)?.text
            ?? CommandText.point(point)
    }

    /// Where a reference is, and the model point it names (if it names one).
    public func resolve(_ reference: Reference) throws -> ResolvedPoint {
        try ReferenceResolver.point(reference, in: document, token: nil)
    }
}
