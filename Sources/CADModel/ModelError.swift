extension CAD {
    /// Every rejection from the model: what went wrong, and which object it concerns.
    public struct ModelError: Error, Equatable, Sendable, CustomStringConvertible {
        public enum Code: String, Sendable {
            case invalidName, duplicateName
            case unknownLayer, unknownLinetype, layerInUse, cannotRemoveLayerZero, missingLayerZero
            case danglingReference
            case invalidCurve, invalidPath, invalidConstraint, invalidValue
            case invalidID, duplicateID
            case invalidExpression, parameterCycle, parameterInUse
        }

        public var code: Code
        public var message: String
        /// The object the problem is about, when there is one.
        public var object: CAD.ID?

        public init(_ code: Code, _ message: String, object: CAD.ID? = nil) {
            self.code = code
            self.message = message
            self.object = object
        }

        public var description: String {
            if let object {
                return "#\(object): \(message)"
            }
            return message
        }
    }
}
