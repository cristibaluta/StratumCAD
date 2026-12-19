//
//  CADSession+Pick.swift
//  StratumCAD
//
//  The picking query of the single API (step 6.2). It reads a snapshot and never changes the document.
//

import CADModel

extension CADSession {
    /// The object nearest to `point` within `aperture` screen pixels, or nil. `pixelSize` is the model
    /// units per pixel of the app's view. The result's `reference` (`#12`) can go straight into command text.
    public func pick(at point: SIMD2<Double>,
                     aperture: Double = CAD.defaultPickAperture,
                     pixelSize: Double = 1) async -> CAD.PickHit? {
        await snapshot().pick(at: point, aperture: aperture, pixelSize: pixelSize)
    }

    /// All objects within `aperture` screen pixels of `point`, nearest first.
    public func pickCandidates(at point: SIMD2<Double>,
                               aperture: Double = CAD.defaultPickAperture,
                               pixelSize: Double = 1) async -> [CAD.PickHit] {
        await snapshot().pickCandidates(at: point, aperture: aperture, pixelSize: pixelSize)
    }
}
