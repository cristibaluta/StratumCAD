import CADGeometry

extension CAD.Document {
    func isIDUsed(_ id: CAD.ID) -> Bool {
        tables.layers[id] != nil || tables.linetypes[id] != nil || tables.textStyles[id] != nil
            || modelSpace.points[id] != nil || modelSpace.entities[id] != nil
            || modelSpace.paths[id] != nil || modelSpace.constraints[id] != nil
            || unknown.rawRecords["constraints/\(id)"] != nil
    }

    private func requireFree(_ id: CAD.ID) throws {
        guard id != 0 else {
            throw CAD.ModelError(.invalidID, "ID 0 is not valid")
        }
        guard !isIDUsed(id) else {
            throw CAD.ModelError(.duplicateID, "ID #\(id) is already in use", object: id)
        }
    }

    private func missing(_ kind: String, _ id: CAD.ID) -> CAD.ModelError {
        CAD.ModelError(.danglingReference, "\(kind) #\(id) does not exist", object: id)
    }

    private func parameterIndex(_ name: String) -> Int? {
        let key = name.lowercased()
        return parameters.all.firstIndex { $0.name.lowercased() == key }
    }

    /// Applies one operation, records what changed, and returns the operation that undoes it.
    /// Throws before changing anything when the operation cannot be applied.
    /// Adding an object reserves its ID, and the ID counter never moves back, so IDs are not reused
    /// even after an undo. Because of that, "restores the document exactly" means everything except the counter.
    mutating func apply(_ op: CAD.Operation, changes: inout CAD.ChangeSet) throws -> CAD.Operation {
        switch op {

        // MARK: points
        case let .addPoint(id, p):
            try requireFree(id)
            modelSpace.points[id] = p
            ids.reserve(id)
            changes.recordAdded(.point(id))
            return .removePoint(id: id)
        case let .removePoint(id):
            guard let old = modelSpace.points[id] else {
                throw missing("point", id)
            }
            modelSpace.points[id] = nil
            changes.recordRemoved(.point(id))
            return .addPoint(id: id, old)
        case let .movePoint(id, position):
            guard let old = modelSpace.points[id] else {
                throw missing("point", id)
            }
            guard position.x.isFinite, position.y.isFinite else {
                throw CAD.ModelError(.invalidValue, "point position must be finite", object: id)
            }
            modelSpace.points[id] = CAD.Point(position)
            changes.recordModified(.point(id))
            return .movePoint(id: id, to: old.position)

        // MARK: entities
        case let .addEntity(id, e):
            try requireFree(id)
            modelSpace.entities[id] = e
            ids.reserve(id)
            changes.recordAdded(.entity(id))
            return .removeEntity(id: id)
        case let .removeEntity(id):
            guard let old = modelSpace.entities[id] else {
                throw missing("entity", id)
            }
            modelSpace.entities[id] = nil
            changes.recordRemoved(.entity(id))
            return .addEntity(id: id, old)
        case let .setEntity(id, e):
            guard let old = modelSpace.entities[id] else {
                throw missing("entity", id)
            }
            modelSpace.entities[id] = e
            changes.recordModified(.entity(id))
            return .setEntity(id: id, old)

        // MARK: paths
        case let .addPath(id, p):
            try requireFree(id)
            modelSpace.paths[id] = p
            ids.reserve(id)
            changes.recordAdded(.path(id))
            return .removePath(id: id)
        case let .removePath(id):
            guard let old = modelSpace.paths[id] else {
                throw missing("path", id)
            }
            modelSpace.paths[id] = nil
            changes.recordRemoved(.path(id))
            return .addPath(id: id, old)
        case let .setPath(id, p):
            guard let old = modelSpace.paths[id] else {
                throw missing("path", id)
            }
            modelSpace.paths[id] = p
            changes.recordModified(.path(id))
            return .setPath(id: id, old)

        // MARK: constraints
        case let .addConstraint(id, c):
            try requireFree(id)
            modelSpace.constraints[id] = c
            ids.reserve(id)
            changes.recordAdded(.constraint(id))
            return .removeConstraint(id: id)
        case let .removeConstraint(id):
            guard let old = modelSpace.constraints[id] else {
                throw missing("constraint", id)
            }
            modelSpace.constraints[id] = nil
            changes.recordRemoved(.constraint(id))
            return .addConstraint(id: id, old)
        case let .setConstraint(id, c):
            guard let old = modelSpace.constraints[id] else {
                throw missing("constraint", id)
            }
            modelSpace.constraints[id] = c
            changes.recordModified(.constraint(id))
            return .setConstraint(id: id, old)

        // MARK: layers and linetypes
        case let .addLayer(id, layer):
            try requireFree(id)
            try tables.addLayer(id: id, layer)
            ids.reserve(id)
            changes.recordAdded(.layer(id))
            return .removeLayer(id: id)
        case let .removeLayer(id):
            guard let old = tables.layers[id] else {
                throw CAD.ModelError(.unknownLayer, "layer #\(id) does not exist", object: id)
            }
            try tables.removeLayer(id: id)
            changes.recordRemoved(.layer(id))
            return .addLayer(id: id, old)
        case let .setLayer(id, layer):
            guard let old = tables.layers[id] else {
                throw CAD.ModelError(.unknownLayer, "layer #\(id) does not exist", object: id)
            }
            try tables.setLayer(id: id, layer)
            changes.recordModified(.layer(id))
            return .setLayer(id: id, old)
        case let .addLinetype(id, lt):
            try requireFree(id)
            try tables.addLinetype(id: id, lt)
            ids.reserve(id)
            changes.recordAdded(.linetype(id))
            return .removeLinetype(id: id)
        case let .removeLinetype(id):
            guard let old = tables.linetypes[id] else {
                throw CAD.ModelError(.unknownLinetype, "linetype #\(id) does not exist", object: id)
            }
            try tables.removeLinetype(id: id)
            changes.recordRemoved(.linetype(id))
            return .addLinetype(id: id, old)

        // MARK: text styles
        case let .addTextStyle(id, style):
            try requireFree(id)
            try tables.addTextStyle(id: id, style)
            ids.reserve(id)
            changes.recordAdded(.textStyle(id))
            return .removeTextStyle(id: id)
        case let .removeTextStyle(id):
            guard let old = tables.textStyles[id] else {
                throw missing("text style", id)
            }
            try tables.removeTextStyle(id: id)
            changes.recordRemoved(.textStyle(id))
            return .addTextStyle(id: id, old)
        case let .setTextStyle(id, style):
            guard let old = tables.textStyles[id] else {
                throw missing("text style", id)
            }
            try tables.setTextStyle(id: id, style)
            changes.recordModified(.textStyle(id))
            return .setTextStyle(id: id, old)

        // MARK: parameters
        case let .addParameter(p, at):
            try parameters.add(p)                       // validates, then appends
            if let at {
                let item = parameters.all.removeLast()
                parameters.all.insert(item, at: Swift.min(Swift.max(at, 0), parameters.all.count))
            }
            changes.recordAdded(.parameter(p.name.lowercased()))
            return .removeParameter(name: p.name)
        case let .removeParameter(name):
            guard let i = parameterIndex(name) else {
                throw CAD.ModelError(.danglingReference, "parameter \"\(name)\" does not exist")
            }
            let old = parameters.all.remove(at: i)
            changes.recordRemoved(.parameter(old.name.lowercased()))
            return .addParameter(old, at: i)
        case let .setParameter(p):
            guard let i = parameterIndex(p.name) else {
                throw CAD.ModelError(.danglingReference, "parameter \"\(p.name)\" does not exist")
            }
            guard !p.expression.allSatisfy({ $0.isWhitespace }) else {
                throw CAD.ModelError(.invalidValue, "parameter \"\(p.name)\" has an empty expression")
            }
            let old = parameters.all[i]
            parameters.all[i] = p
            changes.recordModified(.parameter(p.name.lowercased()))
            return .setParameter(old)

        // MARK: header and extensions
        case let .setHeader(h):
            let old = header
            header = h
            changes.recordModified(.header)
            return .setHeader(old)
        case let .setExtension(name, value):
            let old = extensions[name]
            extensions[name] = value
            switch (old, value) {
            case (nil, nil): break
            case (nil, _): changes.recordAdded(.extensionDictionary(name))
            case (_, nil): changes.recordRemoved(.extensionDictionary(name))
            default: changes.recordModified(.extensionDictionary(name))
            }
            return .setExtension(name: name, value: old)
        }
    }
}
