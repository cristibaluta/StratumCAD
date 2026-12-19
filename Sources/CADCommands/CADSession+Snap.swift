//
//  CADSession+Snap.swift
//  StratumCAD
//
//  The snap query of the single API (step 6.4). It reads a snapshot and never changes the document.
//

import CADModel

extension CADSession {
    /// The best snap within `aperture` screen pixels of `point`, or nil. `pixelSize` is the model units per
    /// pixel of the app's view, `from` the point being drawn from (for tangent and perpendicular) and `kinds`
    /// the running snaps that are on. A result's `reference` (`#12.end`) can go straight into command text.
    public func snap(at point: SIMD2<Double>,
                     aperture: Double = CAD.defaultSnapAperture,
                     pixelSize: Double = 1,
                     from origin: SIMD2<Double>? = nil,
                     kinds: Set<CAD.SnapKind> = Set(CAD.SnapKind.allCases)) async -> CAD.SnapResult? {
        await snapshot().snap(at: point, aperture: aperture, pixelSize: pixelSize, from: origin, kinds: kinds)
    }

    /// All snaps within `aperture` screen pixels of `point`, best first.
    public func snapCandidates(at point: SIMD2<Double>,
                               aperture: Double = CAD.defaultSnapAperture,
                               pixelSize: Double = 1,
                               from origin: SIMD2<Double>? = nil,
                               kinds: Set<CAD.SnapKind> = Set(CAD.SnapKind.allCases)) async -> [CAD.SnapResult] {
        await snapshot().snapCandidates(at: point, aperture: aperture, pixelSize: pixelSize, from: origin, kinds: kinds)
    }
}
