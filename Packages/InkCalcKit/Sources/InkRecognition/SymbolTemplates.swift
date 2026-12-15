import Foundation

/// Symbol labels the recognizer can emit. Raw values are the text placed in
/// the linear expression handed to the math parser.
public enum SymbolLabel: String, CaseIterable, Codable, Sendable {
    case d0 = "0", d1 = "1", d2 = "2", d3 = "3", d4 = "4", d5 = "5", d6 = "6", d7 = "7", d8 = "8", d9 = "9"
    case plus = "+", minus = "-", times = "×", divide = "÷", slash = "/", equals = "="
    case lparen = "(", rparen = ")", dot = ".", comma = ","
    case x = "x", y = "y", z = "z", a = "a", b = "b", c = "c"
    case pi = "π", sqrt = "√", caret = "^"

    public var isDigit: Bool { rawValue.count == 1 && rawValue.first!.isNumber }
    public var isLetter: Bool { [.x, .y, .z, .a, .b, .c].contains(self) }
    public var isOperand: Bool { isDigit || isLetter || self == .pi }
}

/// A template: a label plus normalized example ink. Built-in templates are
/// hand-authored geometric prototypes (see ARCHITECTURE.md). They are
/// not learned from a dataset. User samples (personalization) are
/// stored the same way and take priority.
public struct SymbolTemplate: Sendable, Hashable {
    public var label: SymbolLabel
    public var cloud: PointCloud
    public var isUserSample: Bool
    public var variant: String
    /// Original strokes in template coordinates (unit box, y down).
    public var rawStrokes: [[InkPoint]]

    public init(label: SymbolLabel, strokes: [[(Double, Double)]], variant: String = "", isUserSample: Bool = false) {
        self.label = label
        self.cloud = PointCloud(strokes: strokes)
        self.rawStrokes = strokes.map { $0.map { InkPoint(x: $0.0, y: $0.1) } }
        self.isUserSample = isUserSample
        self.variant = variant
    }

    public static func == (a: SymbolTemplate, b: SymbolTemplate) -> Bool {
        a.label == b.label && a.variant == b.variant && a.isUserSample == b.isUserSample && a.cloud == b.cloud
    }
    public func hash(into h: inout Hasher) { h.combine(label); h.combine(variant) }
}

// MARK: - Drawing DSL (unit box, y down; angles in degrees, 0 = right, 90 = down)

enum Pen {
    static func line(_ pts: (Double, Double)...) -> [(Double, Double)] {
        var out: [(Double, Double)] = []
        for i in 1..<pts.count {
            let a = pts[i - 1], b = pts[i]
            let steps = 12
            for s in 0..<steps {
                let t = Double(s) / Double(steps)
                out.append((a.0 + (b.0 - a.0) * t, a.1 + (b.1 - a.1) * t))
            }
        }
        out.append(pts[pts.count - 1])
        return out
    }

    static func arc(_ cx: Double, _ cy: Double, _ rx: Double, _ ry: Double, from a0: Double, to a1: Double) -> [(Double, Double)] {
        let steps = max(8, Int(abs(a1 - a0) / 8))
        return (0...steps).map { s in
            let a = (a0 + (a1 - a0) * Double(s) / Double(steps)) * Double.pi / 180
            return (cx + rx * cos(a), cy + ry * sin(a))
        }
    }

    static func curve(_ f: (Double) -> (Double, Double), steps: Int = 48) -> [(Double, Double)] {
        (0...steps).map { f(Double($0) / Double(steps)) }
    }
}

public enum BuiltinTemplates {
    public static let all: [SymbolTemplate] = make()

    // swiftlint:disable:next function_body_length
    static func make() -> [SymbolTemplate] {
        var t: [SymbolTemplate] = []
        func add(_ l: SymbolLabel, _ v: String, _ strokes: [[(Double, Double)]]) {
            t.append(SymbolTemplate(label: l, strokes: strokes, variant: v))
        }
        // 0
        add(.d0, "oval", [Pen.arc(0.3, 0.5, 0.28, 0.5, from: -90, to: -450)])
        add(.d0, "oval-cw", [Pen.arc(0.3, 0.5, 0.28, 0.5, from: -90, to: 270)])
        add(.d0, "round", [Pen.arc(0.4, 0.5, 0.4, 0.5, from: -80, to: -440)])
        // 1
        add(.d1, "bar", [Pen.line((0.3, 0), (0.3, 1))])
        add(.d1, "slant", [Pen.line((0.36, 0), (0.24, 1))])
        add(.d1, "flag", [Pen.line((0.1, 0.22), (0.32, 0), (0.32, 1))])
        add(.d1, "flag-base", [Pen.line((0.1, 0.22), (0.32, 0), (0.32, 1)), Pen.line((0.08, 1), (0.56, 1))])
        // 2
        add(.d2, "classic", [Pen.arc(0.3, 0.28, 0.27, 0.27, from: 190, to: 380) + Pen.line((0.53, 0.37), (0.02, 1), (0.6, 1))])
        add(.d2, "loop", [Pen.arc(0.3, 0.27, 0.26, 0.26, from: 200, to: 390) + Pen.line((0.55, 0.36), (0.05, 0.98)) +
            Pen.arc(0.12, 0.9, 0.08, 0.08, from: 90, to: -90) + Pen.line((0.12, 0.82), (0.62, 1))])
        add(.d2, "z-like", [Pen.line((0.02, 0.1), (0.3, 0), (0.55, 0.15), (0.02, 1), (0.6, 1))])
        // 3
        add(.d3, "round", [Pen.arc(0.3, 0.25, 0.25, 0.25, from: 200, to: 450) + Pen.arc(0.3, 0.74, 0.28, 0.26, from: 270, to: 520)])
        add(.d3, "flat-top", [Pen.line((0.05, 0), (0.55, 0), (0.25, 0.42)) + Pen.arc(0.3, 0.72, 0.28, 0.28, from: 250, to: 520)])
        // 4
        add(.d4, "open-2", [Pen.line((0.42, 0), (0.02, 0.64), (0.62, 0.64)), Pen.line((0.45, 0.25), (0.45, 1))])
        add(.d4, "open-tall", [Pen.line((0.42, 0), (0.02, 0.64), (0.62, 0.64)), Pen.line((0.45, 0), (0.45, 1))])
        add(.d4, "square-2", [Pen.line((0.05, 0), (0.05, 0.6), (0.62, 0.6)), Pen.line((0.48, 0.02), (0.48, 1))])
        add(.d4, "one-stroke", [Pen.line((0.4, 0), (0.02, 0.62), (0.62, 0.62), (0.47, 0.6), (0.47, 0.3), (0.47, 1))])
        // 5
        add(.d5, "two-stroke", [Pen.line((0.1, 0), (0.07, 0.45)) + Pen.arc(0.3, 0.68, 0.27, 0.31, from: 235, to: 520),
                                Pen.line((0.1, 0), (0.58, 0))])
        add(.d5, "one-stroke", [Pen.line((0.58, 0), (0.1, 0), (0.07, 0.45)) + Pen.arc(0.3, 0.68, 0.27, 0.31, from: 235, to: 520)])
        // 6
        add(.d6, "classic", [Pen.arc(0.55, 0.65, 0.5, 0.63, from: 262, to: 180) + Pen.arc(0.3, 0.72, 0.25, 0.27, from: 180, to: -180)])
        add(.d6, "straight", [Pen.line((0.45, 0), (0.08, 0.6)) + Pen.arc(0.3, 0.74, 0.24, 0.25, from: 210, to: -150)])
        // 7
        add(.d7, "plain", [Pen.line((0, 0), (0.6, 0), (0.2, 1))])
        add(.d7, "crossed", [Pen.line((0, 0), (0.6, 0), (0.2, 1)), Pen.line((0.15, 0.5), (0.52, 0.5))])
        add(.d7, "two-stroke", [Pen.line((0, 0), (0.6, 0)), Pen.line((0.6, 0), (0.2, 1))])
        // 8
        add(.d8, "single", [Pen.curve { s in
            let a = s * 2 * Double.pi
            return (0.3 + 0.26 * sin(2 * a) * -1, 0.5 - 0.5 * cos(a))
        }])
        add(.d8, "single-mirror", [Pen.curve { s in
            let a = s * 2 * Double.pi
            return (0.3 + 0.26 * sin(2 * a), 0.5 - 0.5 * cos(a))
        }])
        add(.d8, "two-loops", [Pen.arc(0.3, 0.25, 0.22, 0.25, from: 90, to: 450), Pen.arc(0.3, 0.74, 0.27, 0.26, from: -90, to: 270)])
        // 9
        add(.d9, "classic", [Pen.arc(0.3, 0.27, 0.26, 0.27, from: 0, to: -360) + Pen.line((0.56, 0.27), (0.5, 1))])
        add(.d9, "curl", [Pen.arc(0.3, 0.27, 0.26, 0.27, from: 0, to: -360) + Pen.line((0.56, 0.27), (0.52, 0.8)) +
            Pen.arc(0.35, 0.8, 0.17, 0.2, from: 0, to: 140)])
        // Operators
        add(.plus, "plus", [Pen.line((0.3, 0), (0.3, 0.6)), Pen.line((0, 0.3), (0.6, 0.3))])
        add(.plus, "plus-h-first", [Pen.line((0, 0.3), (0.6, 0.3)), Pen.line((0.3, 0), (0.3, 0.6))])
        add(.minus, "dash", [Pen.line((0, 0.5), (0.6, 0.5))])
        add(.times, "cross", [Pen.line((0, 0), (0.5, 0.5)), Pen.line((0.5, 0), (0, 0.5))])
        add(.slash, "slash", [Pen.line((0.5, 0), (0, 1))])
        add(.equals, "two-bars", [Pen.line((0, 0), (0.6, 0)), Pen.line((0, 0.3), (0.6, 0.3))])
        add(.lparen, "paren", [Pen.arc(0.55, 0.5, 0.5, 0.55, from: 240, to: 120)])
        add(.lparen, "paren-tight", [Pen.arc(0.4, 0.5, 0.35, 0.52, from: 250, to: 110)])
        add(.rparen, "paren", [Pen.arc(-0.25, 0.5, 0.5, 0.55, from: -60, to: 60)])
        add(.rparen, "paren-tight", [Pen.arc(-0.2, 0.5, 0.35, 0.52, from: -70, to: 70)])
        add(.sqrt, "with-tick", [Pen.line((0, 0.62), (0.12, 0.52), (0.32, 1), (0.52, 0), (1.3, 0))])
        add(.sqrt, "no-tick", [Pen.line((0.05, 0.55), (0.3, 1), (0.5, 0), (1.3, 0))])
        add(.sqrt, "check-only", [Pen.line((0, 0.62), (0.12, 0.52), (0.32, 1), (0.55, 0))])
        add(.caret, "caret", [Pen.line((0, 0.5), (0.25, 0), (0.5, 0.5))])
        // Letters
        add(.x, "cross", [Pen.line((0, 0), (0.5, 0.5)), Pen.line((0.5, 0), (0, 0.5))])
        add(.x, "curly", [Pen.arc(0.08, 0.25, 0.17, 0.25, from: -90, to: 90), Pen.arc(0.42, 0.25, 0.17, 0.25, from: 270, to: 90)])
        add(.y, "two-stroke", [Pen.line((0, 0), (0.3, 0.5)), Pen.line((0.6, 0), (0.15, 1))])
        add(.y, "one-stroke", [Pen.line((0, 0), (0.12, 0.42)) + Pen.arc(0.28, 0.42, 0.16, 0.1, from: 180, to: 0) +
            Pen.line((0.44, 0.42), (0.56, 0), (0.5, 0.95)) + Pen.arc(0.32, 0.9, 0.18, 0.1, from: 30, to: 170)])
        add(.z, "zed", [Pen.line((0, 0), (0.55, 0), (0, 0.55), (0.6, 0.55))])
        add(.a, "round", [Pen.arc(0.25, 0.5, 0.23, 0.26, from: -10, to: -370) + Pen.line((0.48, 0.24), (0.5, 0.76))])
        add(.a, "typed", [Pen.arc(0.25, 0.6, 0.22, 0.18, from: -10, to: -370) +
            Pen.line((0.47, 0.55), (0.47, 0.35)) + Pen.arc(0.27, 0.35, 0.2, 0.15, from: 0, to: -150)])
        add(.b, "stick-bowl", [Pen.line((0.05, 0), (0.05, 1)) + Pen.arc(0.28, 0.72, 0.23, 0.28, from: 160, to: -190)])
        add(.c, "arc", [Pen.arc(0.35, 0.5, 0.3, 0.5, from: -40, to: -320)])
        add(.pi, "three", [Pen.line((0, 0.1), (0.75, 0.05)), Pen.line((0.22, 0.08), (0.17, 1)), Pen.line((0.52, 0.07), (0.58, 1))])
        add(.pi, "legs-first", [Pen.line((0.22, 0.08), (0.17, 1)), Pen.line((0.52, 0.07), (0.58, 1)), Pen.line((0, 0.1), (0.75, 0.05))])
        add(.pi, "two", [Pen.line((0.17, 1), (0.22, 0.08), (0.75, 0.05)), Pen.line((0.52, 0.07), (0.58, 1))])
        return t
    }
}
