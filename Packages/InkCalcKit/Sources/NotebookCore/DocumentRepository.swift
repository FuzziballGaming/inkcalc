import Foundation

public enum RepositoryError: Error, Equatable, CustomStringConvertible {
    case notFound(String)
    case corrupted(String)
    case invalidArchive(String)

    public var description: String {
        switch self {
        case .notFound(let s): return "Not found: \(s)"
        case .corrupted(let s): return "Damaged file: \(s)"
        case .invalidArchive(let s): return "Not an InkCalc notebook: \(s)"
        }
    }
}

/// A loaded page: its model plus the opaque PencilKit drawing bytes.
public struct PageContent: Sendable {
    public var model: PageModel
    public var drawing: Data
    /// True if the page was restored from a backup or rebuilt after damage.
    public var recovered: Bool
}

/// Storage for notebooks. The app uses `FileDocumentRepository`; tests can
/// use the same class with a temporary directory.
public protocol DocumentRepository: AnyObject, Sendable {
    func loadLibrary() throws -> LibraryIndex
    func saveLibrary(_ index: LibraryIndex) throws

    func createNotebook(title: String, folderID: UUID?, paper: PaperStyle) throws -> NotebookMetadata
    func loadNotebook(_ id: UUID) throws -> NotebookMetadata
    func saveNotebook(_ m: NotebookMetadata) throws
    func deleteNotebook(_ id: UUID) throws
    func duplicateNotebook(_ id: UUID) throws -> NotebookMetadata

    func loadPage(notebook: UUID, page: UUID) throws -> PageContent
    func savePage(notebook: UUID, model: PageModel, drawing: Data?) throws
    func addPage(to notebook: UUID, after: UUID?) throws -> (NotebookMetadata, PageModel)
    func deletePage(_ page: UUID, from notebook: UUID) throws -> NotebookMetadata
    func duplicatePage(_ page: UUID, in notebook: UUID) throws -> (NotebookMetadata, PageModel)
    func movePage(in notebook: UUID, from: Int, to: Int) throws -> NotebookMetadata

    func saveThumbnail(_ png: Data, notebook: UUID) throws
    func thumbnail(notebook: UUID) -> Data?
    func saveAsset(_ data: Data, notebook: UUID, name: String) throws
    func asset(notebook: UUID, name: String) -> Data?

    func exportNotebook(_ id: UUID) throws -> Data
    func importNotebook(_ data: Data) throws -> NotebookMetadata
    func search(_ query: String) throws -> [NotebookSummary]
}

/// File-based repository.
///
/// Layout under `root`:
///   library.json
///   Notebooks/<id>/notebook.json
///   Notebooks/<id>/pages/<page>.json and <page>.drawing
///   Notebooks/<id>/thumbnail.png
///   Notebooks/<id>/assets/<name>
///
/// Every JSON/drawing write is atomic and keeps the previous version as
/// `<file>.bak`. Reads fall back to the backup when the main file is
/// damaged; the library index is rebuilt from notebook folders if needed.
public final class FileDocumentRepository: DocumentRepository, @unchecked Sendable {
    public let root: URL
    private let fm = FileManager.default
    private let lock = NSRecursiveLock()
    private let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.outputFormatting = [.sortedKeys]
        e.dateEncodingStrategy = .iso8601
        return e
    }()
    private let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }()

    public init(root: URL) throws {
        self.root = root
        try fm.createDirectory(at: notebooksDir, withIntermediateDirectories: true)
    }

    var notebooksDir: URL { root.appendingPathComponent("Notebooks", isDirectory: true) }
    func notebookDir(_ id: UUID) -> URL { notebooksDir.appendingPathComponent(id.uuidString, isDirectory: true) }
    func pagesDir(_ id: UUID) -> URL { notebookDir(id).appendingPathComponent("pages", isDirectory: true) }
    var libraryURL: URL { root.appendingPathComponent("library.json") }

    // MARK: Safe IO

    func writeSafely(_ data: Data, to url: URL) throws {
        if fm.fileExists(atPath: url.path) {
            let bak = url.appendingPathExtension("bak")
            try? fm.removeItem(at: bak)
            try? fm.copyItem(at: url, to: bak)
        }
        try data.write(to: url, options: safeWriteOptions)
    }

    func readJSON<T: Decodable>(_ type: T.Type, at url: URL) throws -> (T, recovered: Bool) {
        if let d = try? Data(contentsOf: url), let v = try? decoder.decode(T.self, from: d) { return (v, false) }
        let bak = url.appendingPathExtension("bak")
        if let d = try? Data(contentsOf: bak), let v = try? decoder.decode(T.self, from: d) { return (v, true) }
        if !fm.fileExists(atPath: url.path) { throw RepositoryError.notFound(url.lastPathComponent) }
        throw RepositoryError.corrupted(url.lastPathComponent)
    }

    // MARK: Library

    public func loadLibrary() throws -> LibraryIndex {
        lock.lock(); defer { lock.unlock() }
        if let (index, _) = try? readJSON(LibraryIndex.self, at: libraryURL) {
            // Drop entries whose folders vanished.
            let present = Set((try? fm.contentsOfDirectory(atPath: notebooksDir.path)) ?? [])
            var idx = index
            idx.notebooks.removeAll { !present.contains($0.id.uuidString) }
            return idx
        }
        return try rebuildLibrary()
    }

    /// Reconstructs the index by scanning notebook folders (crash recovery).
    func rebuildLibrary() throws -> LibraryIndex {
        var idx = LibraryIndex()
        if let (old, _) = try? readJSON(LibraryIndex.self, at: libraryURL.appendingPathExtension("bak")) {
            idx.folders = old.folders
        }
        for name in (try? fm.contentsOfDirectory(atPath: notebooksDir.path)) ?? [] {
            guard let id = UUID(uuidString: name), let m = try? loadNotebook(id) else { continue }
            idx.notebooks.append(NotebookSummary(m))
        }
        try saveLibrary(idx)
        return idx
    }

    public func saveLibrary(_ index: LibraryIndex) throws {
        lock.lock(); defer { lock.unlock() }
        try writeSafely(try encoder.encode(index), to: libraryURL)
    }

    private func updateSummary(_ m: NotebookMetadata) throws {
        var idx = try loadLibrary()
        if let i = idx.notebooks.firstIndex(where: { $0.id == m.id }) {
            idx.notebooks[i] = NotebookSummary(m)
        } else {
            idx.notebooks.append(NotebookSummary(m))
        }
        try saveLibrary(idx)
    }

    // MARK: Notebooks

    public func createNotebook(title: String, folderID: UUID?, paper: PaperStyle) throws -> NotebookMetadata {
        lock.lock(); defer { lock.unlock() }
        var m = NotebookMetadata(title: title, folderID: folderID, paper: paper)
        try fm.createDirectory(at: pagesDir(m.id), withIntermediateDirectories: true)
        let page = PageModel(paper: paper, size: m.pageSize)
        m.pageIDs = [page.id]
        try writeSafely(try encoder.encode(page), to: pagesDir(m.id).appendingPathComponent("\(page.id).json"))
        try saveNotebook(m)
        return m
    }

    public func loadNotebook(_ id: UUID) throws -> NotebookMetadata {
        lock.lock(); defer { lock.unlock() }
        let url = notebookDir(id).appendingPathComponent("notebook.json")
        do {
            return try readJSON(NotebookMetadata.self, at: url).0
        } catch RepositoryError.corrupted {
            // Rebuild minimal metadata from the pages on disk.
            var m = NotebookMetadata(id: id, title: "Recovered notebook")
            let pages = ((try? fm.contentsOfDirectory(atPath: pagesDir(id).path)) ?? [])
                .filter { $0.hasSuffix(".json") }.compactMap { UUID(uuidString: String($0.dropLast(5))) }
            m.pageIDs = pages.sorted { $0.uuidString < $1.uuidString }
            try saveNotebook(m)
            return m
        }
    }

    public func saveNotebook(_ m: NotebookMetadata) throws {
        lock.lock(); defer { lock.unlock() }
        try fm.createDirectory(at: pagesDir(m.id), withIntermediateDirectories: true)
        try writeSafely(try encoder.encode(m), to: notebookDir(m.id).appendingPathComponent("notebook.json"))
        try updateSummary(m)
    }

    public func deleteNotebook(_ id: UUID) throws {
        lock.lock(); defer { lock.unlock() }
        try? fm.removeItem(at: notebookDir(id))
        var idx = try loadLibrary()
        idx.notebooks.removeAll { $0.id == id }
        try saveLibrary(idx)
    }

    public func duplicateNotebook(_ id: UUID) throws -> NotebookMetadata {
        lock.lock(); defer { lock.unlock() }
        let archive = try exportNotebook(id)
        var m = try importNotebook(archive)
        m.title = m.title + " copy"
        try saveNotebook(m)
        return m
    }

    // MARK: Pages

    public func loadPage(notebook: UUID, page: UUID) throws -> PageContent {
        lock.lock(); defer { lock.unlock() }
        let base = pagesDir(notebook)
        let jsonURL = base.appendingPathComponent("\(page).json")
        var recovered = false
        var model: PageModel
        do {
            let r = try readJSON(PageModel.self, at: jsonURL)
            model = r.0
            recovered = r.recovered
        } catch {
            let m = try loadNotebook(notebook)
            model = PageModel(id: page, paper: m.defaultPaper, size: m.pageSize)
            recovered = true
        }
        let drawURL = base.appendingPathComponent("\(page).drawing")
        let drawing = (try? Data(contentsOf: drawURL)) ?? Data()
        return PageContent(model: model, drawing: drawing, recovered: recovered)
    }

    /// Previous drawing bytes, used by the app when the current drawing fails to decode.
    public func backupDrawing(notebook: UUID, page: UUID) -> Data? {
        try? Data(contentsOf: pagesDir(notebook).appendingPathComponent("\(page).drawing.bak"))
    }

    public func savePage(notebook: UUID, model: PageModel, drawing: Data?) throws {
        lock.lock(); defer { lock.unlock() }
        let base = pagesDir(notebook)
        try fm.createDirectory(at: base, withIntermediateDirectories: true)
        if let d = drawing { try writeSafely(d, to: base.appendingPathComponent("\(model.id).drawing")) }
        try writeSafely(try encoder.encode(model), to: base.appendingPathComponent("\(model.id).json"))
        var m = try loadNotebook(notebook)
        m.modifiedAt = Date()
        let text = String(model.searchText.prefix(4000))
        if m.pageText[model.id] != text { m.pageText[model.id] = text }
        try saveNotebook(m)
    }

    public func addPage(to notebook: UUID, after: UUID?) throws -> (NotebookMetadata, PageModel) {
        lock.lock(); defer { lock.unlock() }
        var m = try loadNotebook(notebook)
        let paper = after.flatMap { try? loadPage(notebook: notebook, page: $0).model.paper } ?? m.defaultPaper
        let page = PageModel(paper: paper, size: m.pageSize)
        try writeSafely(try encoder.encode(page), to: pagesDir(notebook).appendingPathComponent("\(page.id).json"))
        if let a = after, let i = m.pageIDs.firstIndex(of: a) { m.pageIDs.insert(page.id, at: i + 1) } else { m.pageIDs.append(page.id) }
        m.modifiedAt = Date()
        try saveNotebook(m)
        return (m, page)
    }

    public func deletePage(_ page: UUID, from notebook: UUID) throws -> NotebookMetadata {
        lock.lock(); defer { lock.unlock() }
        var m = try loadNotebook(notebook)
        m.pageIDs.removeAll { $0 == page }
        m.pageText[page] = nil
        for ext in ["json", "drawing", "json.bak", "drawing.bak"] {
            try? fm.removeItem(at: pagesDir(notebook).appendingPathComponent("\(page).\(ext)"))
        }
        if m.pageIDs.isEmpty {
            let p = PageModel(paper: m.defaultPaper, size: m.pageSize)
            try writeSafely(try encoder.encode(p), to: pagesDir(notebook).appendingPathComponent("\(p.id).json"))
            m.pageIDs = [p.id]
        }
        m.modifiedAt = Date()
        try saveNotebook(m)
        return m
    }

    public func duplicatePage(_ page: UUID, in notebook: UUID) throws -> (NotebookMetadata, PageModel) {
        lock.lock(); defer { lock.unlock() }
        let content = try loadPage(notebook: notebook, page: page)
        var copy = content.model
        copy.id = UUID()
        // New ids so answers and graphs on the copy are independent.
        copy.expressions = copy.expressions.map { var e = $0; e.id = UUID(); return e }
        copy.graphs = copy.graphs.map { var g = $0; g.id = UUID(); return g }
        copy.textBoxes = copy.textBoxes.map { var t = $0; t.id = UUID(); return t }
        var m = try loadNotebook(notebook)
        try savePage(notebook: notebook, model: copy, drawing: content.drawing)
        m = try loadNotebook(notebook)
        if let i = m.pageIDs.firstIndex(of: page) { m.pageIDs.insert(copy.id, at: i + 1) } else { m.pageIDs.append(copy.id) }
        try saveNotebook(m)
        return (m, copy)
    }

    public func movePage(in notebook: UUID, from: Int, to: Int) throws -> NotebookMetadata {
        lock.lock(); defer { lock.unlock() }
        var m = try loadNotebook(notebook)
        guard m.pageIDs.indices.contains(from), to >= 0, to < m.pageIDs.count else { return m }
        let p = m.pageIDs.remove(at: from)
        m.pageIDs.insert(p, at: to)
        try saveNotebook(m)
        return m
    }

    // MARK: Thumbnails and assets

    public func saveThumbnail(_ png: Data, notebook: UUID) throws {
        try png.write(to: notebookDir(notebook).appendingPathComponent("thumbnail.png"), options: safeWriteOptions)
    }

    public func thumbnail(notebook: UUID) -> Data? {
        try? Data(contentsOf: notebookDir(notebook).appendingPathComponent("thumbnail.png"))
    }

    public func saveAsset(_ data: Data, notebook: UUID, name: String) throws {
        let dir = notebookDir(notebook).appendingPathComponent("assets", isDirectory: true)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        try data.write(to: dir.appendingPathComponent(name), options: safeWriteOptions)
    }

    public func asset(notebook: UUID, name: String) -> Data? {
        try? Data(contentsOf: notebookDir(notebook).appendingPathComponent("assets").appendingPathComponent(name))
    }

    // MARK: Import / export

    struct Archive: Codable {
        struct Page: Codable { var model: PageModel; var drawing: Data }
        var format: String
        var version: Int
        var metadata: NotebookMetadata
        var pages: [Page]
        var assets: [String: Data]
    }

    public func exportNotebook(_ id: UUID) throws -> Data {
        lock.lock(); defer { lock.unlock() }
        let m = try loadNotebook(id)
        var pages: [Archive.Page] = []
        for p in m.pageIDs {
            let c = try loadPage(notebook: id, page: p)
            pages.append(.init(model: c.model, drawing: c.drawing))
        }
        var assets: [String: Data] = [:]
        let dir = notebookDir(id).appendingPathComponent("assets")
        for name in (try? fm.contentsOfDirectory(atPath: dir.path)) ?? [] {
            assets[name] = try? Data(contentsOf: dir.appendingPathComponent(name))
        }
        return try encoder.encode(Archive(format: "inkcalc-notebook", version: currentFormatVersion,
                                          metadata: m, pages: pages, assets: assets))
    }

    public func importNotebook(_ data: Data) throws -> NotebookMetadata {
        lock.lock(); defer { lock.unlock() }
        guard let a = try? decoder.decode(Archive.self, from: data), a.format == "inkcalc-notebook" else {
            throw RepositoryError.invalidArchive("unrecognized file")
        }
        guard a.version <= currentFormatVersion else { throw RepositoryError.invalidArchive("made by a newer version") }
        var m = a.metadata
        m.id = UUID()                       // never collide with an existing notebook
        m.lastOpenedAt = nil
        var idMap: [UUID: UUID] = [:]
        try fm.createDirectory(at: pagesDir(m.id), withIntermediateDirectories: true)
        for p in a.pages {
            var model = p.model
            let newID = UUID()
            idMap[model.id] = newID
            model.id = newID
            let base = pagesDir(m.id)
            try writeSafely(p.drawing, to: base.appendingPathComponent("\(newID).drawing"))
            try writeSafely(try encoder.encode(model), to: base.appendingPathComponent("\(newID).json"))
        }
        m.pageIDs = m.pageIDs.compactMap { idMap[$0] }
        m.pageText = Dictionary(uniqueKeysWithValues: m.pageText.compactMap { k, v in idMap[k].map { ($0, v) } })
        for (name, d) in a.assets where !name.contains("/") && !name.hasPrefix(".") {
            try saveAsset(d, notebook: m.id, name: name)
        }
        try saveNotebook(m)
        return m
    }

    public func search(_ query: String) throws -> [NotebookSummary] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        let idx = try loadLibrary()
        guard !q.isEmpty else { return idx.notebooks }
        return idx.notebooks.filter { s in
            if s.title.lowercased().contains(q) { return true }
            guard let m = try? loadNotebook(s.id) else { return false }
            return m.pageText.values.contains { $0.lowercased().contains(q) }
        }
    }

    // MARK: Folders

    public func createFolder(_ name: String, parent: UUID? = nil) throws -> Folder {
        var idx = try loadLibrary()
        let f = Folder(name: name, parentID: parent)
        idx.folders.append(f)
        try saveLibrary(idx)
        return f
    }

    public func deleteFolder(_ id: UUID) throws {
        var idx = try loadLibrary()
        // Notebooks in a deleted folder move to the top level; nothing is lost.
        let children = idx.folders.filter { $0.parentID == id }.map(\.id)
        idx.folders.removeAll { $0.id == id }
        try saveLibrary(idx)
        for c in children { try deleteFolder(c) }
        for s in try loadLibrary().notebooks where s.folderID == id {
            var m = try loadNotebook(s.id)
            m.folderID = nil
            try saveNotebook(m)
        }
    }

    public func renameFolder(_ id: UUID, to name: String) throws {
        var idx = try loadLibrary()
        if let i = idx.folders.firstIndex(where: { $0.id == id }) { idx.folders[i].name = name }
        try saveLibrary(idx)
    }
}

/// Atomic writes everywhere the platform supports them. WASI (the browser
/// playground) has no temporary files, so it falls back to a plain write.
#if os(WASI)
let safeWriteOptions: Data.WritingOptions = []
#else
let safeWriteOptions: Data.WritingOptions = .atomic
#endif
