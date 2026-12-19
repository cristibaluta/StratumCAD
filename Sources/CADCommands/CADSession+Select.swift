//
//  CADSession+Select.swift
//  StratumCAD
//
//  The selection queries of the single API (step 6.3). They read a snapshot and never change the document.
//

import CADModel

extension CADSession {
    /// The objects chosen by a rectangle with the given corners, in ascending ID order.
    public func select(window corner: SIMD2<Double>,
                       _ opposite: SIMD2<Double>,
                       mode: CAD.BoxSelectionMode) async -> [CAD.ID] {
        await snapshot().select(window: corner, opposite, mode: mode)
    }

    /// A rectangle dragged from `start` to `end`: left to right is a window, right to left is crossing.
    public func select(dragFrom start: SIMD2<Double>, to end: SIMD2<Double>) async -> [CAD.ID] {
        await snapshot().select(dragFrom: start, to: end)
    }
}
