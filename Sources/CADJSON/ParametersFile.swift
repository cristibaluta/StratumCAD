import Foundation
import CADModel

/// The global parameters file. It is separate from the document file, so it can be shared by every
/// drawing:
///
/// ```json
/// {
///   "format": "StratumCAD.parameters",
///   "schemaVersion": 1,
///   "parameters": [
///     { "name": "stock_w", "unit": "mm", "expression": "300 mm" },
///     { "name": "pocket_w", "unit": "mm", "expression": "stock_w - 2 * margin" }
///   ]
/// }
/// ```
extension CAD.JSON {
    public static let parametersFormat = "StratumCAD.parameters"

    /// Schema version written by this library for the parameters file.
    public static let currentParametersSchemaVersion = 1

    /// The parameters file text. The same parameters always give the same text.
    public static func encode(_ parameters: CAD.GlobalParameters) -> String {
        JSONWriter.write(ParametersEncoder.encode(parameters))
    }

    public static func encodeData(_ parameters: CAD.GlobalParameters) -> Data {
        Data(encode(parameters).utf8)
    }

    /// Reads a parameters file. A file from a newer schema is refused with `JSONError.Code.newerSchema`.
    /// A file whose parameters break the rules (a bad name, a cycle, an expression that does not
    /// evaluate) is refused with `JSONError.Code.invalidDocument`. Keys this version does not know are
    /// not kept, so saving writes them out.
    public static func decodeParameters(_ text: String) throws -> CAD.GlobalParameters {
        try ParametersDecoder.decode(text)
    }

    public static func decodeParameters(_ data: Data) throws -> CAD.GlobalParameters {
        try decodeParameters(String(decoding: data, as: UTF8.self))
    }
}

enum ParametersEncoder {
    static func encode(_ parameters: CAD.GlobalParameters) -> JSONNode {
        var root = DocumentEncoder.Builder()
        root.add("format", .string(CAD.JSON.parametersFormat))
        root.add("schemaVersion", .number(String(CAD.JSON.currentParametersSchemaVersion)))
        root.add("parameters", .array(parameters.all.map { (p: CAD.Parameter) -> JSONNode in
            var b = DocumentEncoder.Builder()
            b.add("name", .string(p.name))
            b.add("unit", .string(p.unit.rawValue))
            b.add("expression", .string(p.expression))
            return b.node
        }))
        return root.node
    }
}

enum ParametersDecoder {
    static func decode(_ text: String) throws -> CAD.GlobalParameters {
        let tree = try JSONParser.parse(text)
        guard case .object(let top) = tree else {
            throw CAD.JSONError(.notStratumCAD, "the file is not a StratumCAD parameters file")
        }
        guard case .string(let format)? = top.first(where: { $0.key == "format" })?.value,
              format == CAD.JSON.parametersFormat else {
            throw CAD.JSONError(.notStratumCAD,
                                "the file is not a StratumCAD parameters file (missing \"format\": \"\(CAD.JSON.parametersFormat)\")")
        }

        // The version is checked before anything else is read.
        guard let versionNode = top.first(where: { $0.key == "schemaVersion" })?.value,
              case .number(let vs) = versionNode, let version = Int(vs) else {
            throw CAD.JSONError(.missingField, "missing or invalid \"schemaVersion\"", path: "schemaVersion")
        }
        let current = CAD.JSON.currentParametersSchemaVersion
        if version > current {
            throw CAD.JSONError(
                .newerSchema,
                "this file uses schema version \(version), but this version of StratumCAD reads up to \(current). Open it with a newer version; nothing was loaded.",
                path: "schemaVersion", fileSchemaVersion: version)
        }
        if version < 1 {
            throw CAD.JSONError(.unsupportedSchema,
                                "schema version \(version) is not supported",
                                path: "schemaVersion",
                                fileSchemaVersion: version)
        }

        var root = try ObjectReader(tree, path: "")
        var list: [CAD.Parameter] = []
        for (i, node) in try root.array("parameters").enumerated() {
            var o = try ObjectReader(node, path: "parameters[\(i)]")
            let name: String = try o.required("name", readString)
            let unitText: String = try o.optional("unit", readString) ?? CAD.ParameterUnit.millimetre.rawValue
            guard let unit = CAD.ParameterUnit(rawValue: unitText) else {
                throw CAD.JSONError(.invalidValue, "unknown unit \"\(unitText)\"", path: o.child("unit"))
            }
            let expression: String = try o.required("expression", readString)
            list.append(CAD.Parameter(name: name, unit: unit, expression: expression))
        }
        do {
            return try CAD.GlobalParameters(list)
        } catch let e as CAD.ModelError {
            throw CAD.JSONError(.invalidDocument, e.description, path: "parameters")
        }
    }
}
