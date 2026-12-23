import CADModel

/// `STYLE` (`ST`): text styles (step 10.1).
///
/// ```text
/// STYLE NEW engrave                          a style with the built-in font, no fixed height
/// STYLE NEW label HEIGHT 5 WIDTH 0.8 OBLIQUE 12 FONT simplex
/// STYLE EDIT label HEIGHT 0 WIDTH 1          changes properties; text that uses the style is drawn again
/// STYLE SET label                            new TEXT and MTEXT use it; STYLE SET STANDARD goes back
/// STYLE RENAME label labels
/// STYLE DELETE label                         refused while text uses it or it is the current style
/// ```
///
/// HEIGHT is a fixed text height in the drawing unit (0 means every text gives its own), WIDTH the width
/// factor (more than 0, at most 100), OBLIQUE the slant in degrees (-85 to 85) and FONT the font. The library
/// has one font, the single-stroke "simplex", which is what CNC engraving needs: each glyph is a few open
/// strokes, cut with one pass. `Standard` is built in, uses simplex and cannot be changed. Each command is one
/// undo step.
struct StyleCommand: CADCommand {
    private enum Action: String, CaseIterable {
        case new = "NEW"
        case edit = "EDIT"
        case set = "SET"
        case rename = "RENAME"
        case delete = "DELETE"
    }

    var spec: CommandSpec {
        CommandSpec(
            name: "STYLE", aliases: ["ST"], summary: "Create, change and choose text styles",
            arguments: [
                .init(name: "action",
                      prompt: "Enter an option [New/Edit/Set/Rename/Delete]:",
                      kind: .keyword,
                      options: Action.allCases.map { .init(keyword: $0.rawValue, label: $0.rawValue.capitalized) }),
                .init(name: "style", prompt: "Text style name:", kind: .text),
                .init(name: "property",
                      prompt: "Enter a property [Height/Width/Oblique/Font] and its value, or Enter:",
                      kind: .keyword,
                      isRequired: false,
                      repeats: true,
                      options: [.init(keyword: "HEIGHT", label: "Height"),
                                .init(keyword: "WIDTH", label: "Width factor"),
                                .init(keyword: "OBLIQUE", label: "Oblique angle"),
                                .init(keyword: "FONT", label: "Font")])
            ])
    }

    func run(_ invocation: Invocation, in tx: inout CAD.Transaction) throws -> CommandOutput {
        var cursor = invocation.cursor()
        let actionToken = cursor.peek()?.token
        guard let word = cursor.takeWord(Action.allCases.map { $0.rawValue }), let action = Action(rawValue: word) else {
            if let actionToken {
                throw cursor.error("expected an option: NEW, EDIT, SET, RENAME or DELETE", at: actionToken)
            }
            throw cursor.error("STYLE needs an option, such as STYLE NEW engrave or STYLE SET engrave")
        }
        switch action {
        case .new:
            let (name, token) = try cursor.name("the text style name")
            if isStandard(name) || tx.document.tables.textStyleID(named: name) != nil {
                throw cursor.error("the text style \"\(name)\" already exists", at: token)
            }
            var style = CAD.TextStyle(name: name)
            try readProperties(&cursor, into: &style)
            let id = tx.allocateID()
            try tx.apply(.addTextStyle(id: id, style))
            return CommandOutput(messages: ["Created text style \"\(name)\": " + Self.describe(style)], createdIDs: [id])
        case .edit:
            let (id, _) = try existing(&cursor, in: tx.document)
            var style = tx.document.tables.textStyles[id]!
            guard !cursor.isAtEnd else {
                throw cursor.error("give a property to change: HEIGHT, WIDTH, OBLIQUE or FONT")
            }
            try readProperties(&cursor, into: &style)
            guard style != tx.document.tables.textStyles[id] else {
                return CommandOutput(messages: ["The text style \"\(style.name)\" is already like that"])
            }
            try tx.apply(.setTextStyle(id: id, style))
            return CommandOutput(messages: ["Text style \"\(style.name)\": " + Self.describe(style)])
        case .set:
            let (name, token) = try cursor.name("the text style name")
            try cursor.expectEnd()
            var header = tx.document.header
            if isStandard(name) {
                header.currentTextStyle = nil
            } else {
                guard let id = tx.document.tables.textStyleID(named: name) else {
                    throw cursor.error("there is no text style \"\(name)\"; make it with STYLE NEW", at: token)
                }
                header.currentTextStyle = id
            }
            let label = header.currentTextStyle.flatMap { tx.document.tables.textStyles[$0]?.name }
                ?? CAD.TextStyle.standard.name
            guard header != tx.document.header else {
                return CommandOutput(messages: ["\"\(label)\" is already the current text style"])
            }
            try tx.apply(.setHeader(header))
            return CommandOutput(messages: ["The current text style is \"\(label)\""])
        case .rename:
            let (id, _) = try existing(&cursor, in: tx.document)
            let (newName, newToken) = try cursor.name("the new name")
            try cursor.expectEnd()
            if isStandard(newName) {
                throw cursor.error("\"\(CAD.TextStyle.standard.name)\" is the built-in text style", at: newToken)
            }
            if let other = tx.document.tables.textStyleID(named: newName), other != id {
                throw cursor.error("the text style \"\(newName)\" already exists", at: newToken)
            }
            var style = tx.document.tables.textStyles[id]!
            let old = style.name
            style.name = newName
            try tx.apply(.setTextStyle(id: id, style))
            return CommandOutput(messages: ["Renamed text style \"\(old)\" to \"\(newName)\""])
        case .delete:
            let (id, token) = try existing(&cursor, in: tx.document)
            try cursor.expectEnd()
            let document = tx.document
            let name = document.tables.textStyles[id]!.name
            if document.header.currentTextStyle == id {
                throw cursor.error("\"\(name)\" is the current text style; set another one first", at: token)
            }
            let users = document.modelSpace.entities.keys.sorted().filter { key in
                if case .text(let t) = document.modelSpace.entities[key]!.curve {
                    return t.style == id
                }
                return false
            }
            if let first = users.first {
                throw cursor.error("the text style \"\(name)\" is used by #\(first)"
                                   + (users.count > 1 ? " and \(users.count - 1) more" : ""), at: token)
            }
            try tx.apply(.removeTextStyle(id: id))
            return CommandOutput(messages: ["Deleted text style \"\(name)\""])
        }
    }

    private func isStandard(_ name: String) -> Bool {
        name.lowercased() == CAD.TextStyle.standard.name.lowercased()
    }

    private func existing(_ cursor: inout ArgumentCursor, in document: CAD.Document) throws -> (CAD.ID, CommandToken) {
        let (name, token) = try cursor.name("the text style name")
        if isStandard(name) {
            throw cursor.error("\"\(CAD.TextStyle.standard.name)\" is built in and cannot be changed", at: token)
        }
        guard let id = document.tables.textStyleID(named: name) else {
            throw cursor.error("there is no text style \"\(name)\"", at: token)
        }
        return (id, token)
    }

    /// `HEIGHT h`, `WIDTH f`, `OBLIQUE a`, `FONT name`, in any order, each once.
    private func readProperties(_ cursor: inout ArgumentCursor, into style: inout CAD.TextStyle) throws {
        var seen = Set<String>()
        while !cursor.isAtEnd {
            let token = cursor.peek()!.token
            guard let word = cursor.takeWord(["HEIGHT", "H", "WIDTH", "W", "OBLIQUE", "O", "FONT", "F"]) else {
                throw cursor.error("expected HEIGHT, WIDTH, OBLIQUE or FONT", at: token)
            }
            let key = String(word.prefix(1))
            guard seen.insert(key).inserted else {
                throw cursor.error("\(word) is given twice", at: token)
            }
            let valueToken = cursor.peek()?.token
            switch key {
            case "H":
                let h = try cursor.length("the text height")
                guard h.isFinite, h >= 0 else {
                    throw cursor.error("the height is 0 (not fixed) or more", at: valueToken)
                }
                style.height = h
            case "W":
                let w = try cursor.number("the width factor")
                guard w > 0, w <= 100 else {
                    throw cursor.error("the width factor must be more than 0 and at most 100", at: valueToken)
                }
                style.widthFactor = w
            case "O":
                let a = try cursor.angleDegrees("the oblique angle")
                guard abs(a) <= 85 else {
                    throw cursor.error("the oblique angle must be between -85 and 85 degrees", at: valueToken)
                }
                style.obliqueAngle = a
            default:
                let (font, fontToken) = try cursor.name("the font")
                guard let known = CAD.StrokeFont.named(font) else {
                    throw cursor.error("there is no font \"\(font)\"; the library has "
                                       + CAD.StrokeFont.availableNames.joined(separator: ", "), at: fontToken)
                }
                style.font = known.name
            }
        }
    }

    static func describe(_ style: CAD.TextStyle) -> String {
        var parts = ["font \(style.font)"]
        parts.append(style.height > 0 ? "height \(NumberText.format(style.height))" : "no fixed height")
        if style.widthFactor != 1 {
            parts.append("width factor \(NumberText.format(style.widthFactor))")
        }
        if style.obliqueAngle != 0 {
            parts.append("oblique \(NumberText.format(style.obliqueAngle))°")
        }
        return parts.joined(separator: ", ")
    }
}
