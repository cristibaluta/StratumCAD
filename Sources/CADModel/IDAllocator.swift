import CADGeometry

/// Hands out document IDs. IDs are never reused, even after the object is removed:
/// the counter only moves forward. It is a plain value, so copying a document copies the counter,
/// and it is saved as `modelSpace.nextID`.
public struct IDAllocator: Sendable, Equatable, Codable {
    public static let firstID: CAD.ID = 1

    /// The next ID that `allocate()` will return.
    public private(set) var nextID: CAD.ID

    public init() {
        nextID = Self.firstID
    }

    /// Restores a saved counter. Returns nil for 0, which is not a valid next ID.
    public init?(nextID: CAD.ID) {
        guard nextID >= Self.firstID else {
            return nil
        }
        self.nextID = nextID
    }

    public mutating func allocate() -> CAD.ID {
        precondition(nextID < CAD.ID.max, "ID space exhausted")
        defer {
            nextID += 1
        }
        return nextID
    }

    /// Marks an ID that came from outside (a loaded file, an import) as used,
    /// so it can never be handed out again.
    public mutating func reserve(_ id: CAD.ID) {
        guard id >= Self.firstID, id < CAD.ID.max else {
            return
        }
        if id >= nextID {
            nextID = id + 1
        }
    }

    /// True when `id` has been handed out (or reserved) at some point. Says nothing about whether it still exists.
    public func hasIssued(_ id: CAD.ID) -> Bool {
        id >= Self.firstID && id < nextID
    }

    // MARK: Codable (validates on load)

    private enum CodingKeys: String, CodingKey { case nextID }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let value = try c.decode(CAD.ID.self, forKey: .nextID)
        guard let a = IDAllocator(nextID: value) else {
            throw DecodingError.dataCorruptedError(
                forKey: .nextID, in: c, debugDescription: "nextID must be at least 1")
        }
        self = a
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(nextID, forKey: .nextID)
    }
}
