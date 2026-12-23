//
//  Text.swift
//  StratumCAD
//
//  Text (step 10.2) and text styles (step 10.1): the data of TEXT and MTEXT objects, and how they are laid
//  out in strokes of the built-in single-stroke font.
//

import Foundation
import CADGeometry

extension CAD {
    /// Where the insertion point of a text is, on the box around its lines. Bottom means the baseline of the
    /// last line, as in AutoCAD; the descenders of g, j, p, q and y go below it.
    public enum TextJustification: String, Sendable, Equatable, CaseIterable {
        case topLeft = "TL", topCenter = "TC", topRight = "TR"
        case middleLeft = "ML", middleCenter = "MC", middleRight = "MR"
        case bottomLeft = "BL", bottomCenter = "BC", bottomRight = "BR"

        /// 0 for left, 0.5 for center, 1 for right.
        var horizontal: Double {
            switch self {
            case .topLeft, .middleLeft, .bottomLeft: return 0
            case .topCenter, .middleCenter, .bottomCenter: return 0.5
            case .topRight, .middleRight, .bottomRight: return 1
            }
        }

        /// 0 for top, 0.5 for middle, 1 for bottom.
        var vertical: Double {
            switch self {
            case .topLeft, .topCenter, .topRight: return 0
            case .middleLeft, .middleCenter, .middleRight: return 0.5
            case .bottomLeft, .bottomCenter, .bottomRight: return 1
            }
        }
    }

    /// A text style (AutoCAD STYLE): the font and how its glyphs are shaped. Text without a style uses
    /// `CAD.TextStyle.standard`, which is built in and not stored in the tables.
    public struct TextStyle: Sendable, Equatable {
        public var name: String
        /// Font name. Version 1 has one font, the built-in single-stroke "simplex"; a name the library does not
        /// know (from a newer file) is kept and drawn with simplex.
        public var font: String
        /// A fixed text height in mm, or 0 when every text gives its own.
        public var height: Double
        /// Glyphs are this many times as wide as the font draws them (AutoCAD width factor).
        public var widthFactor: Double
        /// Slant of the glyphs, in degrees from upright, positive leaning to the right.
        public var obliqueAngle: Double

        public init(name: String,
                    font: String = StrokeFont.simplex.name,
                    height: Double = 0,
                    widthFactor: Double = 1,
                    obliqueAngle: Double = 0) {
            self.name = name
            self.font = font
            self.height = height
            self.widthFactor = widthFactor
            self.obliqueAngle = obliqueAngle
        }

        /// The style of text that names none.
        public static let standard = TextStyle(name: "Standard")

        func validate() throws {
            if font.allSatisfy({ $0.isWhitespace }) {
                throw ModelError(.invalidValue, "text style \"\(name)\" has no font")
            }
            guard height.isFinite, height >= 0 else {
                throw ModelError(.invalidValue, "text style height must be 0 (not fixed) or more, got \(height)")
            }
            guard widthFactor.isFinite, widthFactor > 0, widthFactor <= 100 else {
                throw ModelError(.invalidValue, "width factor must be more than 0 and at most 100, got \(widthFactor)")
            }
            guard obliqueAngle.isFinite, abs(obliqueAngle) <= 85 else {
                throw ModelError(.invalidValue, "oblique angle must be between -85 and 85 degrees, got \(obliqueAngle)")
            }
        }
    }

    /// The default height of new text, in mm, when neither the command nor the style gives one.
    public static let defaultTextHeight = 2.5

    /// A TEXT (one line) or MTEXT (several lines, wrapped to a width) object.
    ///
    /// The content is kept as typed. When it is laid out, `%%d` becomes °, `%%p` ±, `%%c` the diameter sign Ø
    /// and `%%%` a percent sign (AutoCAD control codes); in multiline text `\P` (or a line break) starts a new line.
    public struct Text: Sendable, Equatable {
        /// The insertion point: where the text is placed, read with `justification`.
        public var position: ID
        public var content: String
        /// Height of capitals, in mm.
        public var height: Double
        /// Direction of the baseline, radians counter-clockwise from +X.
        public var rotation: Double
        /// Text style table ID; nil uses `TextStyle.standard`.
        public var style: ID?
        public var justification: TextJustification
        /// MTEXT: several lines, wrapped to `boxWidth`. TEXT is one line.
        public var isMultiline: Bool
        /// MTEXT only: lines are wrapped between words to stay this wide, in mm. 0 does not wrap.
        public var boxWidth: Double
        /// MTEXT only: line spacing as a factor of the standard spacing (5/3 of the height).
        public var lineSpacing: Double

        public init(position: ID,
                    content: String,
                    height: Double = CAD.defaultTextHeight,
                    rotation: Double = 0,
                    style: ID? = nil,
                    justification: TextJustification? = nil,
                    isMultiline: Bool = false,
                    boxWidth: Double = 0,
                    lineSpacing: Double = 1) {
            self.position = position
            self.content = content
            self.height = height
            self.rotation = rotation
            self.style = style
            self.justification = justification ?? (isMultiline ? .topLeft : .bottomLeft)
            self.isMultiline = isMultiline
            self.boxWidth = boxWidth
            self.lineSpacing = lineSpacing
        }

        func validate() throws {
            let kind = isMultiline ? "multiline text" : "text"
            guard !content.allSatisfy({ $0.isWhitespace }) else {
                throw ModelError(.invalidCurve, "\(kind) is empty")
            }
            guard height.isFinite, height > 0 else {
                throw ModelError(.invalidCurve, "\(kind) height must be positive, got \(height)")
            }
            guard rotation.isFinite else {
                throw ModelError(.invalidCurve, "\(kind) rotation must be finite")
            }
            if isMultiline {
                guard boxWidth.isFinite, boxWidth >= 0 else {
                    throw ModelError(.invalidCurve, "multiline text width must be 0 (no wrapping) or more, got \(boxWidth)")
                }
                guard lineSpacing.isFinite, lineSpacing >= 0.25, lineSpacing <= 4 else {
                    throw ModelError(.invalidCurve, "line spacing must be from 0.25 to 4, got \(lineSpacing)")
                }
            } else if content.contains(where: { $0.isNewline }) {
                throw ModelError(.invalidCurve, "single-line text cannot contain a line break; use MTEXT")
            }
        }

        /// The lines to draw, with the control codes replaced, before wrapping.
        public var paragraphs: [String] {
            let decoded = Self.decodeControlCodes(content)
            guard isMultiline else {
                return [decoded]
            }
            var text = decoded.replacingOccurrences(of: "\\P", with: "\n")
            text = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
            return text.components(separatedBy: "\n")
        }

        /// `%%d` °, `%%p` ±, `%%c` Ø, `%%%` %; any case.
        public static func decodeControlCodes(_ s: String) -> String {
            guard s.contains("%%") else {
                return s
            }
            var out = ""
            let chars = Array(s)
            var i = 0
            while i < chars.count {
                if chars[i] == "%", i + 2 < chars.count, chars[i + 1] == "%" {
                    switch chars[i + 2] {
                    case "d", "D":
                        out.append("°")
                        i += 3
                        continue
                    case "p", "P":
                        out.append("±")
                        i += 3
                        continue
                    case "c", "C":
                        out.append("Ø")
                        i += 3
                        continue
                    case "%":
                        out.append("%")
                        i += 3
                        continue
                    default:
                        break
                    }
                }
                out.append(chars[i])
                i += 1
            }
            return out
        }
    }

    /// A text laid out in model space: its strokes and the box around it.
    public struct TextLayout: Sendable, Equatable {
        /// Open polylines in model coordinates.
        public var strokes: [[SIMD2<Double>]]
        /// The corners of the box around the lines (from the top of the capitals to the bottom of the
        /// descenders), counter-clockwise starting at the bottom left as the text reads. Turned with the text.
        public var corners: [SIMD2<Double>]
        /// The lines after wrapping.
        public var lines: [String]

        public var bounds: Bounds {
            var b = Bounds(corners[0])
            for p in corners.dropFirst() {
                b.include(p)
            }
            return b
        }

        /// Whether `p` is inside the box, grown by `tolerance`.
        public func boxContains(_ p: SIMD2<Double>, tolerance: Double = 0) -> Bool {
            let origin = corners[0]
            let along = corners[1] - corners[0]
            let up = corners[3] - corners[0]
            let width = along.length
            let height = up.length
            let u = along.normalized ?? SIMD2<Double>(1, 0)
            let v = up.normalized ?? SIMD2<Double>(-u.y, u.x)
            let d = p - origin
            let x = d.dot(u)
            let y = d.dot(v)
            return x >= -tolerance && x <= width + tolerance && y >= -tolerance && y <= height + tolerance
        }

        /// The distance from `p` to the box: 0 inside it.
        public func distance(to p: SIMD2<Double>) -> (distance: Double, point: SIMD2<Double>) {
            if boxContains(p) {
                return (0, p)
            }
            var best = (distance: Double.infinity, point: p)
            for i in 0..<4 {
                let a = corners[i]
                let b = corners[(i + 1) % 4]
                let near = Primitive.line(start: a, end: b).nearest(to: p)
                if near.distance < best.distance {
                    best = (near.distance, near.point)
                }
            }
            return best
        }

        /// Lays out a text of the given style with its insertion point at `insertion`.
        public init(_ text: Text, style: TextStyle, insertion: SIMD2<Double>) {
            let font = StrokeFont.named(style.font) ?? StrokeFont.simplex
            let scale = text.height / font.capHeight
            let xScale = scale * style.widthFactor
            let slant = tan(style.obliqueAngle * Double.pi / 180)

            // Lines, wrapped in font units.
            var lines: [String] = []
            let limit = text.isMultiline && text.boxWidth > 0 ? text.boxWidth / xScale : Double.infinity
            for paragraph in text.paragraphs {
                lines += Self.wrap(paragraph, font: font, limit: limit)
            }
            if lines.isEmpty {
                lines = [""]
            }

            // Block in font units: the top of the capitals of the first line is y = 0.
            let pitch = font.lineAdvance * text.lineSpacing
            let lastBaseline = -font.capHeight - Double(lines.count - 1) * pitch
            let widths = lines.map { font.width(of: $0) }
            let blockWidth = widths.max() ?? 0
            let anchorY = -(font.capHeight + Double(lines.count - 1) * pitch) * text.justification.vertical
            let anchorX = blockWidth * text.justification.horizontal

            let c = cos(text.rotation)
            let s = sin(text.rotation)
            func place(_ q: SIMD2<Double>, slanted: Bool) -> SIMD2<Double> {
                // font units relative to the anchor -> mm along and across the baseline -> model
                let y = (q.y - anchorY) * scale
                var x = (q.x - anchorX) * xScale
                if slanted {
                    x += y * slant
                }
                return insertion + SIMD2(c * x - s * y, s * x + c * y)
            }

            var strokes: [[SIMD2<Double>]] = []
            for (index, line) in lines.enumerated() {
                let baseline = -font.capHeight - Double(index) * pitch
                let left = (blockWidth - widths[index]) * text.justification.horizontal
                for stroke in font.strokes(of: line) {
                    strokes.append(stroke.map { place(SIMD2($0.x + left, $0.y + baseline), slanted: true) })
                }
            }
            self.strokes = strokes
            self.lines = lines
            let bottom = lastBaseline + font.descender
            self.corners = [place(SIMD2(0, bottom), slanted: false),
                            place(SIMD2(blockWidth, bottom), slanted: false),
                            place(SIMD2(blockWidth, 0), slanted: false),
                            place(SIMD2(0, 0), slanted: false)]
        }

        /// Greedy word wrap: as many words on a line as fit within `limit` font units. A word longer than the
        /// limit gets a line of its own.
        static func wrap(_ paragraph: String, font: StrokeFont, limit: Double) -> [String] {
            guard limit.isFinite else {
                return [paragraph]
            }
            let words = paragraph.split(separator: " ", omittingEmptySubsequences: true).map(String.init)
            guard !words.isEmpty else {
                return [""]
            }
            var lines: [String] = []
            var current = ""
            for word in words {
                let candidate = current.isEmpty ? word : current + " " + word
                if current.isEmpty || font.width(of: candidate) <= limit {
                    current = candidate
                } else {
                    lines.append(current)
                    current = word
                }
            }
            lines.append(current)
            return lines
        }
    }
}

extension CAD.Document {
    /// The style a text is drawn with: its own, or the standard style.
    public func textStyle(_ id: CAD.ID?) -> CAD.TextStyle {
        guard let id, let style = tables.textStyles[id] else {
            return .standard
        }
        return style
    }

    /// The layout of a text object, or nil when the entity is not text or its insertion point is missing.
    public func textLayout(of id: CAD.ID) -> CAD.TextLayout? {
        guard let entity = modelSpace.entities[id], case .text(let text) = entity.curve else {
            return nil
        }
        return textLayout(text)
    }

    /// The layout of a text, or nil when its insertion point is missing.
    public func textLayout(_ text: CAD.Text) -> CAD.TextLayout? {
        guard let insertion = position(of: text.position) else {
            return nil
        }
        return CAD.TextLayout(text, style: textStyle(text.style), insertion: insertion)
    }

    /// The text style new text uses: the header's current style, or nil (standard) when none is set.
    public var currentTextStyleID: CAD.ID? {
        if let id = header.currentTextStyle, tables.textStyles[id] != nil {
            return id
        }
        return nil
    }
}
