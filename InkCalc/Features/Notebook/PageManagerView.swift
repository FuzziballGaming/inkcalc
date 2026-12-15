import SwiftUI
import PencilKit
import NotebookCore

/// Lists a notebook's pages with thumbnails: open, reorder, duplicate, delete.
struct PageManagerView: View {
    let notebookID: UUID
    let repository: DocumentRepository
    @State var pageIDs: [UUID]
    let current: Int
    let onOpen: (Int) -> Void
    let onChanged: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var thumbs: [UUID: UIImage] = [:]
    @State private var error: String?

    var body: some View {
        NavigationStack {
            List {
                ForEach(Array(pageIDs.enumerated()), id: \.element) { index, id in
                    HStack(spacing: 16) {
                        Group {
                            if let img = thumbs[id] { Image(uiImage: img).resizable().scaledToFit() } else { Color(uiColor: .secondarySystemBackground) }
                        }
                        .frame(width: 60, height: 78)
                        .overlay(Rectangle().stroke(Color.primary.opacity(0.1)))
                        Text("Page \(index + 1)").font(index == current ? .headline : .body)
                        Spacer()
                        Menu {
                            Button { duplicate(id) } label: { Label("Duplicate", systemImage: "plus.square.on.square") }
                            Button(role: .destructive) { delete(id) } label: { Label("Delete", systemImage: "trash") }
                        } label: { Image(systemName: "ellipsis.circle") }
                    }
                    .contentShape(Rectangle())
                    .onTapGesture { dismiss(); onOpen(index) }
                    .task { await loadThumb(id) }
                    .accessibilityElement(children: .combine)
                    .accessibilityAddTraits(.isButton)
                }
                .onMove(perform: move)
            }
            .environment(\.editMode, .constant(.active))
            .navigationTitle("Pages")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .alert("Could not change pages", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
                Button("OK", role: .cancel) {}
            } message: { Text(error ?? "") }
        }
    }

    private func loadThumb(_ id: UUID) async {
        guard thumbs[id] == nil else { return }
        let repo = repository, nb = notebookID
        let img: UIImage? = await Task.detached(priority: .utility) {
            guard let c = try? repo.loadPage(notebook: nb, page: id) else { return nil }
            let drawing = (try? PKDrawing(data: c.drawing)) ?? PKDrawing()
            let size = CGSize(width: c.model.size.width, height: c.model.size.height)
            let scale: CGFloat = 0.15
            let format = UIGraphicsImageRendererFormat()
            format.scale = 2
            return UIGraphicsImageRenderer(size: CGSize(width: size.width * scale, height: size.height * scale), format: format).image { ctx in
                ctx.cgContext.scaleBy(x: scale, y: scale)
                PaperRenderer.draw(c.model.paper, pageSize: size, in: CGRect(origin: .zero, size: size), context: ctx.cgContext, scale: scale)
                drawing.image(from: CGRect(origin: .zero, size: size), scale: scale * 2).draw(in: CGRect(origin: .zero, size: size))
            }
        }.value
        if let img { thumbs[id] = img }
    }

    private func move(_ from: IndexSet, _ to: Int) {
        guard let f = from.first else { return }
        do {
            let dest = to > f ? to - 1 : to
            let m = try repository.movePage(in: notebookID, from: f, to: dest)
            pageIDs = m.pageIDs
            onChanged()
        } catch { self.error = "\(error)" }
    }

    private func duplicate(_ id: UUID) {
        do {
            let (m, _) = try repository.duplicatePage(id, in: notebookID)
            pageIDs = m.pageIDs
            onChanged()
        } catch { self.error = "\(error)" }
    }

    private func delete(_ id: UUID) {
        do {
            let m = try repository.deletePage(id, from: notebookID)
            pageIDs = m.pageIDs
            thumbs[id] = nil
            onChanged()
        } catch { self.error = "\(error)" }
    }
}

extension NotebookViewController {
    func showPageManager() {
        guard let m = metadata else { return }
        let currentID = m.pageIDs[pageIndex]
        // Save first so thumbnails and page operations see the latest ink.
        session?.saveNow { [weak self] in
            guard let self else { return }
            let view = PageManagerView(notebookID: self.notebookID, repository: self.env.repository, pageIDs: m.pageIDs, current: self.pageIndex,
                                       onOpen: { [weak self] i in self?.openPage(at: i) },
                                       onChanged: { [weak self] in
                                           guard let self else { return }
                                           self.reloadMetadata()
                                           // Keep showing the same page if it still exists, else the nearest one.
                                           if let i = self.metadata?.pageIDs.firstIndex(of: currentID) {
                                               self.pageIndexChanged(to: i)
                                           } else {
                                               self.session = nil   // its page was deleted; already saved
                                               self.openPage(at: min(self.pageIndex, (self.metadata?.pageIDs.count ?? 1) - 1))
                                           }
                                       })
            let host = UIHostingController(rootView: view)
            host.modalPresentationStyle = .formSheet
            self.present(host, animated: true)
        }
    }
}
