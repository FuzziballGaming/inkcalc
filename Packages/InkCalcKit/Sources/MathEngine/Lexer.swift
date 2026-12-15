import Foundation

/// A lexical token. `range` is the character offset range in the normalized
/// source, used to map parse errors back to recognized symbols.
public struct Token: Hashable, Sendable {
    public enum Kind: Hashable, Sendable {
        case number(String)        // decimal text, e.g. "3.5" or "2e-3"
        case identifier(String)    // a run of letters, maybe with _subscript
        case op(Character)         // + - * / ^ ! % ° = , ( ) | √ [ ] ; < >
        case end
    }
    public let kind: Kind
    public let range: Range<Int>
    /// True when whitespace separated this token from the previous one.
    public let spaceBefore: Bool
}

/// Converts typed or recognized math text into tokens.
///
/// Normalizes the many Unicode spellings that appear in typed text and in
/// recognizer output: × · ⋅ ∙ → *, ÷ → /, − – → -, superscript digits → ^n,
/// subscript digits → _n, π → pi, ∛ → 3rd root.
public enum Lexer {
    public static let maxTokens = 4000

    public static func normalize(_ text: String) -> String {
        var out = ""
        var inSuperscript = false
        for ch in text {
            if let d = superscriptDigit(ch) {
                if !inSuperscript { out += "^("; inSuperscript = true }
                out += d
                continue
            } else if inSuperscript {
                out += ")"
                inSuperscript = false
            }
            switch ch {
            case "×", "·", "⋅", "∙", "✕", "∗": out.append("*")
            case "÷", "∕", "⁄": out.append("/")
            case "−", "–", "—", "‐": out.append("-")
            case "π", "𝜋": out += "pi"
            case "∛": out += "cbrt"
            case "√": out.append("√")
            case "₀"..."₉":
                let v = ch.unicodeScalars.first!.value - 0x2080
                out += "_\(v)"
            case "\u{00A0}", "\t", "\n": out.append(" ")
            case "≡": out.append("=")
            default: out.append(ch)
            }
        }
        if inSuperscript { out += ")" }
        return out
    }

    private static func superscriptDigit(_ ch: Character) -> String? {
        switch ch {
        case "⁰": return "0"
        case "¹": return "1"
        case "²": return "2"
        case "³": return "3"
        case "⁴": return "4"
        case "⁵": return "5"
        case "⁶": return "6"
        case "⁷": return "7"
        case "⁸": return "8"
        case "⁹": return "9"
        case "⁻": return "-"
        default: return nil
        }
    }

    static let operatorChars: Set<Character> = ["+", "-", "*", "/", "^", "!", "%", "°", "=", ",", "(", ")", "|", "√", "[", "]", ";", "<", ">"]

    static func isIdentStart(_ c: Character) -> Bool {
        c.isLetter && c != "°"
    }

    public static func tokenize(_ source: String) throws -> [Token] {
        let chars = Array(normalize(source))
        var tokens: [Token] = []
        var i = 0
        var sawSpace = false
        while i < chars.count {
            let c = chars[i]
            if c == " " { sawSpace = true; i += 1; continue }
            let start = i
            if c.isASCII && (c.isNumber || (c == "." && i + 1 < chars.count && chars[i + 1].isNumber)) {
                var text = ""
                var seenDot = false
                while i < chars.count, chars[i].isASCII, chars[i].isNumber || (chars[i] == "." && !seenDot) {
                    if chars[i] == "." {
                        // "2." followed by a non-digit still counts as 2.
                        seenDot = true
                    }
                    text.append(chars[i])
                    i += 1
                }
                // Scientific notation: 2e5, 2E-3, 1.5e+2 (only when digits follow).
                if i < chars.count, chars[i] == "e" || chars[i] == "E" {
                    var j = i + 1
                    var expText = "e"
                    if j < chars.count, chars[j] == "+" || chars[j] == "-" { expText.append(chars[j]); j += 1 }
                    if j < chars.count, chars[j].isASCII, chars[j].isNumber {
                        while j < chars.count, chars[j].isASCII, chars[j].isNumber { expText.append(chars[j]); j += 1 }
                        // Do not swallow "2e" followed by letters like "2exp".
                        if !(j < chars.count && isIdentStart(chars[j])) {
                            text += expText
                            i = j
                        }
                    }
                }
                if text.hasSuffix(".") { text.removeLast() }
                tokens.append(Token(kind: .number(text), range: start..<i, spaceBefore: sawSpace))
            } else if isIdentStart(c) {
                var text = ""
                while i < chars.count, isIdentStart(chars[i]) {
                    text.append(chars[i])
                    i += 1
                }
                // Subscript: x_1, v_0, log_2, x_max
                if i < chars.count, chars[i] == "_" {
                    var j = i + 1
                    var sub = ""
                    // A subscript is all digits (v_0, x_12) or all letters (x_max), not mixed,
                    // so "v_0t" reads as v_0·t.
                    let digitRun = j < chars.count && chars[j].isASCII && chars[j].isNumber
                    while j < chars.count, digitRun ? (chars[j].isASCII && chars[j].isNumber) : chars[j].isLetter {
                        sub.append(chars[j])
                        j += 1
                    }
                    if !sub.isEmpty {
                        text += "_" + sub
                        i = j
                    }
                }
                tokens.append(Token(kind: .identifier(text), range: start..<i, spaceBefore: sawSpace))
            } else if operatorChars.contains(c) {
                tokens.append(Token(kind: .op(c), range: start..<(i + 1), spaceBefore: sawSpace))
                i += 1
            } else {
                throw MathError.syntax("unexpected character '\(c)'")
            }
            sawSpace = false
            if tokens.count > maxTokens { throw MathError.tooComplex }
        }
        tokens.append(Token(kind: .end, range: chars.count..<chars.count, spaceBefore: sawSpace))
        return tokens
    }
}
