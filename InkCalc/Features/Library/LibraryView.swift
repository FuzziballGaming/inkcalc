import SwiftUI
import UniformTypeIdentifiers
import NotebookCore

extension UTType {
    static let inkcalcNotebook = UTType(exportedAs: "app.inkcalc.notebook")
}

/// Which notebooks the content area shows.
enum LibrarySection: Hashable {
    case all, favorites, recent
    case folder(UUID)
}

struct OpenNotebook: Identifiable, Hashable { let id: UUID }

struct LibraryView: View {
    @EnvironmentObject var env: AppEnvironment
    @State private var section: LibrarySection? = .all
    @State private var search = ""
    @State private var searchResults: [NotebookSummary]?
    @State private var open: OpenNotebook?
    @State private var renaming: NotebookSummary?
    @State private var renameText = ""
    @State private var deleting: NotebookSummary?
    @State private var newFolderPrompt = false
    @State private var newFolderName = ""
    @State private var renamingFolder: Folder?
    @State private var importing = false
    @State private var shareURL: URL?
    @State private var columnVisibility = NavigationSplitViewVisibility.automatic

    var body: some View {
        NavigationSplitView(columnVisibility: $columnVisibility) {
            sidebar
        } detail: {
            content
        }
        .fullScreenCover(item: $open, onDismiss: {
            env.reloadLibrary()
        }) { item in
            NotebookScreen(notebookID: item.id) { open = nil }
                .environmentObject(env)
        }
        .alert("Rename notebook", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("Title", text: $renameText)
            Button("Rename") { rename() }
            Button("Cancel", role: .cancel) { renaming = nil }
        }
        .alert("New folder", isPresented: $newFolderPrompt) {
            TextField("Name", text: $newFolderName)
            Button("Create") {
                let name = newFolderName.trimmingCharacters(in: .whitespaces)
                if !name.isEmpty { env.perform("Creating the folder") { _ = try env.repository.createFolder(name) } }
                newFolderName = ""
            }
            Button("Cancel", role: .cancel) { newFolderName = "" }
        }
        .alert("Rename folder", isPresented: Binding(get: { renamingFolder != nil }, set: { if !$0 { renamingFolder = nil } })) {
            TextField("Name", text: $newFolderName)
            Button("Rename") {
                if let f = renamingFolder { env.perform("Renaming the folder") { try env.repository.renameFolder(f.id, to: newFolderName) } }
                renamingFolder = nil
                newFolderName = ""
            }
            Button("Cancel", role: .cancel) { renamingFolder = nil }
        }
        .confirmationDialog("Delete \"\(deleting?.title ?? "")\"?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), titleVisibility: .visible) {
            Button("Delete Notebook", role: .destructive) {
                if let d = deleting { env.perform("Deleting") { try env.repository.deleteNotebook(d.id) } }
                deleting = nil
            }
        } message: {
            Text("This removes the notebook and its pages from this iPad.")
        }
        .alert("Something went wrong", isPresented: Binding(get: { env.lastError != nil }, set: { if !$0 { env.lastError = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(env.lastError ?? "")
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.inkcalcNotebook, .json, .data]) { result in
            importNotebook(result)
        }
        .sheet(item: Binding(get: { shareURL.map { ShareItem(url: $0) } }, set: { shareURL = $0?.url })) { item in
            ActivityView(items: [item.url])
        }
    }

    // MARK: Sidebar

    private var sidebar: some View {
        List(selection: $section) {
            Section {
                Label("All Notebooks", systemImage: "books.vertical").tag(LibrarySection.all)
                Label("Favorites", systemImage: "star").tag(LibrarySection.favorites)
                Label("Recent", systemImage: "clock").tag(LibrarySection.recent)
            }
            Section("Folders") {
                ForEach(env.library.folders.filter { $0.parentID == nil }) { folder in
                    Label(folder.name, systemImage: "folder")
                        .tag(LibrarySection.folder(folder.id))
                        .contextMenu {
                            Button { newFolderName = folder.name; renamingFolder = folder } label: { Label("Rename", systemImage: "pencil") }
                            Button(role: .destructive) {
                                env.perform("Deleting the folder") { try env.repository.deleteFolder(folder.id) }
                                if section == .folder(folder.id) { section = .all }
                            } label: { Label("Delete Folder", systemImage: "trash") }
                        }
                }
                Button { newFolderPrompt = true } label: { Label("New Folder", systemImage: "folder.badge.plus") }
            }
        }
        .navigationTitle("InkCalc")
    }

    // MARK: Content

    private var visibleNotebooks: [NotebookSummary] {
        if let results = searchResults { return results }
        let all = env.library.notebooks
        switch section ?? .all {
        case .all: return all.sorted { $0.modifiedAt > $1.modifiedAt }
        case .favorites: return all.filter(\.isFavorite).sorted { $0.modifiedAt > $1.modifiedAt }
        case .recent: return Array(env.library.recent.prefix(30))
        case .folder(let id): return all.filter { $0.folderID == id }.sorted { $0.modifiedAt > $1.modifiedAt }
        }
    }

    private var sectionTitle: String {
        switch section ?? .all {
        case .all: return "All Notebooks"
        case .favorites: return "Favorites"
        case .recent: return "Recent"
        case .folder(let id): return env.library.folders.first { $0.id == id }?.name ?? "Folder"
        }
    }

    private var content: some View {
        ScrollView {
            if visibleNotebooks.isEmpty {
                emptyState
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 170, maximum: 230), spacing: 24)], spacing: 28) {
                    ForEach(visibleNotebooks) { nb in
                        Button { openNotebook(nb.id) } label: {
                            NotebookCard(summary: nb, thumbnail: env.thumbnails.image(for: nb.id, repository: env.repository))
                        }
                        .buttonStyle(.plain)
                        .contextMenu { menu(for: nb) }
                    }
                }
                .padding(24)
            }
        }
        .navigationTitle(sectionTitle)
        .searchable(text: $search, prompt: "Search titles and math")
        .onChange(of: search) { q in runSearch(q) }
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Button { importing = true } label: { Label("Import", systemImage: "square.and.arrow.down") }
                Menu {
                    ForEach(PaperStyle.Kind.allCases, id: \.self) { kind in
                        Button(kind.displayName) { createNotebook(kind) }
                    }
                } label: {
                    Label("New Notebook", systemImage: "plus")
                } primaryAction: {
                    createNotebook(.engineering)
                }
            }
        }
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "square.and.pencil").font(.system(size: 40)).foregroundStyle(.secondary)
            Text(searchResults != nil ? "No matches" : "No notebooks here yet").font(.headline)
            if searchResults == nil {
                Button("New Notebook") { createNotebook(.engineering) }.buttonStyle(.borderedProminent)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 120)
    }

    @ViewBuilder
    private func menu(for nb: NotebookSummary) -> some View {
        Button { renameText = nb.title; renaming = nb } label: { Label("Rename", systemImage: "pencil") }
        Button { toggleFavorite(nb) } label: {
            Label(nb.isFavorite ? "Remove from Favorites" : "Add to Favorites", systemImage: nb.isFavorite ? "star.slash" : "star")
        }
        Button {
            env.perform("Duplicating") { _ = try env.repository.duplicateNotebook(nb.id) }
        } label: { Label("Duplicate", systemImage: "plus.square.on.square") }
        Menu {
            Button("No Folder") { move(nb, to: nil) }
            ForEach(env.library.folders) { f in Button(f.name) { move(nb, to: f.id) } }
        } label: { Label("Move to Folder", systemImage: "folder") }
        Button { export(nb) } label: { Label("Export", systemImage: "square.and.arrow.up") }
        Divider()
        Button(role: .destructive) { deleting = nb } label: { Label("Delete", systemImage: "trash") }
    }

    // MARK: Actions

    private func openNotebook(_ id: UUID) {
        open = OpenNotebook(id: id)
    }

    private func createNotebook(_ kind: PaperStyle.Kind) {
        var folder: UUID?
        if case .folder(let id) = section ?? .all { folder = id }
        let count = env.library.notebooks.count + 1
        env.perform("Creating the notebook") {
            let m = try env.repository.createNotebook(title: "Notebook \(count)", folderID: folder, paper: PaperStyle(kind: kind))
            open = OpenNotebook(id: m.id)
        }
    }

    private func rename() {
        guard let nb = renaming else { return }
        let title = renameText.trimmingCharacters(in: .whitespacesAndNewlines)
        renaming = nil
        guard !title.isEmpty else { return }
        env.perform("Renaming") {
            var m = try env.repository.loadNotebook(nb.id)
            m.title = title
            try env.repository.saveNotebook(m)
        }
    }

    private func toggleFavorite(_ nb: NotebookSummary) {
        env.perform("Updating favorites") {
            var m = try env.repository.loadNotebook(nb.id)
            m.isFavorite.toggle()
            try env.repository.saveNotebook(m)
        }
    }

    private func move(_ nb: NotebookSummary, to folder: UUID?) {
        env.perform("Moving") {
            var m = try env.repository.loadNotebook(nb.id)
            m.folderID = folder
            try env.repository.saveNotebook(m)
        }
    }

    private func export(_ nb: NotebookSummary) {
        env.perform("Exporting") {
            let data = try env.repository.exportNotebook(nb.id)
            let safe = nb.title.replacingOccurrences(of: "/", with: "-")
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(safe).inkcalc")
            try data.write(to: url, options: .atomic)
            shareURL = url
        }
    }

    private func importNotebook(_ result: Result<URL, Error>) {
        env.perform("Importing") {
            let url = try result.get()
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            let data = try Data(contentsOf: url)
            _ = try env.repository.importNotebook(data)
        }
    }

    private func runSearch(_ q: String) {
        let query = q.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { searchResults = nil; return }
        let repo = env.repository
        Task.detached(priority: .userInitiated) {
            let results = (try? repo.search(query)) ?? []
            await MainActor.run {
                if search.trimmingCharacters(in: .whitespaces) == query { searchResults = results }
            }
        }
    }
}

struct ShareItem: Identifiable {
    let url: URL
    var id: URL { url }
}

extension PaperStyle.Kind {
    var displayName: String {
        switch self {
        case .blank: return "Blank"
        case .ruled: return "Ruled"
        case .engineering: return "Engineering Grid"
        case .dotGrid: return "Dot Grid"
        case .graph: return "Graph Paper"
        }
    }
}

/// UIActivityViewController wrapper for sharing files.
struct ActivityView: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }
    func updateUIViewController(_ vc: UIActivityViewController, context: Context) {}
}
