import CADGeometry

extension CAD {
    public struct Point: Sendable, Equatable {
        public var position: SIMD2<Double>
        public init(_ position: SIMD2<Double>) {
            self.position = position
        }
    }

    /// Something the library does not understand, kept so a round trip loses nothing.
    public struct RawRecord: Sendable, Equatable {
        public var type: String
        public var data: [String: JSONValue]
        public init(type: String, data: [String: JSONValue] = [:]) {
            self.type = type
            self.data = data
        }
    }

    public enum Curve: Sendable, Equatable {
        case point(ID)
        case line(start: ID, end: ID)
        case circle(center: ID, radius: Double)
        /// Radius is not stored: it is the distance from the center to the start point.
        case arc(center: ID, start: ID, end: ID, ccw: Bool)
        /// A smooth curve through its fit points, in order. Closed means the last point joins back to the
        /// first, which is not repeated. Needs two points (three when closed).
        case spline(fit: [ID], isClosed: Bool)
        /// A TEXT or MTEXT object (step 10.2), placed at its insertion point.
        case text(Text)
        // modeled now, drawn later: ellipse, hatch, insert
        case raw(RawRecord)

        /// IDs of the points this curve uses.
        public var pointIDs: [ID] {
            switch self {
            case .point(let p): return [p]
            case let .line(s, e): return [s, e]
            case let .circle(c, _): return [c]
            case let .arc(c, s, e, _): return [c, s, e]
            case let .spline(fit, _): return fit
            case .text(let t): return [t.position]
            case .raw: return []
            }
        }

        /// Checks that all points exist and the shape is valid:
        /// positive radius, arc ends equally far from the center, no zero-length lines.
        public func validate(position: (ID) -> SIMD2<Double>?, tolerances t: Tolerances) throws {
            switch self {
            case .point(let id):
                _ = try Self.need(id, "point", position)

            case let .line(s, e):
                guard s != e else {
                    throw ModelError(.invalidCurve, "line start and end are the same point #\(s)")
                }
                let a = try Self.need(s, "start", position), b = try Self.need(e, "end", position)
                guard !t.coincide(a, b) else {
                    throw ModelError(.invalidCurve, "line has zero length")
                }

            case let .circle(c, r):
                _ = try Self.need(c, "center", position)
                guard r.isFinite, r > 0 else {
                    throw ModelError(.invalidCurve, "circle radius must be positive, got \(r)")
                }

            case let .arc(c, s, e, _):
                guard s != e else {
                    throw ModelError(.invalidCurve, "arc start and end are the same point #\(s)")
                }
                let cp = try Self.need(c, "center", position)
                let sp = try Self.need(s, "start", position)
                let ep = try Self.need(e, "end", position)
                let rs = cp.distance(to: sp), re = cp.distance(to: ep)
                guard rs > t.join else {
                    throw ModelError(.invalidCurve, "arc radius is zero")
                }
                guard abs(rs - re) <= t.join else {
                    throw ModelError(.invalidCurve,
                                     "arc ends are not equally far from the center (\(rs) and \(re))")
                }
                guard !t.coincide(sp, ep) else {
                    throw ModelError(.invalidCurve, "arc start and end coincide; use a circle")
                }

            case let .spline(fit, isClosed):
                let kind = isClosed ? "closed spline" : "spline"
                let minimum = isClosed ? 3 : 2
                guard fit.count >= minimum else {
                    throw ModelError(.invalidCurve, "a \(kind) needs at least \(minimum) fit points, got \(fit.count)")
                }
                var positions: [SIMD2<Double>] = []
                for (index, id) in fit.enumerated() {
                    positions.append(try Self.need(id, "fit point \(index + 1)", position))
                }
                for i in 0..<(positions.count - 1) {
                    guard !t.coincide(positions[i], positions[i + 1]) else {
                        throw ModelError(.invalidCurve, "fit points \(i + 1) and \(i + 2) of the \(kind) coincide")
                    }
                }
                if isClosed {
                    guard !t.coincide(positions[positions.count - 1], positions[0]) else {
                        throw ModelError(.invalidCurve,
                                         "the last fit point is on the first, so the closed spline would have a zero-length piece")
                    }
                }

            case .text(let text):
                _ = try Self.need(text.position, "insertion", position)
                try text.validate()

            case .raw:
                break
            }
        }

        /// The curve as pure geometry, or nil when a point is missing or the curve is raw. Text is not a curve:
        /// it is nil here, and `Document.textLayout(of:)` gives its strokes and box.
        public func primitive(position: (ID) -> SIMD2<Double>?) -> Primitive? {
            switch self {
            case .point(let id):
                guard let p = position(id) else {
                    return nil
                }
                return Primitive.point(p)
            case let .line(s, e):
                guard let a = position(s), let b = position(e) else {
                    return nil
                }
                return Primitive.line(start: a, end: b)
            case let .circle(c, r):
                guard let p = position(c) else {
                    return nil
                }
                return Primitive.circle(center: p, radius: r)
            case let .arc(c, s, e, ccw):
                guard let cp = position(c), let sp = position(s), let ep = position(e) else {
                    return nil
                }
                let a0 = (sp - cp).angle, a1 = (ep - cp).angle
                let sweep = ccw ? CAD.ccwSweep(from: a0, to: a1) : -CAD.ccwSweep(from: a1, to: a0)
                return Primitive.arc(center: cp, radius: cp.distance(to: sp), startAngle: a0, sweep: sweep)
            case let .spline(fit, isClosed):
                var positions: [SIMD2<Double>] = []
                for id in fit {
                    guard let p = position(id) else {
                        return nil
                    }
                    positions.append(p)
                }
                return Primitive.spline(Spline(fitPoints: positions, isClosed: isClosed))
            case .text, .raw:
                return nil
            }
        }

        private static func need(_ id: ID,
                                 _ role: String,
                                 _ position: (ID) -> SIMD2<Double>?) throws -> SIMD2<Double> {
            guard let p = position(id) else {
                throw ModelError(.danglingReference, "\(role) point #\(id) does not exist")
            }
            return p
        }
    }

    public struct Entity: Sendable, Equatable {
        public var curve: Curve
        public var layer: ID
        public var color: Color
        public var linetype: ID?
        public var lineweight: Double?
        public var isVisible: Bool
        public var isConstruction: Bool
        public var xdata: [String: JSONValue]

        public init(curve: Curve,
                    layer: ID,
                    color: Color = .byLayer,
                    linetype: ID? = nil,
                    lineweight: Double? = nil,
                    isVisible: Bool = true,
                    isConstruction: Bool = false,
                    xdata: [String: JSONValue] = [:]) {
            self.curve = curve
            self.layer = layer
            self.color = color
            self.linetype = linetype
            self.lineweight = lineweight
            self.isVisible = isVisible
            self.isConstruction = isConstruction
            self.xdata = xdata
        }
    }
}
