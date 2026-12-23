import Foundation
import CADModel

/// Reads the parts that TEXT and MTEXT share.
private extension ArgumentCursor {
    /// The text itself: the last argument, as typed, or without its quotes.
    mutating func content() throws -> String {
        guard let a = take() else {
            throw error("missing the text; put text with spaces in quotes, such as \"Hello world\"")
        }
        let text: String
        if case .text(let s) = a.value {
            text = s
        } else {
            text = a.token.text
        }
        guard !text.allSatisfy({ $0.isWhitespace }) else {
            throw error("the text is empty", at: a.token)
        }
        return text
    }

    mutating func justification() throws -> CAD.TextJustification {
        guard let a = take() else {
            throw error("missing the justification (TL, TC, TR, ML, MC, MR, BL, BC or BR)")
        }
        let word = a.token.text.uppercased()
        let aliases: [String: CAD.TextJustification] = ["L": .bottomLeft, "LEFT": .bottomLeft,
                                                        "C": .bottomCenter, "CENTER": .bottomCenter,
                                                        "R": .bottomRight, "RIGHT": .bottomRight,
                                                        "M": .middleCenter, "MIDDLE": .middleCenter]
        if let j = CAD.TextJustification(rawValue: word) ?? aliases[word] {
            return j
        }
        throw error("unknown justification \"\(a.token.text)\"; use TL, TC, TR, ML, MC, MR, BL, BC or BR", at: a.token)
    }

    mutating func textStyle(in document: CAD.Document) throws -> CAD.ID? {
        let (name, token) = try self.name("the text style")
        if name.lowercased() == CAD.TextStyle.standard.name.lowercased() {
            return nil
        }
        guard let id = document.tables.textStyleID(named: name) else {
            throw error("there is no text style \"\(name)\"; make it with STYLE NEW", at: token)
        }
        return id
    }
}

/// What both commands make: the insertion point (new, or shared when given as a reference) and the text.
private func addText(_ text: CAD.Text,
                     at point: ResolvedPoint,
                     in tx: inout CAD.Transaction) throws -> CAD.ID {
    var text = text
    if let existing = point.pointID {
        text.position = existing
    } else {
        let id = tx.allocateID()
        try tx.apply(.addPoint(id: id, CAD.Point(point.position)))
        text.position = id
    }
    let id = tx.allocateID()
    try tx.apply(.addEntity(id: id, CAD.Entity(curve: .text(text), layer: tx.document.currentLayerID)))
    return id
}

/// The height of new text: the one typed, or the fixed height of its style, or the default.
private func height(typed: Double?,
                    token: CommandToken?,
                    style: CAD.ID?,
                    document: CAD.Document,
                    cursor: ArgumentCursor) throws -> Double {
    let fixed = document.textStyle(style).height
    if let typed {
        guard typed > 0 else {
            throw cursor.error("the text height must be more than 0", at: token)
        }
        if fixed > 0 {
            throw cursor.error("the text style \"\(document.textStyle(style).name)\" has a fixed height of "
                               + NumberText.format(fixed) + "; leave out the height", at: token)
        }
        return typed
    }
    return fixed > 0 ? fixed : CAD.defaultTextHeight
}

/// `TEXT` (`DT`): one line of text (step 10.2).
///
/// ```text
/// TEXT 10,20 5 "Hello world"        insertion point, height, text
/// TEXT 10,20 5 30 Slot              rotated 30 degrees; text without spaces needs no quotes
/// TEXT 10,20 Hello                  the height of the style, or 2.5 mm
/// TEXT J MC 0,0 5 "Centered"        justification: TL, TC, TR, ML, MC, MR, BL (the default), BC, BR
/// TEXT S engrave 0,0 "%%c8 H7"      a text style; %%c is Ø, %%d is °, %%p is ±
/// TEXT #4.end 3 "A"                 an insertion point given as a reference is shared
/// ```
///
/// The text is always the last argument, so `TEXT 0,0 5 42` is the text "42" at height 5. Numbers between the
/// point and the text are the height and then the rotation; with a style that has a fixed height, a single
/// number is the rotation. Text is drawn in the single-stroke font of its style and can be moved, copied,
/// rotated, scaled, mirrored (it still reads from left to right) and erased like other objects.
struct TextCommand: CADCommand {
    var spec: CommandSpec {
        CommandSpec(
            name: "TEXT", aliases: ["DT", "DTEXT"], summary: "Write one line of text",
            arguments: [
                .init(name: "start",
                      prompt: "Specify start point of text or [Justify/Style]:",
                      kind: .point,
                      options: [.init(keyword: "J", label: "Justify"), .init(keyword: "S", label: "Style")]),
                .init(name: "height", prompt: "Specify height:", kind: .length, isRequired: false),
                .init(name: "rotation", prompt: "Specify rotation angle of text <0>:", kind: .angle, isRequired: false),
                .init(name: "text", prompt: "Enter text:", kind: .text)
            ])
    }

    func run(_ invocation: Invocation, in tx: inout CAD.Transaction) throws -> CommandOutput {
        var cursor = invocation.cursor()
        let document = tx.document
        var justification = CAD.TextJustification.bottomLeft
        var style = document.currentTextStyleID
        while let word = cursor.takeWord(["J", "JUSTIFY", "S", "STYLE"]) {
            if word.hasPrefix("J") {
                justification = try cursor.justification()
            } else {
                style = try cursor.textStyle(in: document)
            }
        }
        let point = try cursor.point("start point of text", base: nil, in: document)
        var numbers: [(Double, CommandToken)] = []
        while cursor.remaining > 1 {
            let token = cursor.peek()!.token
            guard cursor.nextIsNumeric else {
                throw cursor.error("expected the height, the rotation or the text; put text with spaces in quotes",
                                   at: token)
            }
            numbers.append((numbers.isEmpty && document.textStyle(style).height == 0
                            ? try cursor.length("the text height")
                            : try cursor.angleDegrees("the rotation"), token))
            if numbers.count > 2 {
                throw cursor.error("too many numbers: TEXT takes a height and a rotation before the text", at: token)
            }
        }
        let content = try cursor.content()
        try cursor.expectEnd()
        guard !content.contains(where: { $0.isNewline }) else {
            throw cursor.error("TEXT is one line; use MTEXT for several")
        }

        let fixed = document.textStyle(style).height > 0
        let typedHeight = fixed ? nil : numbers.first
        let rotation = fixed ? numbers.first : (numbers.count > 1 ? numbers[1] : nil)
        if fixed && numbers.count > 1 {
            throw cursor.error("the text style has a fixed height, so only the rotation comes before the text",
                               at: numbers[1].1)
        }
        let h = try height(typed: typedHeight?.0, token: typedHeight?.1, style: style, document: document, cursor: cursor)
        let text = CAD.Text(position: 0,
                            content: content,
                            height: h,
                            rotation: (rotation?.0 ?? 0) * Double.pi / 180,
                            style: style,
                            justification: justification)
        let id = try addText(text, at: point, in: &tx)
        return CommandOutput(messages: ["Text #\(id): \"\(content)\", height \(NumberText.format(h))"], createdIDs: [id])
    }
}

/// `MTEXT` (`T`, `MT`): several lines of text, wrapped to a width (step 10.2).
///
/// ```text
/// MTEXT 0,50 "First line\PSecond line"          \P starts a new line; the point is the top left
/// MTEXT 0,50 W 80 H 3.5 "A long paragraph ..."   wrapped between words to stay 80 wide
/// MTEXT 0,50 W 80 J TC R 90 S label LS 1.5 "..."  justification, rotation, style, line spacing factor
/// ```
///
/// The options come after the point, each once, in any order: `W` width (0 does not wrap), `H` height, `R`
/// rotation in degrees, `J` justification (TL by default), `S` text style, `LS` line spacing (a factor of 5/3
/// of the height, 0.25 to 4). The text is the last argument.
struct MtextCommand: CADCommand {
    var spec: CommandSpec {
        CommandSpec(
            name: "MTEXT", aliases: ["T", "MT"], summary: "Write several lines of text, wrapped to a width",
            arguments: [
                .init(name: "corner", prompt: "Specify first corner:", kind: .point),
                .init(name: "option",
                      prompt: "Specify an option [Width/Height/Rotation/Justify/Style/Line spacing] or the text:",
                      kind: .keyword,
                      isRequired: false,
                      repeats: true,
                      options: [.init(keyword: "W", label: "Width"),
                                .init(keyword: "H", label: "Height"),
                                .init(keyword: "R", label: "Rotation"),
                                .init(keyword: "J", label: "Justify"),
                                .init(keyword: "S", label: "Style"),
                                .init(keyword: "LS", label: "Line spacing")]),
                .init(name: "text", prompt: "Enter text (\\P for a new line):", kind: .text)
            ])
    }

    func run(_ invocation: Invocation, in tx: inout CAD.Transaction) throws -> CommandOutput {
        var cursor = invocation.cursor()
        let document = tx.document
        let point = try cursor.point("first corner", base: nil, in: document)
        var width = 0.0
        var typedHeight: (Double, CommandToken)?
        var rotation = 0.0
        var justification = CAD.TextJustification.topLeft
        var style = document.currentTextStyleID
        var spacing = 1.0
        var seen = Set<String>()
        while cursor.remaining > 1 {
            let token = cursor.peek()!.token
            guard let word = cursor.takeWord(["W", "WIDTH", "H", "HEIGHT", "R", "ROTATION", "J", "JUSTIFY",
                                              "S", "STYLE", "LS", "SPACING"]) else {
                throw cursor.error("expected W, H, R, J, S or LS, or the text as the last argument; "
                                   + "put text with spaces in quotes", at: token)
            }
            let key = word == "LS" || word == "SPACING" ? "LS" : String(word.prefix(1))
            guard seen.insert(key).inserted else {
                throw cursor.error("\(word) is given twice", at: token)
            }
            let valueToken = cursor.peek()?.token
            switch key {
            case "W":
                width = try cursor.length("the width")
                guard width >= 0 else {
                    throw cursor.error("the width is 0 (no wrapping) or more", at: valueToken)
                }
            case "H":
                typedHeight = (try cursor.length("the text height"), valueToken ?? token)
            case "R":
                rotation = try cursor.angleDegrees("the rotation")
            case "J":
                justification = try cursor.justification()
            case "S":
                style = try cursor.textStyle(in: document)
            default:
                spacing = try cursor.number("the line spacing")
                guard spacing >= 0.25, spacing <= 4 else {
                    throw cursor.error("the line spacing is a factor from 0.25 to 4", at: valueToken)
                }
            }
        }
        let content = try cursor.content()
        try cursor.expectEnd()
        let h = try height(typed: typedHeight?.0, token: typedHeight?.1, style: style, document: document, cursor: cursor)
        let text = CAD.Text(position: 0,
                            content: content,
                            height: h,
                            rotation: rotation * Double.pi / 180,
                            style: style,
                            justification: justification,
                            isMultiline: true,
                            boxWidth: width,
                            lineSpacing: spacing)
        let id = try addText(text, at: point, in: &tx)
        var lines = 1
        if let layout = tx.document.textLayout(of: id) {
            lines = layout.lines.count
        }
        return CommandOutput(messages: ["Multiline text #\(id): \(lines) line\(lines == 1 ? "" : "s"), height \(NumberText.format(h))"],
                             createdIDs: [id])
    }
}
