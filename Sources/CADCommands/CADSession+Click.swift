//
//  CADSession+Click.swift
//  StratumCAD
//
//  The click queries of the single API (step 6.5). They read a snapshot and never change the document.
//
//  ```swift
//  let start = await session.commandPoint(at: clickA, pixelSize: 0.2)     // "#4.end"
//  await session.execute("LINE \(start) @30<45")                          // shares the point
//  if let object = await session.objectReference(at: clickB, pixelSize: 0.2) {
//      await session.execute("ERASE \(object.text)")
//  }
//  ```
//

import CADModel

extension CADSession {
    /// The best snap within `aperture` screen pixels of `point`, as command text, or nil when nothing is in
    /// reach. See `CAD.Snapshot.pointReference`.
    public func pointReference(at point: SIMD2<Double>,
                               aperture: Double = CAD.defaultSnapAperture,
                               pixelSize: Double = 1,
                               from origin: SIMD2<Double>? = nil,
                               kinds: Set<CAD.SnapKind> = Set(CAD.SnapKind.allCases)) async -> CAD.ClickReference? {
        await snapshot().pointReference(at: point, aperture: aperture, pixelSize: pixelSize, from: origin, kinds: kinds)
    }

    /// The nearest object within `aperture` screen pixels of `point`, as `#12`, or nil. See
    /// `CAD.Snapshot.objectReference`.
    public func objectReference(at point: SIMD2<Double>,
                                aperture: Double = CAD.defaultPickAperture,
                                pixelSize: Double = 1) async -> CAD.ClickReference? {
        await snapshot().objectReference(at: point, aperture: aperture, pixelSize: pixelSize)
    }

    /// The text of a click that is a point argument: a snap reference, the coordinates of a snap that names
    /// nothing, or the coordinates of the click itself.
    public func commandPoint(at point: SIMD2<Double>,
                             aperture: Double = CAD.defaultSnapAperture,
                             pixelSize: Double = 1,
                             from origin: SIMD2<Double>? = nil,
                             kinds: Set<CAD.SnapKind> = Set(CAD.SnapKind.allCases)) async -> String {
        await snapshot().commandPoint(at: point, aperture: aperture, pixelSize: pixelSize, from: origin, kinds: kinds)
    }

    /// Where a reference such as `#12.end` is now, and the model point it names. Throws a `CommandError` for
    /// text that is not a reference, or a reference to something that does not exist or has no such point.
    public func resolve(_ reference: String) async throws -> ResolvedPoint {
        guard let parsed = Reference(text: reference) else {
            throw CommandError("\"\(reference)\" is not a reference such as #12 or #12.end")
        }
        return try await snapshot().resolve(parsed)
    }
}
