import CADModel
import Foundation

/// A constraint that a drawing command proposes from the way its input was given (step 9.5): a snap to
/// the middle of a line, a typed size, a point typed at the origin, a line that is (nearly) horizontal or
/// vertical. The session adds the ones `InferenceOptions` allows, after the command and before the solver.
public struct InferredConstraint: Sendable, Equatable {
    /// What the constraint comes from; each kind can be switched off on its own.
    public enum Source: String, Sendable, CaseIterable {
        /// A point snapped to the middle of a line becomes a MIDPOINT constraint.
        case snap
        /// A typed length, radius or offset becomes a driving dimension; a parameter keeps the link.
        case dimension
        /// A new point typed at 0,0 is fixed there.
        case origin
        /// A line that is horizontal or vertical, or nearly so, is held that way; a rectangle keeps its sides.
        case alignment
    }

    public var source: Source
    public var constraint: CAD.Constraint
    /// For alignment: how far the line is from the axis now, in degrees. 0 when it was typed exactly.
    public var deviation: Double

    public init(_ source: Source, _ constraint: CAD.Constraint, deviation: Double = 0) {
        self.source = source
        self.constraint = constraint
        self.deviation = deviation
    }
}

/// A constraint that inference added to the document, with its ID.
public struct InferredItem: Sendable, Equatable {
    public var id: CAD.ID
    public var source: InferredConstraint.Source
    public var constraint: CAD.Constraint
}

/// Which inferred constraints the session adds (`INFER`, `CADSession.setInference(_:)`). Session state:
/// no revision and no undo step. Off by default until the modify commands keep constraints (step 9.6).
public struct InferenceOptions: Sendable, Equatable {
    public var isEnabled: Bool
    public var snaps: Bool
    public var dimensions: Bool
    public var origin: Bool
    public var alignment: Bool
    /// How far from horizontal or vertical (degrees) a line drawn with absolute points or snaps may be and
    /// still be held horizontal or vertical. Typed exact directions (`@100,0`, `@50<90`) always count.
    public var alignmentTolerance: Double

    public init(isEnabled: Bool = false,
                snaps: Bool = true,
                dimensions: Bool = true,
                origin: Bool = true,
                alignment: Bool = true,
                alignmentTolerance: Double = 1) {
        self.isEnabled = isEnabled
        self.snaps = snaps
        self.dimensions = dimensions
        self.origin = origin
        self.alignment = alignment
        self.alignmentTolerance = alignmentTolerance
    }

    public static let off = InferenceOptions()
    public static let on = InferenceOptions(isEnabled: true)

    /// The largest alignment tolerance `INFER TOLERANCE` takes, and how far commands look for candidates.
    public static let maximumTolerance: Double = 10

    public func allows(_ item: InferredConstraint) -> Bool {
        guard isEnabled else {
            return false
        }
        switch item.source {
        case .snap: return snaps
        case .dimension: return dimensions
        case .origin: return origin
        case .alignment: return alignment && item.deviation <= alignmentTolerance + 1e-9
        }
    }
}

/// A point as it was typed, for inference: the position, and whether it was a coordinate or a reference.
public struct TypedPoint: Sendable, Equatable {
    public var resolved: ResolvedPoint
    public var input: PointInput?
    public var reference: Reference?
    public var token: CommandToken
}

extension ArgumentCursor {
    /// Like `point(_:base:in:)`, and also says how the point was given.
    public mutating func typedPoint(_ what: String, base: SIMD2<Double>?, in doc: CAD.Document) throws -> TypedPoint {
        let next = peek()
        let resolved = try point(what, base: base, in: doc)
        var input: PointInput?
        var reference: Reference?
        switch next?.value {
        case .point(let p)?: input = p
        case .reference(let r)?: reference = r
        default: break
        }
        return TypedPoint(resolved: resolved, input: input, reference: reference, token: next!.token)
    }

    /// The text of the next argument when it is a name or an expression that uses only the drawing's own
    /// parameters (and constants), so a dimension made from it can follow them. Nil otherwise.
    public func linkedExpression() -> String? {
        guard let next = peek() else {
            return nil
        }
        switch next.value {
        case .word(let w): return Inference.linked(w, parameters)
        case .expression(let x): return Inference.linked(x, parameters)
        default: return nil
        }
    }
}

/// Builds the constraints a drawing command proposes. Commands call it with what they read and made.
struct Inference {
    private(set) var items: [InferredConstraint] = []
    let document: CAD.Document
    let parameters: CAD.GlobalParameters

    init(document: CAD.Document, parameters: CAD.GlobalParameters) {
        self.document = document
        self.parameters = parameters
    }

    /// `text` when it is not a plain number and every name in it is a parameter of the drawing or a
    /// constant, with at least one parameter.
    static func linked(_ text: String, _ parameters: CAD.GlobalParameters) -> String? {
        guard CommandParser.parseNumber(text) == nil,
              let names = try? CAD.ParameterExpression.names(in: text),
              names.contains(where: { parameters.isDocumentName($0) }),
              names.allSatisfy({ parameters.isDocumentName($0) || CAD.ParameterExpression.isConstant($0) }) else {
            return nil
        }
        return text
    }

    mutating func add(_ source: InferredConstraint.Source,
                      _ kind: CAD.Constraint.Kind,
                      _ refs: [CAD.ID],
                      deviation: Double = 0) {
        items.append(InferredConstraint(source, CAD.Constraint(kind, refs: refs), deviation: deviation))
    }

    /// A driving dimension with `value` (mm or radians), following `expression` when there is one.
    mutating func dimension(_ kind: CAD.Constraint.Kind,
                            _ refs: [CAD.ID],
                            value: Double,
                            expression: String?,
                            label: SIMD2<Double>) {
        var linked = expression
        if let x = linked, let q = try? parameters.evaluate(x) {
            let typed = kind == .angle ? q.value * Double.pi / 180 : q.value
            if kind != .horizontalDistance && kind != .verticalDistance && typed <= 0 {
                linked = nil
            }
        }
        let dimension = CAD.Constraint.Dimension(value: value, expression: linked, labelPosition: label)
        items.append(InferredConstraint(.dimension, CAD.Constraint(kind, refs: refs, dimension: dimension)))
    }

    /// A new point (one the command added) typed as absolute 0,0 is fixed there; a snapped point is
    /// joined to what it snapped to (the middle of a line).
    mutating func point(_ p: TypedPoint, pointID: CAD.ID) {
        if p.resolved.pointID == nil, case .absolute(let a)? = p.input, a == .zero {
            add(.origin, .fixed, [pointID])
        }
        if let r = p.reference, r.part == .mid, p.resolved.pointID == nil,
           case .line? = document.modelSpace.entities[r.id]?.curve {
            add(.snap, .midpoint, [pointID, r.id])
        }
    }

    /// A straight segment `line` from `a` to `b`. `typed` is how its end was given, measured from its start
    /// (nil for a closing segment): `@dx,dy` gives horizontal and vertical distances, and a zero part makes
    /// it vertical or horizontal; `@d<angle` gives its length, and a multiple of 90 degrees its direction;
    /// anything else is held horizontal or vertical only when it nearly is (the session's tolerance).
    mutating func segment(_ line: CAD.ID, from a: SIMD2<Double>, to b: SIMD2<Double>, typed: TypedPoint?) {
        let mid = (a + b) / 2
        switch typed?.input {
        case .relative(let d)?:
            let parts = Self.components(typed!.token.text, separator: ",")
            if d.x != 0 {
                dimension(.horizontalDistance, [line], value: d.x,
                          expression: parts.map { Self.linked($0.0, parameters) } ?? nil, label: mid)
            } else {
                add(.alignment, .vertical, [line])
            }
            if d.y != 0 {
                dimension(.verticalDistance, [line], value: d.y,
                          expression: parts.map { Self.linked($0.1, parameters) } ?? nil, label: mid)
            } else {
                add(.alignment, .horizontal, [line])
            }
        case .polar(let distance, let degrees, true)?:
            let parts = Self.components(typed!.token.text, separator: "<")
            let expression = distance > 0 ? (parts.map { Self.linked($0.0, parameters) } ?? nil) : nil
            dimension(.distance, [line], value: abs(distance), expression: expression, label: mid)
            var turn = degrees.truncatingRemainder(dividingBy: 180)
            if turn < 0 {
                turn += 180
            }
            if turn == 0 {
                add(.alignment, .horizontal, [line])
            } else if turn == 90 {
                add(.alignment, .vertical, [line])
            }
        default:
            alignment(line, from: a, to: b)
        }
    }

    /// Horizontal or vertical when the line is within `InferenceOptions.maximumTolerance` of it; the
    /// session keeps it only within its own tolerance.
    mutating func alignment(_ line: CAD.ID, from a: SIMD2<Double>, to b: SIMD2<Double>) {
        let d = b - a
        guard d.x != 0 || d.y != 0 else {
            return
        }
        let fromHorizontal = atan2Degrees(abs(d.y), abs(d.x))
        let fromVertical = 90 - fromHorizontal
        if fromHorizontal <= InferenceOptions.maximumTolerance {
            add(.alignment, .horizontal, [line], deviation: fromHorizontal)
        } else if fromVertical <= InferenceOptions.maximumTolerance {
            add(.alignment, .vertical, [line], deviation: fromVertical)
        }
    }

    /// `@a,b` or `@a<b` split into its two texts.
    static func components(_ text: String, separator: Character) -> (String, String)? {
        var body = Substring(text)
        if body.hasPrefix("@") {
            body = body.dropFirst()
        }
        let parts = body.split(separator: separator, omittingEmptySubsequences: false)
        guard parts.count == 2 else {
            return nil
        }
        return (String(parts[0]), String(parts[1]))
    }

    private func atan2Degrees(_ y: Double, _ x: Double) -> Double {
        atan2(y, x) * 180 / Double.pi
    }
}
