//
//  StrokeFont.swift
//  StratumCAD
//
//  The built-in single-stroke font (step 10.1). Each glyph is a few open polylines, so text is drawn with
//  the same lines as the drawing and can be engraved with one pass of a V-bit. The glyphs are defined here
//  as data, so the font is the same on every platform and needs no font files and no UI framework.
//

import Foundation

extension CAD {
    /// A single-stroke (engraving) font: every glyph is a set of open polylines in font units.
    ///
    /// Font units: the baseline is y = 0, capitals and digits are 6 high, lower case letters 4, and
    /// descenders go down to -2. A glyph starts at x = 0. Text of height `h` is drawn at `h / capHeight`
    /// times the font units.
    public struct StrokeFont: Sendable {
        public struct Glyph: Sendable, Equatable {
            /// Width of the drawn part, in font units. The advance to the next glyph adds `letterSpacing`.
            public var width: Double
            /// Open polylines, in font units.
            public var strokes: [[SIMD2<Double>]]
        }

        public let name: String
        /// Height of capitals and digits, in font units. A text's height is its cap height.
        public let capHeight: Double = 6
        /// Lowest point of descenders (g, j, p, q, y), in font units.
        public let descender: Double = -2
        /// Space between two glyphs, in font units.
        public let letterSpacing: Double = 1.5
        /// Baseline to baseline of two lines of multiline text, in font units (5/3 of the cap height, as AutoCAD).
        public let lineAdvance: Double = 10

        private let glyphs: [Character: Glyph]
        private let missing: Glyph

        /// The built-in font, "simplex". It covers ASCII, plus °, ±, ×, µ and the diameter sign (Ø, ø, ⌀).
        public static let simplex = StrokeFont(name: "simplex", definitions: StrokeFontData.simplex)

        /// The fonts the library has, by name (any case).
        public static func named(_ name: String) -> StrokeFont? {
            name.lowercased() == simplex.name ? simplex : nil
        }

        /// Names of the fonts the library has.
        public static var availableNames: [String] {
            [simplex.name]
        }

        init(name: String, definitions: [Character: String]) {
            self.name = name
            var table: [Character: Glyph] = [:]
            for (character, text) in definitions {
                table[character] = Self.parse(text)
            }
            self.glyphs = table
            // A character the font does not have is drawn as an empty box, so it is seen and not lost.
            self.missing = Glyph(width: 4, strokes: [[SIMD2(0, 0), SIMD2(4, 0), SIMD2(4, 6), SIMD2(0, 6), SIMD2(0, 0)]])
        }

        /// True when the font has a glyph of its own for the character.
        public func has(_ character: Character) -> Bool {
            glyphs[character] != nil
        }

        /// The glyph of a character; a box for a character the font does not have.
        public func glyph(for character: Character) -> Glyph {
            glyphs[character] ?? missing
        }

        /// Width of a line of text in font units, from the left of its first glyph to the right of its last.
        public func width(of line: String) -> Double {
            var x = 0.0
            var any = false
            for character in line {
                x += glyph(for: character).width + letterSpacing
                any = true
            }
            return any ? x - letterSpacing : 0
        }

        /// The strokes of one line of text, in font units, with the baseline at y = 0 and the line starting at x = 0.
        public func strokes(of line: String) -> [[SIMD2<Double>]] {
            var out: [[SIMD2<Double>]] = []
            var x = 0.0
            for character in line {
                let g = glyph(for: character)
                for stroke in g.strokes {
                    out.append(stroke.map { SIMD2($0.x + x, $0.y) })
                }
                x += g.width + letterSpacing
            }
            return out
        }

        // MARK: glyph definitions

        /// `width|stroke;stroke;...`. A stroke is `x,y x,y ...` (a polyline) or `@cx,cy,rx,ry,a0,a1`: an arc of
        /// the ellipse with that center and radii, from angle a0 to a1 in degrees, counter-clockwise when a1 > a0.
        private static func parse(_ text: String) -> Glyph {
            let parts = text.split(separator: "|", maxSplits: 1, omittingEmptySubsequences: false)
            let width = Double(parts[0].trimmingCharacters(in: .whitespaces)) ?? 4
            var strokes: [[SIMD2<Double>]] = []
            if parts.count == 2 {
                for item in parts[1].split(separator: ";") {
                    let s = item.trimmingCharacters(in: .whitespaces)
                    if s.hasPrefix("@") {
                        let n = s.dropFirst().split(separator: ",").compactMap { Double($0) }
                        guard n.count == 6 else {
                            continue
                        }
                        strokes.append(arc(center: SIMD2(n[0], n[1]), radii: SIMD2(n[2], n[3]), from: n[4], to: n[5]))
                    } else {
                        var line: [SIMD2<Double>] = []
                        for pair in s.split(separator: " ") {
                            let xy = pair.split(separator: ",").compactMap { Double($0) }
                            if xy.count == 2 {
                                line.append(SIMD2(xy[0], xy[1]))
                            }
                        }
                        if line.count >= 2 {
                            strokes.append(line)
                        }
                    }
                }
            }
            return Glyph(width: width, strokes: strokes)
        }

        /// An elliptical arc as a polyline, at most 10 degrees a step.
        private static func arc(center: SIMD2<Double>, radii: SIMD2<Double>, from a0: Double, to a1: Double) -> [SIMD2<Double>] {
            let sweep = a1 - a0
            let steps = Swift.max(2, Int((abs(sweep) / 10).rounded(.up)))
            var out: [SIMD2<Double>] = []
            for i in 0...steps {
                let a = (a0 + sweep * Double(i) / Double(steps)) * Double.pi / 180
                out.append(SIMD2(center.x + radii.x * cos(a), center.y + radii.y * sin(a)))
            }
            return out
        }
    }
}

/// Glyph data of the built-in fonts.
enum StrokeFontData {
    static let simplex: [Character: String] = [
        " ": "2.5|",
        // Capitals
        "A": "4|0,0 2,6 4,0;0.67,2 3.33,2",
        "B": "4|0,0 0,6 2.5,6;@2.5,4.5,1.5,1.5,90,-90;0,3 2.5,3;@2.5,1.5,1.5,1.5,90,-90;2.5,0 0,0",
        "C": "4|@2,3,2,3,45,315",
        "D": "4|0,0 0,6 1.5,6;@1.5,3,2.5,3,90,-90;1.5,0 0,0",
        "E": "4|4,6 0,6 0,0 4,0;0,3 3,3",
        "F": "4|4,6 0,6 0,0;0,3 3,3",
        "G": "4|@2,3,2,3,50,360;4,3 2.4,3",
        "H": "4|0,0 0,6;4,0 4,6;0,3 4,3",
        "I": "2|1,0 1,6;0,6 2,6;0,0 2,0",
        "J": "4|4,6 4,1.5;@2,1.5,2,1.5,0,-180",
        "K": "4|0,0 0,6;4,6 0,2;1.4,3.4 4,0",
        "L": "4|0,6 0,0 4,0",
        "M": "5|0,0 0,6 2.5,2 5,6 5,0",
        "N": "4|0,0 0,6 4,0 4,6",
        "O": "4|@2,3,2,3,0,360",
        "P": "4|0,0 0,6 2.5,6;@2.5,4.5,1.5,1.5,90,-90;2.5,3 0,3",
        "Q": "4|@2,3,2,3,0,360;2.5,1.5 4.2,-0.3",
        "R": "4|0,0 0,6 2.5,6;@2.5,4.5,1.5,1.5,90,-90;2.5,3 0,3;2,3 4,0",
        "S": "4|@2,4.5,2,1.5,20,270;@2,1.5,2,1.5,90,-160",
        "T": "4|0,6 4,6;2,6 2,0",
        "U": "4|0,6 0,2;@2,2,2,2,180,360;4,2 4,6",
        "V": "4|0,6 2,0 4,6",
        "W": "5|0,6 1.25,0 2.5,4 3.75,0 5,6",
        "X": "4|0,0 4,6;0,6 4,0",
        "Y": "4|0,6 2,3 4,6;2,3 2,0",
        "Z": "4|0,6 4,6 0,0 4,0",
        // Lower case
        "a": "4|@2,2,2,2,0,360;4,4 4,0",
        "b": "4|0,6 0,0;@2,2,2,2,0,360",
        "c": "4|@2,2,2,2,45,315",
        "d": "4|@2,2,2,2,0,360;4,6 4,0",
        "e": "4|0,2 4,2;@2,2,2,2,0,315",
        "f": "3|@3,4.6,1.4,1.4,30,180;1.6,4.6 1.6,0;0.4,4 3,4",
        "g": "4|@2,2,2,2,0,360;4,4 4,-0.5;@2,-0.5,2,1.5,0,-160",
        "h": "4|0,6 0,0;@2,2,2,2,180,0;4,2 4,0",
        "i": "2|1,4 1,0;@1,5.3,0.25,0.25,0,360",
        "j": "2|1.6,4 1.6,-0.7;@0.6,-0.7,1,1.3,0,-150;@1.6,5.3,0.25,0.25,0,360",
        "k": "3.6|0,6 0,0;3.5,4 0,1.4;1.3,2.4 3.6,0",
        "l": "2|1,6 1,0",
        "m": "6|0,4 0,0;@1.5,2.6,1.5,1.4,180,0;3,2.6 3,0;@4.5,2.6,1.5,1.4,180,0;6,2.6 6,0",
        "n": "4|0,4 0,0;@2,2,2,2,180,0;4,2 4,0",
        "o": "4|@2,2,2,2,0,360",
        "p": "4|0,4 0,-2;@2,2,2,2,0,360",
        "q": "4|@2,2,2,2,0,360;4,4 4,-2",
        "r": "3.5|0,4 0,0;@2.5,2,2.5,2,180,60",
        "s": "4|@2,3,1.8,1,20,270;@2,1,2,1,90,-160",
        "t": "3.5|1.5,5.5 1.5,1;@2.7,1,1.2,1,180,300;0.2,4 3,4",
        "u": "4|0,4 0,2;@2,2,2,2,180,360;4,4 4,0",
        "v": "4|0,4 2,0 4,4",
        "w": "5|0,4 1.25,0 2.5,3 3.75,0 5,4",
        "x": "4|0,4 4,0;0,0 4,4",
        "y": "4|0,4 2,0;4,4 1.2,-1.6 0.4,-2",
        "z": "4|0,4 4,4 0,0 4,0",
        // Digits
        "0": "4|@2,3,1.8,3,0,360",
        "1": "4|0.8,4.8 2,6 2,0;1,0 3,0",
        "2": "4|@2,4.2,2,1.8,160,-30;3.73,3.3 0,0 4,0",
        "3": "4|@2,4.5,1.8,1.5,150,-90;@2,1.5,2,1.5,90,-150",
        "4": "4|3,0 3,6 0,1.8 4,1.8",
        "5": "4|3.8,6 0.6,6 0.37,3.12;@1.9,1.9,2,1.9,140,-150",
        "6": "4|@2,3,2,3,60,180;0,3 0,1.9;@2,1.9,2,1.9,180,540",
        "7": "4|0,6 4,6 1.5,0",
        "8": "4|@2,4.6,1.7,1.4,0,360;@2,1.6,2,1.6,0,360",
        "9": "4|@2,4.1,2,1.9,0,360;4,4.1 4,3;@2,3,2,3,0,-120",
        // Punctuation
        ".": "1|@0.5,0.25,0.25,0.25,0,360",
        ",": "1|0.5,0.5 0.5,0 0,-1",
        ":": "1|@0.5,0.25,0.25,0.25,0,360;@0.5,3.5,0.25,0.25,0,360",
        ";": "1|@0.5,3.5,0.25,0.25,0,360;0.5,0.5 0.5,0 0,-1",
        "!": "1|0.5,6 0.5,2;@0.5,0.25,0.25,0.25,0,360",
        "?": "4|@2,4.5,2,1.5,160,-60;3,3.2 2,2.4 2,1.6;@2,0.25,0.25,0.25,0,360",
        "\"": "2|0.5,6 0.5,4.5;1.5,6 1.5,4.5",
        "'": "1|0.5,6 0.5,4.5",
        "`": "1|0.3,6 1,5",
        "#": "4|1,0.5 1.5,5.5;2.5,0.5 3,5.5;0,2 4,2;0,4 4,4",
        "$": "4|@2,4.5,2,1.5,20,270;@2,1.5,2,1.5,90,-160;2,6.7 2,-0.7",
        "%": "4|0,0 4,6;@0.8,5.1,0.8,0.9,0,360;@3.2,0.9,0.8,0.9,0,360",
        "&": "4|4,0.2 1.2,4.4 1.2,5.4 1.8,6 2.6,5.4 2.6,4.6 0,2 0,0.8 1,0 2.4,0 4,2",
        "(": "2|@2.2,3,1.6,3.5,120,240",
        ")": "2|@-0.2,3,1.6,3.5,60,-60",
        "[": "2|1.5,6.5 0.5,6.5 0.5,-0.5 1.5,-0.5",
        "]": "2|0.5,6.5 1.5,6.5 1.5,-0.5 0.5,-0.5",
        "{": "2|1.5,6.5 1,6.2 1,3.4 0.4,3 1,2.6 1,-0.2 1.5,-0.5",
        "}": "2|0.5,6.5 1,6.2 1,3.4 1.6,3 1,2.6 1,-0.2 0.5,-0.5",
        "*": "4|2,1.8 2,5.2;0.6,2.6 3.4,4.4;0.6,4.4 3.4,2.6",
        "+": "4|0,3 4,3;2,1 2,5",
        "-": "4|0.5,3 3.5,3",
        "=": "4|0.5,2 3.5,2;0.5,4 3.5,4",
        "/": "3|0,0 3,6",
        "\\": "3|0,6 3,0",
        "<": "4|4,5 0,3 4,1",
        ">": "4|0,5 4,3 0,1",
        "^": "4|0.5,4 2,6 3.5,4",
        "_": "4|0,-1 4,-1",
        "|": "1|0.5,-1 0.5,7",
        "~": "4|0,3 0.7,3.6 1.6,3.6 2.4,2.8 3.3,2.8 4,3.4",
        "@": "4.8|@2.4,3,0.9,1.1,0,360;3.3,4.1 3.3,2.3 3.8,1.9 4.4,2.4 4.8,3.5;@2.4,3,2.4,3,10,330",
        // Symbols used by dimensions and engraving
        "°": "1.6|@0.8,5.2,0.8,0.8,0,360",
        "±": "4|0,3.6 4,3.6;2,1.8 2,5.4;0,0.6 4,0.6",
        "×": "4|0.6,1.6 3.4,4.4;0.6,4.4 3.4,1.6",
        "µ": "4|0,4 0,-2;@2,2,2,2,180,360;4,4 4,0",
        "Ø": "4.4|@2.2,3,2.2,2.6,0,360;0,0 4.4,6",
        "ø": "4.4|@2.2,3,2.2,2.6,0,360;0,0 4.4,6",
        "⌀": "4.4|@2.2,3,2.2,2.6,0,360;0,0 4.4,6"
    ]
}
