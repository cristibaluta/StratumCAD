import CADGeometry

extension CAD {
    /// A handle: unique per document, never reused. `0` is never allocated and means "no object".
    public typealias ID = UInt64
}
