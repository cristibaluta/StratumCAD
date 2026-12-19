//
//  Intersection.swift
//  StratumCAD
//
//  Created by Cristian Baluta on 19.12.2026.
//

import CADGeometry

extension CAD.Document {
    /// Where two entities of the model space meet (see `CAD.Primitive.intersections(with:tolerances:)`).
    /// Uses the tolerances of the document. Nil when an entity does not exist, has no drawable shape,
    /// or is a spline, which is not covered yet.
    public func intersections(between a: CAD.ID, and b: CAD.ID) -> CAD.IntersectionSet? {
        guard let first = modelSpace.entities[a],
              let second = modelSpace.entities[b],
              let shapeA = first.curve.primitive(position: { self.position(of: $0) }),
              let shapeB = second.curve.primitive(position: { self.position(of: $0) }) else {
            return nil
        }
        return shapeA.intersections(with: shapeB, tolerances: header.tolerances)
    }
}
