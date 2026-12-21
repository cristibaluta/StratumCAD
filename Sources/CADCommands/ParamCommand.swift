//
//  ParamCommand.swift
//  StratumCAD
//
//  Created by Cristian Baluta on 20.12.2026.
//


import CADModel

/// `PARAM`: sets a global parameter, adding it or replacing the one with the same name.
///
/// ```text
/// PARAM margin 10mm              a length
/// PARAM tilt 90deg               an angle
/// PARAM sides 6                  a plain number
/// PARAM pocket_w stock_w-2*margin        an expression without spaces
/// PARAM pocket_w (stock_w - 2 * margin)  an expression with spaces goes in parentheses
/// ```
///
/// The kind of the value decides the unit of the parameter: a length is kept in millimetres, an angle in
/// degrees and a plain number is unitless. The exception is a plain number given to a parameter that
/// already exists: it takes the unit that parameter has, so `PARAM margin 12` after `PARAM margin 10mm`
/// stays a length.
///
/// A parameter is global: it belongs to the session, not to the document. `PARAM` is therefore handled by
/// the session like `UNDO`: it makes no revision and is not an undo step. A value that is refused (bad
/// name, an expression that does not evaluate, a circle of parameters, or a new kind that would break
/// another parameter that uses this one) changes nothing.
struct ParamCommand: CADCommand {
    var spec: CommandSpec {
        CommandSpec(
            name: "PARAM", summary: "Set a global parameter",
            arguments: [
                .init(name: "name", prompt: "Parameter name:", kind: .text),
                .init(name: "value",
                      prompt: "Value (a number, 10mm, 45deg or an expression; put spaces inside parentheses):",
                      kind: .text)
            ])
    }

    var action: SessionAction {
        .parameter
    }

    func run(_ invocation: Invocation, in tx: inout CAD.Transaction) throws -> CommandOutput {
        throw CommandError("PARAM is handled by the session")
    }

    /// The parameter that the command text asks for. Nothing is changed here; the session sets it.
    static func parameter(from invocation: Invocation) throws -> CAD.Parameter {
        var cursor = invocation.cursor()
        guard let nameArgument = cursor.take() else {
            throw cursor.error("PARAM needs a name and a value, such as PARAM margin 10mm")
        }
        let name = nameArgument.token.text
        guard let valueArgument = cursor.take() else {
            throw cursor.error("PARAM \(name) needs a value, such as PARAM \(name) 10mm")
        }
        try cursor.expectEndWithHint(
            "put a value with spaces in parentheses, for example PARAM \(name) (stock_w - 2 * margin)")

        let expression: String
        switch valueArgument.value {
        case .number, .word:
            expression = valueArgument.token.text
        case .expression(let text):
            expression = text
        case .point, .reference, .text:
            throw cursor.error(
                "the value of a parameter is a number, such as 10mm, or an expression, found \"\(valueArgument.token.text)\"",
                at: valueArgument.token)
        }

        let quantity: CAD.Quantity
        do {
            quantity = try invocation.parameters.evaluate(expression)
        } catch let e as CAD.ExpressionError {
            throw cursor.error(e.message, at: valueArgument.token)
        }

        let unit: CAD.ParameterUnit
        switch quantity.kind {
        case .length:
            unit = .millimetre
        case .angle:
            unit = .degree
        case .scalar:
            unit = invocation.parameters.parameter(named: name)?.unit ?? .unitless
        }
        return CAD.Parameter(name: name, unit: unit, expression: expression)
    }

    /// `margin = 10 mm`, `tilt = 90 deg` or `sides = 6`, for the message after a successful `PARAM`.
    static func summary(of parameter: CAD.Parameter, in parameters: CAD.GlobalParameters) -> String {
        guard let q = parameters.value(of: parameter.name) else {
            return "Parameter \(parameter.name) set"
        }
        let number = NumberText.format(q.value)
        switch q.kind {
        case .length: return "\(parameter.name) = \(number) mm"
        case .angle: return "\(parameter.name) = \(number) deg"
        case .scalar: return "\(parameter.name) = \(number)"
        }
    }
}

/// `PARAMDEL`: removes a global parameter.
///
/// ```text
/// PARAMDEL margin
/// ```
///
/// Like `PARAM` it belongs to the session: it makes no revision and is not an undo step. A parameter that
/// other parameters use is refused (the message names them), and so is a name that does not exist.
struct ParamDeleteCommand: CADCommand {
    var spec: CommandSpec {
        CommandSpec(
            name: "PARAMDEL", summary: "Remove a global parameter",
            arguments: [
                .init(name: "name", prompt: "Parameter name:", kind: .text)
            ])
    }

    var action: SessionAction {
        .parameter
    }

    func run(_ invocation: Invocation, in tx: inout CAD.Transaction) throws -> CommandOutput {
        throw CommandError("PARAMDEL is handled by the session")
    }

    /// The name that the command text asks to remove. Nothing is changed here; the session removes it.
    static func name(from invocation: Invocation) throws -> String {
        var cursor = invocation.cursor()
        guard let argument = cursor.take() else {
            throw cursor.error("PARAMDEL needs the name of a parameter, such as PARAMDEL margin")
        }
        try cursor.expectEnd()
        return argument.token.text
    }
}

extension ArgumentCursor {
    /// Like `expectEnd`, with a hint added for the common mistake of typing a value with spaces.
    fileprivate func expectEndWithHint(_ hint: String) throws {
        if let a = peek() {
            throw error("unexpected \"\(a.token.text)\"; \(hint)", at: a.token)
        }
    }
}