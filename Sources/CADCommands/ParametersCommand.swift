import CADModel

/// `PARAMETERS` (`PAR`): the drawing's own parameters, saved in its file (step 9.4).
///
/// ```text
/// PARAMETERS SET stock_w 300mm                   adds a parameter, or replaces it (S)
/// PAR SET margin 10mm
/// PAR SET pocket_w stock_w-2*margin              an expression without spaces
/// PAR SET pocket_w (stock_w - 2 * margin)        an expression with spaces goes in parentheses
/// PAR DELETE margin                              removes it (D); refused while something uses it
/// PAR LIST                                       names, values and expressions (L)
/// ```
///
/// A document parameter keeps its expression, so `pocket_w` follows `stock_w`. A dimension made with a
/// parameter (`DCON A #4 pocket_w`) keeps the expression too, so changing a parameter changes the dimension
/// and the geometry moves, in one undo step. The value decides the unit as for `PARAM`: a length is kept in
/// millimetres, an angle in degrees, and a plain number takes the unit the parameter has (none for a new
/// one). Document parameters may use each other and `pi`, but not global parameters, so the file is
/// complete on its own; a parameter of the drawing hides a global one with the same name. A parameter
/// that would depend on itself, an expression that does not evaluate, or a value that a dimension using
/// it cannot take, is refused and nothing changes.
struct ParametersCommand: CADCommand {
    var spec: CommandSpec {
        CommandSpec(
            name: "PARAMETERS", aliases: ["PAR"], summary: "Set, delete or list the drawing's parameters",
            arguments: [
                .init(name: "option",
                      prompt: "Enter an option [Set/Delete/List]:",
                      kind: .keyword,
                      options: [.init(keyword: "S", label: "Set"),
                                .init(keyword: "D", label: "Delete"),
                                .init(keyword: "L", label: "List")]),
                .init(name: "name", prompt: "Parameter name:", kind: .text, isRequired: false),
                .init(name: "value",
                      prompt: "Value (a number, 10mm, 45deg or an expression; put spaces inside parentheses):",
                      kind: .text,
                      isRequired: false)
            ])
    }

    func run(_ invocation: Invocation, in tx: inout CAD.Transaction) throws -> CommandOutput {
        var cursor = invocation.cursor()
        let optionToken = cursor.peek()?.token
        guard let option = cursor.takeWord(["SET", "S", "DELETE", "DEL", "D", "LIST", "L"]) else {
            if let optionToken {
                throw cursor.error("expected SET, DELETE or LIST", at: optionToken)
            }
            throw cursor.error("PARAMETERS needs an option, such as PARAMETERS SET stock_w 300mm")
        }
        switch option {
        case "SET", "S": return try set(&cursor, invocation, in: &tx)
        case "DELETE", "DEL", "D": return try delete(&cursor, in: &tx)
        default: return try list(cursor, document: tx.document)
        }
    }

    // MARK: set

    private func set(_ cursor: inout ArgumentCursor,
                     _ invocation: Invocation,
                     in tx: inout CAD.Transaction) throws -> CommandOutput {
        let document = tx.document
        guard let nameArgument = cursor.take() else {
            throw cursor.error("SET needs a name and a value, such as PARAMETERS SET stock_w 300mm")
        }
        let name = nameArgument.token.text
        guard let valueArgument = cursor.take() else {
            throw cursor.error("\(name) needs a value, such as PARAMETERS SET \(name) 300mm")
        }
        if let extra = cursor.peek() {
            throw cursor.error("unexpected \"\(extra.token.text)\"; put a value with spaces in parentheses, "
                               + "for example PARAMETERS SET \(name) (stock_w - 2 * margin)",
                               at: extra.token)
        }
        let expression: String
        switch valueArgument.value {
        case .number, .word:
            expression = valueArgument.token.text
        case .expression(let text):
            expression = text
        case .point, .reference, .text:
            throw cursor.error("the value of a parameter is a number, such as 10mm, or an expression, "
                               + "found \"\(valueArgument.token.text)\"",
                               at: valueArgument.token)
        }

        let key = name.lowercased()
        let existing = document.parameters.parameter(named: name)
        let current = (try? document.parameterValues()) ?? [:]
        let names = (try? CAD.ParameterExpression.names(in: expression)) ?? []
        for used in names {
            let usedKey = used.lowercased()
            guard current[usedKey] == nil, usedKey != key, !CAD.ParameterExpression.isConstant(used) else {
                continue
            }
            if invocation.parameters.value(of: used) != nil {
                throw cursor.error("\"\(used)\" is a global parameter; the drawing's parameters can use only each "
                                   + "other, so the file is complete on its own: add it with PARAMETERS SET \(used) ...",
                                   at: valueArgument.token)
            }
        }

        // The kind of the value decides the unit; a direct use of itself is left to the full check below.
        var others = current
        others[key] = nil
        let unit: CAD.ParameterUnit
        if let q = try? CAD.ParameterExpression.evaluate(expression, lookup: { others[$0.lowercased()] }) {
            switch q.kind {
            case .length: unit = .millimetre
            case .angle: unit = .degree
            case .scalar: unit = existing?.unit ?? .unitless
            }
        } else {
            unit = existing?.unit ?? .millimetre
        }
        let parameter = CAD.Parameter(name: existing?.name ?? name, unit: unit, expression: expression)

        var list = document.parameters.all
        if let i = list.firstIndex(where: { $0.name.lowercased() == key }) {
            list[i] = parameter
        } else {
            list.append(parameter)
        }
        let values: [String: CAD.Quantity]
        do {
            values = try CAD.ParameterTable(list).values()
        } catch let e as CAD.ModelError {
            let token = e.code == .invalidName || e.code == .duplicateName ? nameArgument.token : valueArgument.token
            throw cursor.error(e.message, at: token)
        }

        if let existing {
            guard existing != parameter else {
                return CommandOutput(messages: ["\(Self.summary(parameter, values)) (unchanged)"])
            }
            try tx.apply(.setParameter(parameter))
        } else {
            try tx.apply(.addParameter(parameter, at: nil))
        }
        var message = Self.summary(parameter, values)
        let users = Self.users(of: parameter.name, in: tx.document)
        if !users.isEmpty {
            message += "; " + users.joined(separator: ", ") + " follow" + (users.count == 1 ? "s" : "")
        }
        return CommandOutput(messages: [message])
    }

    // MARK: delete

    private func delete(_ cursor: inout ArgumentCursor, in tx: inout CAD.Transaction) throws -> CommandOutput {
        let document = tx.document
        guard let nameArgument = cursor.take() else {
            throw cursor.error("DELETE needs the name of a parameter, such as PARAMETERS DELETE margin")
        }
        try cursor.expectEnd()
        guard let parameter = document.parameters.parameter(named: nameArgument.token.text) else {
            throw cursor.error("the drawing has no parameter \"\(nameArgument.token.text)\"", at: nameArgument.token)
        }
        let parameters = document.parameters.dependents(of: parameter.name)
        let dimensions = document.dimensions(using: parameter.name).map { "dimension #\($0)" }
        let users = parameters + dimensions
        guard users.isEmpty else {
            let change = users.count == 1 ? "change it first" : "change them first"
            throw cursor.error("\(parameter.name) is used by \(users.joined(separator: ", ")); \(change)",
                               at: nameArgument.token)
        }
        try tx.apply(.removeParameter(name: parameter.name))
        return CommandOutput(messages: ["Parameter \(parameter.name) deleted"])
    }

    // MARK: list

    private func list(_ cursor: ArgumentCursor, document: CAD.Document) throws -> CommandOutput {
        try cursor.expectEnd()
        let all = document.parameters.all
        guard !all.isEmpty else {
            return CommandOutput(messages: ["The drawing has no parameters"])
        }
        let values = (try? document.parameterValues()) ?? [:]
        return CommandOutput(messages: all.map { p in
            let summary = Self.summary(p, values)
            let names = (try? CAD.ParameterExpression.names(in: p.expression)) ?? []
            guard !names.isEmpty else {
                return summary
            }
            return summary + " (" + p.expression + ")"
        })
    }

    // MARK: text

    /// `stock_w = 300 mm`, `tilt = 90 deg` or `sides = 6`.
    static func summary(_ p: CAD.Parameter, _ values: [String: CAD.Quantity]) -> String {
        guard let q = values[p.name.lowercased()] else {
            return "\(p.name) = \(p.expression)"
        }
        let number = NumberText.format(q.value)
        switch q.kind {
        case .length: return "\(p.name) = \(number) mm"
        case .angle: return "\(p.name) = \(number) deg"
        case .scalar: return "\(p.name) = \(number)"
        }
    }

    /// The parameters and dimensions that follow `name`, directly or through other parameters.
    static func users(of name: String, in document: CAD.Document) -> [String] {
        var parameters: [String] = []
        var queue = [name]
        var seen: Set<String> = [name.lowercased()]
        while let next = queue.first {
            queue.removeFirst()
            for d in document.parameters.dependents(of: next) where seen.insert(d.lowercased()).inserted {
                parameters.append(d)
                queue.append(d)
            }
        }
        var dimensions = Set<CAD.ID>()
        for n in [name] + parameters {
            dimensions.formUnion(document.dimensions(using: n))
        }
        return parameters + dimensions.sorted().map { "dimension #\($0)" }
    }
}
