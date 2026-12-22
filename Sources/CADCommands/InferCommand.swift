import CADModel

/// `INFER`: which constraints drawing commands infer from their input (step 9.5).
///
/// ```text
/// INFER                       shows the settings
/// INFER ON                    infer constraints (OFF: none)
/// INFER DIMENSIONS OFF        one kind: SNAPS (S), DIMENSIONS (D), ORIGIN (O) or ALIGNMENT (A)
/// INFER TOLERANCE 2           a line within 2 degrees of horizontal or vertical is held that way (T)
/// ```
///
/// Like `PARAM` it belongs to the session: it makes no revision and is not an undo step. The kinds keep
/// their own setting while inference is off, so `INFER OFF` then `INFER ON` brings back the same set.
struct InferCommand: CADCommand {
    var spec: CommandSpec {
        CommandSpec(
            name: "INFER", summary: "Choose which constraints drawing commands infer",
            arguments: [
                .init(name: "option",
                      prompt: "Enter an option [ON/OFF/Snaps/Dimensions/Origin/Alignment/Tolerance]:",
                      kind: .keyword,
                      isRequired: false,
                      options: [.init(keyword: "ON", label: "ON"),
                                .init(keyword: "OFF", label: "OFF"),
                                .init(keyword: "S", label: "Snaps"),
                                .init(keyword: "D", label: "Dimensions"),
                                .init(keyword: "O", label: "Origin"),
                                .init(keyword: "A", label: "Alignment"),
                                .init(keyword: "T", label: "Tolerance")]),
                .init(name: "value", prompt: "ON or OFF, or the tolerance in degrees:", kind: .text, isRequired: false)
            ])
    }

    var action: SessionAction {
        .setting
    }

    func run(_ invocation: Invocation, in tx: inout CAD.Transaction) throws -> CommandOutput {
        throw CommandError("INFER is handled by the session")
    }

    private static let kinds = ["SNAPS", "S", "DIMENSIONS", "D", "ORIGIN", "O", "ALIGNMENT", "A"]

    /// The options the command text asks for, starting from `current`. Nothing is changed here.
    static func options(from invocation: Invocation, current: InferenceOptions) throws -> InferenceOptions {
        var cursor = invocation.cursor()
        var options = current
        guard !cursor.isAtEnd else {
            return options
        }
        let token = cursor.peek()?.token
        if let word = cursor.takeWord(["ON", "OFF"]) {
            try cursor.expectEnd()
            options.isEnabled = word == "ON"
            return options
        }
        if cursor.takeWord(["TOLERANCE", "T"]) != nil {
            let valueToken = cursor.peek()?.token
            let degrees = try cursor.number("tolerance in degrees")
            try cursor.expectEnd()
            guard degrees >= 0, degrees <= InferenceOptions.maximumTolerance else {
                throw cursor.error("the tolerance is 0 to \(NumberText.format(InferenceOptions.maximumTolerance)) degrees",
                                   at: valueToken)
            }
            options.alignmentTolerance = degrees
            return options
        }
        guard let kind = cursor.takeWord(kinds) else {
            throw cursor.error("expected ON, OFF, SNAPS, DIMENSIONS, ORIGIN, ALIGNMENT or TOLERANCE", at: token)
        }
        let switchToken = cursor.peek()?.token
        guard let state = cursor.takeWord(["ON", "OFF"]) else {
            throw cursor.error("expected ON or OFF after \(kind)", at: switchToken)
        }
        try cursor.expectEnd()
        let on = state == "ON"
        switch kind {
        case "SNAPS", "S": options.snaps = on
        case "DIMENSIONS", "D": options.dimensions = on
        case "ORIGIN", "O": options.origin = on
        default: options.alignment = on
        }
        return options
    }

    /// `Inference on: snaps, dimensions, origin, alignment within 1°` or `Inference off`.
    static func summary(_ options: InferenceOptions) -> String {
        var kinds: [String] = []
        if options.snaps {
            kinds.append("snaps")
        }
        if options.dimensions {
            kinds.append("dimensions")
        }
        if options.origin {
            kinds.append("origin")
        }
        if options.alignment {
            kinds.append("alignment within \(NumberText.format(options.alignmentTolerance))°")
        }
        let list = kinds.isEmpty ? "no kinds" : kinds.joined(separator: ", ")
        return options.isEnabled ? "Inference on: \(list)" : "Inference off (when on: \(list))"
    }
}
