import Foundation
import MathEngine
import InkRecognition

public let currentFormatVersion = 1

public struct PaperStyle: Codable, Hashable, Sendable {
    public enum Kind: String, Codable, CaseIterable, Sendable {
        case blank, ruled, engineering, dotGrid, graph
    }
    public var kind: Kind
    /// Grid or line spacing in points.
    public var spacing: Double
    public var dark: Bool

    public init(kind: Kind = .engineering, spacing: Double = 24, dark: Bool = false) {
        self.kind = kind
        self.spacing = spacing
        self.dark = dark
    }

    public static let `default` = PaperStyle()
}

public struct PageSize: Codable, Hashable, Sendable {
    public var width: Double
    public var height: Double
    public init(width: Double, height: Double) { self.width = width; self.height = height }
    /// US Letter proportions at 96 points per inch.
    public static let letter = PageSize(width: 816, height: 1056)
}

public enum VariableScope: String, Codable, Sendable { case page, notebook }

public struct NotebookSettings: Codable, Hashable, Sendable {
    public var math: MathSettings
    public var format: FormatSettings
    public var variableScope: VariableScope
    /// Recognize automatically after writing "=" (otherwise only on Calculate).
    public var autoCalculate: Bool
    /// Hex color for generated answers; nil = default accent.
    public var answerColorHex: String?

    public init(math: MathSettings = .default, format: FormatSettings = .default,
                variableScope: VariableScope = .page, autoCalculate: Bool = true, answerColorHex: String? = nil) {
        self.math = math
        self.format = format
        self.variableScope = variableScope
        self.autoCalculate = autoCalculate
        self.answerColorHex = answerColorHex
    }
}

public struct NotebookMetadata: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var title: String
    public var createdAt: Date
    public var modifiedAt: Date
    public var lastOpenedAt: Date?
    public var folderID: UUID?
    public var isFavorite: Bool
    public var pageIDs: [UUID]
    public var defaultPaper: PaperStyle
    public var pageSize: PageSize
    public var settings: NotebookSettings
    /// Plain text per page (recognized math and text boxes), for search.
    public var pageText: [UUID: String]
    public var formatVersion: Int

    public init(id: UUID = UUID(), title: String, folderID: UUID? = nil, paper: PaperStyle = .default,
                pageSize: PageSize = .letter, now: Date = Date()) {
        self.id = id
        self.title = title
        self.createdAt = now
        self.modifiedAt = now
        self.lastOpenedAt = nil
        self.folderID = folderID
        self.isFavorite = false
        self.pageIDs = []
        self.defaultPaper = paper
        self.pageSize = pageSize
        self.settings = NotebookSettings()
        self.pageText = [:]
        self.formatVersion = currentFormatVersion
    }
}

/// A recognized (or typed) math expression placed on a page.
public struct ExpressionRecord: Codable, Hashable, Sendable, Identifiable {
    public enum Source: String, Codable, Sendable { case handwriting, typed }

    public var id: UUID
    public var source: Source
    /// PencilKit strokes it was recognized from (empty for typed).
    public var strokeKeys: [String]
    public var bounds: InkRect
    /// Where the answer is anchored (right of the "="), before user offset.
    public var anchor: InkRect
    public var recognizedText: String
    /// The user's correction, replacing recognizedText while the strokes are unchanged.
    public var correctedText: String?
    public var confidence: Double
    /// User confirmed a low-confidence recognition.
    public var confirmed: Bool
    public var answerOffsetX: Double
    public var answerOffsetY: Double
    public var isHidden: Bool
    /// Last displayed result (shown immediately on load, then recomputed).
    public var lastResult: String?
    public var lineHeight: Double
    /// Created by selecting strokes and tapping Calculate (no "=" needed).
    public var fromSelection: Bool

    public init(id: UUID = UUID(), source: Source, strokeKeys: [String], bounds: InkRect, anchor: InkRect,
                recognizedText: String, confidence: Double, lineHeight: Double) {
        self.id = id
        self.source = source
        self.strokeKeys = strokeKeys
        self.bounds = bounds
        self.anchor = anchor
        self.recognizedText = recognizedText
        self.correctedText = nil
        self.confidence = confidence
        self.confirmed = false
        self.answerOffsetX = 0
        self.answerOffsetY = 0
        self.isHidden = false
        self.lastResult = nil
        self.lineHeight = lineHeight
        self.fromSelection = false
    }

    /// The text that is parsed: the correction if any, else the recognized text.
    public var effectiveText: String { correctedText ?? recognizedText }
}

public struct TextBox: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var frame: InkRect
    public var text: String
    public var fontSize: Double
    /// A typed math line that takes part in the page's calculations.
    public var isMath: Bool
    /// A generated answer converted into a permanent annotation.
    public var isConvertedAnswer: Bool

    public init(id: UUID = UUID(), frame: InkRect, text: String, fontSize: Double = 18, isMath: Bool = false, isConvertedAnswer: Bool = false) {
        self.id = id
        self.frame = frame
        self.text = text
        self.fontSize = fontSize
        self.isMath = isMath
        self.isConvertedAnswer = isConvertedAnswer
    }
}

public struct ImageItem: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var frame: InkRect
    /// File name in the notebook's assets folder.
    public var assetName: String
    public init(id: UUID = UUID(), frame: InkRect, assetName: String) {
        self.id = id
        self.frame = frame
        self.assetName = assetName
    }
}

public struct GraphFunction: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    /// e.g. "y = x² - 4", "f(x) = 2x + 3", "sin(x)"
    public var text: String
    public var colorHex: String
    public var isVisible: Bool
    public init(id: UUID = UUID(), text: String, colorHex: String, isVisible: Bool = true) {
        self.id = id
        self.text = text
        self.colorHex = colorHex
        self.isVisible = isVisible
    }
}

public struct GraphViewport: Codable, Hashable, Sendable {
    public var xMin: Double, xMax: Double, yMin: Double, yMax: Double
    public init(xMin: Double = -10, xMax: Double = 10, yMin: Double = -10, yMax: Double = 10) {
        self.xMin = xMin; self.xMax = xMax; self.yMin = yMin; self.yMax = yMax
    }
}

public struct GraphItem: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var frame: InkRect
    public var functions: [GraphFunction]
    public var viewport: GraphViewport
    public var showGrid: Bool
    /// Slider values for free parameters (e.g. a in y = a x²).
    public var parameters: [String: Double]

    public init(id: UUID = UUID(), frame: InkRect, functions: [GraphFunction], viewport: GraphViewport = GraphViewport()) {
        self.id = id
        self.frame = frame
        self.functions = functions
        self.viewport = viewport
        self.showGrid = true
        self.parameters = [:]
    }
}

public struct PageModel: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var paper: PaperStyle
    public var size: PageSize
    public var expressions: [ExpressionRecord]
    public var textBoxes: [TextBox]
    public var images: [ImageItem]
    public var graphs: [GraphItem]
    public var formatVersion: Int

    public init(id: UUID = UUID(), paper: PaperStyle, size: PageSize) {
        self.id = id
        self.paper = paper
        self.size = size
        self.expressions = []
        self.textBoxes = []
        self.images = []
        self.graphs = []
        self.formatVersion = currentFormatVersion
    }

    /// Searchable plain text.
    public var searchText: String {
        (expressions.map(\.effectiveText) + textBoxes.map(\.text)).joined(separator: "\n")
    }
}

public struct Folder: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var name: String
    public var parentID: UUID?
    public init(id: UUID = UUID(), name: String, parentID: UUID? = nil) {
        self.id = id
        self.name = name
        self.parentID = parentID
    }
}

public struct NotebookSummary: Codable, Hashable, Sendable, Identifiable {
    public var id: UUID
    public var title: String
    public var folderID: UUID?
    public var isFavorite: Bool
    public var createdAt: Date
    public var modifiedAt: Date
    public var lastOpenedAt: Date?
    public var pageCount: Int

    init(_ m: NotebookMetadata) {
        id = m.id
        title = m.title
        folderID = m.folderID
        isFavorite = m.isFavorite
        createdAt = m.createdAt
        modifiedAt = m.modifiedAt
        lastOpenedAt = m.lastOpenedAt
        pageCount = m.pageIDs.count
    }
}

public struct LibraryIndex: Codable, Hashable, Sendable {
    public var folders: [Folder]
    public var notebooks: [NotebookSummary]
    public var formatVersion: Int
    public init(folders: [Folder] = [], notebooks: [NotebookSummary] = []) {
        self.folders = folders
        self.notebooks = notebooks
        self.formatVersion = currentFormatVersion
    }

    public var recent: [NotebookSummary] {
        notebooks.filter { $0.lastOpenedAt != nil }.sorted { $0.lastOpenedAt! > $1.lastOpenedAt! }
    }
}
