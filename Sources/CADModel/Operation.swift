import CADGeometry

extension CAD {
    /// Names one object in the document, for change sets.
    public enum ObjectRef: Sendable, Hashable {
        case point(ID)
        case entity(ID)
        case path(ID)
        case constraint(ID)
        case layer(ID)
        case linetype(ID)
        case textStyle(ID)
        /// Parameter name, lowercased.
        case parameter(String)
        case header
        case extensionDictionary(String)
    }

    /// What a transaction (or undo) changed. Subscribers use it to rebuild only what is affected.
    public struct ChangeSet: Sendable, Equatable {
        public private(set) var added: Set<ObjectRef> = []
        public private(set) var modified: Set<ObjectRef> = []
        public private(set) var removed: Set<ObjectRef> = []
        /// True when the whole document was replaced (a file was loaded).
        public var isFullReload = false

        public init() {}

        public var isEmpty: Bool {
            !isFullReload && added.isEmpty && modified.isEmpty && removed.isEmpty
        }

        /// Net effect rules: add then remove cancels out; add then modify stays an add;
        /// remove then add (undo/redo of a removal) is a modification.
        mutating func recordAdded(_ r: ObjectRef) {
            if removed.remove(r) != nil {
                modified.insert(r)
            } else {
                added.insert(r)
            }
        }

        mutating func recordModified(_ r: ObjectRef) {
            if added.contains(r) || removed.contains(r) {
                return
            }
            modified.insert(r)
        }

        mutating func recordRemoved(_ r: ObjectRef) {
            if added.remove(r) != nil {
                return
            }
            modified.remove(r)
            removed.insert(r)
        }

        /// Entities that were added or modified (their drawing must be rebuilt).
        public var changedEntityIDs: Set<ID> {
            var out = Set<ID>()
            for r in added.union(modified) {
                if case let .entity(id) = r {
                    out.insert(id)
                }
            }
            return out
        }

        public var removedEntityIDs: Set<ID> {
            var out = Set<ID>()
            for r in removed {
                if case let .entity(id) = r {
                    out.insert(id)
                }
            }
            return out
        }
    }

    /// A low-level, reversible edit. Applying one yields its inverse (see `Document.apply`).
    ///
    /// Operations check only what cannot wait (unknown or duplicate IDs, layer 0, names). Rules that span
    /// several objects, such as dangling references or arc validity, are checked once when the whole
    /// transaction is committed, so a command can move several points step by step.
    public enum Operation: Sendable, Equatable {
        case addPoint(id: ID, Point)
        case removePoint(id: ID)
        case movePoint(id: ID, to: SIMD2<Double>)

        case addEntity(id: ID, Entity)
        case removeEntity(id: ID)
        /// Replaces all properties of an entity (curve, layer, colour, ...).
        case setEntity(id: ID, Entity)

        case addPath(id: ID, Path)
        case removePath(id: ID)
        case setPath(id: ID, Path)

        case addConstraint(id: ID, Constraint)
        case removeConstraint(id: ID)
        case setConstraint(id: ID, Constraint)

        case addLayer(id: ID, Layer)
        case removeLayer(id: ID)
        case setLayer(id: ID, Layer)

        case addLinetype(id: ID, Linetype)
        case removeLinetype(id: ID)

        case addTextStyle(id: ID, TextStyle)
        case removeTextStyle(id: ID)
        case setTextStyle(id: ID, TextStyle)

        /// `at` is the position in the parameter list; nil appends.
        case addParameter(Parameter, at: Int?)
        case removeParameter(name: String)
        case setParameter(Parameter)

        case setHeader(Header)
        /// A nil value removes the dictionary.
        case setExtension(name: String, value: [String: JSONValue]?)
    }
}
