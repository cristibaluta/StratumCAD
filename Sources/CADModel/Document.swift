import CADGeometry

extension CAD {
    /// The one model space of version 1.
    public struct ModelSpace: Sendable, Equatable {
        public internal(set) var points: [ID: Point] = [:]
        public internal(set) var entities: [ID: Entity] = [:]
        public internal(set) var paths: [ID: Path] = [:]
        public internal(set) var constraints: [ID: Constraint] = [:]
        public init() {}
    }

    /// header, tables, parameters, model space and extension dictionaries.
    ///
    /// Phase 1 is data only: the `add...` functions below validate everything before changing anything,
    /// so a failed call leaves the document unchanged. In phase 2 they move behind the document actor
    /// and the public write access goes away (spec: "No other way to write").
    public struct Document: Sendable, Equatable {
        public internal(set) var header: Header
        public internal(set) var tables: Tables
        public internal(set) var parameters: ParameterTable
        public internal(set) var modelSpace: ModelSpace
        /// Named dictionaries for app data (like DWG named objects).
        public internal(set) var extensions: [String: [String: JSONValue]]
        public internal(set) var ids: IDAllocator

        public init(units: LengthUnit = .millimetre, tolerances: Tolerances = .standard) {
            var ids = IDAllocator()
            let layerZero = ids.allocate()
            self.header = Header(units: units, tolerances: tolerances)
            self.tables = Tables(layerZeroID: layerZero)
            self.parameters = ParameterTable()
            self.modelSpace = ModelSpace()
            self.extensions = [:]
            self.ids = ids
        }

        public func position(of point: ID) -> SIMD2<Double>? { modelSpace.points[point]?.position }

        // MARK: Tables

        @discardableResult
        public mutating func addLayer(_ layer: Layer) throws -> ID {
            let id = ids.nextID
            try tables.addLayer(id: id, layer)
            _ = ids.allocate()
            return id
        }

        @discardableResult
        public mutating func addLinetype(_ linetype: Linetype) throws -> ID {
            let id = ids.nextID
            try tables.addLinetype(id: id, linetype)
            _ = ids.allocate()
            return id
        }

        /// Layer `0` and layers that entities still use cannot be removed.
        public mutating func removeLayer(_ id: ID) throws {
            guard id != tables.layerZeroID else {
                throw ModelError(.cannotRemoveLayerZero, "layer 0 cannot be removed", object: id)
            }
            if let user = modelSpace.entities.keys.sorted().first(where: { modelSpace.entities[$0]!.layer == id }) {
                throw ModelError(.layerInUse, "layer #\(id) is used by entity #\(user)", object: id)
            }
            try tables.removeLayer(id: id)
        }

        // MARK: Parameters

        public mutating func addParameter(_ p: Parameter) throws {
            try parameters.add(p)
        }

        // MARK: Model space

        @discardableResult
        public mutating func addPoint(_ position: SIMD2<Double>) -> ID {
            let id = ids.allocate()
            modelSpace.points[id] = Point(position)
            return id
        }

        @discardableResult
        public mutating func addEntity(_ entity: Entity) throws -> ID {
            try checkEntity(entity, id: nil)
            let id = ids.allocate()
            modelSpace.entities[id] = entity
            return id
        }

        /// Adds a curve on layer `0` (or the given layer) with default properties.
        @discardableResult
        public mutating func addEntity(_ curve: Curve, layer: ID? = nil) throws -> ID {
            try addEntity(Entity(curve: curve, layer: layer ?? tables.layerZeroID))
        }

        @discardableResult
        public mutating func addPath(segments: [ID], isClosed: Bool) throws -> ID {
            let path = Path(segments: segments, isClosed: isClosed)
            try checkPath(path, id: nil)
            let id = ids.allocate()
            modelSpace.paths[id] = path
            return id
        }

        @discardableResult
        public mutating func addConstraint(_ constraint: Constraint) throws -> ID {
            try checkConstraint(constraint, id: nil)
            let id = ids.allocate()
            modelSpace.constraints[id] = constraint
            return id
        }

        // MARK: Validation

        /// Checks the whole document and returns every problem found, each naming its object.
        /// An empty list means the document is valid.
        public func validate() -> [ModelError] {
            var issues: [ModelError] = []

            // IDs: unique across all kinds of object, and below the next-free counter.
            var seen: [ID: String] = [:]
            func register(_ id: ID, _ kind: String) {
                if id == 0 || id >= ids.nextID {
                    issues.append(ModelError(.invalidID, "\(kind) has an ID that was never issued (next ID is \(ids.nextID))", object: id))
                }
                if let other = seen[id] {
                    issues.append(ModelError(.duplicateID, "\(kind) uses the same ID as a \(other)", object: id))
                }
                seen[id] = kind
            }
            tables.layers.keys.sorted().forEach { register($0, "layer") }
            tables.linetypes.keys.sorted().forEach { register($0, "linetype") }
            modelSpace.points.keys.sorted().forEach { register($0, "point") }
            modelSpace.entities.keys.sorted().forEach { register($0, "entity") }
            modelSpace.paths.keys.sorted().forEach { register($0, "path") }
            modelSpace.constraints.keys.sorted().forEach { register($0, "constraint") }

            // Tables
            if tables.layers[tables.layerZeroID]?.name != "0" {
                issues.append(ModelError(.missingLayerZero, "layer 0 is missing", object: tables.layerZeroID))
            }
            for id in tables.layers.keys.sorted() {
                do { try tables.checkLayerProperties(tables.layers[id]!) }
                catch var e as ModelError { e.object = id; issues.append(e) }
                catch {}
            }

            // Model space
            for id in modelSpace.entities.keys.sorted() {
                do { try checkEntity(modelSpace.entities[id]!, id: id) }
                catch let e as ModelError { issues.append(e) }
                catch {}
            }
            var pathOf: [ID: ID] = [:]
            for id in modelSpace.paths.keys.sorted() {
                let path = modelSpace.paths[id]!
                for s in path.segments {
                    if let other = pathOf[s], other != id {
                        issues.append(ModelError(.invalidPath, "segment #\(s) is also in path #\(other)", object: id))
                    }
                    pathOf[s] = id
                }
                do { try checkPath(path, id: id, checkOwnership: false) }
                catch let e as ModelError { issues.append(e) }
                catch {}
            }
            for id in modelSpace.constraints.keys.sorted() {
                do { try checkConstraint(modelSpace.constraints[id]!, id: id) }
                catch let e as ModelError { issues.append(e) }
                catch {}
            }
            return issues
        }

        /// Throws the first problem `validate()` finds.
        public func checkValid() throws {
            if let first = validate().first { throw first }
        }

        // MARK: Checks shared by `add...` and `validate`

        func checkEntity(_ e: Entity, id: ID?) throws {
            do {
                guard tables.layers[e.layer] != nil else {
                    throw ModelError(.unknownLayer, "layer #\(e.layer) does not exist")
                }
                if let lt = e.linetype, tables.linetypes[lt] == nil {
                    throw ModelError(.unknownLinetype, "linetype #\(lt) does not exist")
                }
                try e.color.validate()
                if let w = e.lineweight, !(w.isFinite && w >= 0) {
                    throw ModelError(.invalidValue, "lineweight \(w) must be zero or positive")
                }
                try e.curve.validate(position: { self.modelSpace.points[$0]?.position },
                                     tolerances: header.tolerances)
            } catch var err as ModelError {
                err.object = id
                throw err
            }
        }

        func segmentEndpoints(_ id: ID) -> (start: ID, end: ID)? {
            guard let e = modelSpace.entities[id] else { return nil }
            switch e.curve {
            case let .line(s, en): return (s, en)
            case let .arc(_, s, en, _): return (s, en)
            default: return nil
            }
        }

        func checkPath(_ path: Path, id: ID?, checkOwnership: Bool = true) throws {
            do {
                for s in path.segments where modelSpace.entities[s] == nil {
                    throw ModelError(.danglingReference, "segment #\(s) does not exist")
                }
                if checkOwnership {
                    for (pid, other) in modelSpace.paths {
                        if let s = path.segments.first(where: { other.segments.contains($0) }) {
                            throw ModelError(.invalidPath, "segment #\(s) is already in path #\(pid)")
                        }
                    }
                }
                _ = try path.traverse(endpoints: { self.segmentEndpoints($0) })
            } catch var err as ModelError {
                err.object = id
                throw err
            }
        }

        func checkConstraint(_ c: Constraint, id: ID?) throws {
            do {
                try c.validateShape()
                for r in c.refs where modelSpace.points[r] == nil && modelSpace.entities[r] == nil
                    && modelSpace.paths[r] == nil {
                    throw ModelError(.danglingReference, "\(c.kind.rawValue) refers to #\(r), which does not exist")
                }
            } catch var err as ModelError {
                err.object = id
                throw err
            }
        }
    }
}
