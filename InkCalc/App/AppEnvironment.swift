import Foundation
import SwiftUI
import NotebookCore
import InkRecognition
import MathEngine

/// Shared services, created once at launch and injected as an environment object.
@MainActor
final class AppEnvironment: ObservableObject {
    let repository: FileDocumentRepository
    let recognizer: MathInkRecognizer
    let thumbnails = ThumbnailCache()
    let templateStore: UserTemplateStore

    @Published private(set) var library = LibraryIndex()
    @Published var lastError: String?

    init(repository: FileDocumentRepository, recognizer: MathInkRecognizer, templateStore: UserTemplateStore) {
        self.repository = repository
        self.recognizer = recognizer
        self.templateStore = templateStore
        templateStore.load(into: recognizer.classifier)
        reloadLibrary()
    }

    static func makeLive() -> AppEnvironment {
        let fm = FileManager.default
        let support = (try? fm.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true))
            ?? fm.temporaryDirectory
        let root = support.appendingPathComponent("InkCalc", isDirectory: true)
        // If the library folder cannot be created the app cannot store anything; fall back to a temporary one.
        let repo = (try? FileDocumentRepository(root: root)) ?? (try! FileDocumentRepository(root: fm.temporaryDirectory.appendingPathComponent("InkCalc")))
        let recognizer = MathInkRecognizer()
        return AppEnvironment(repository: repo, recognizer: recognizer,
                              templateStore: UserTemplateStore(url: root.appendingPathComponent("handwriting-samples.json")))
    }

    func reloadLibrary() {
        do {
            library = try repository.loadLibrary()
        } catch {
            lastError = "Could not load the library: \(error)"
        }
    }

    func handleMemoryWarning() {
        recognizer.clearCache()
        thumbnails.removeAll()
    }

    /// Runs a repository action and reports failures instead of crashing.
    func perform(_ what: String, _ action: () throws -> Void) {
        do {
            try action()
        } catch {
            lastError = "\(what) failed: \(error)"
        }
        reloadLibrary()
    }
}

/// Bounded in-memory cache of notebook thumbnails.
final class ThumbnailCache {
    private let cache = NSCache<NSUUID, UIImage>()
    init() { cache.countLimit = 60 }

    func image(for id: UUID, repository: DocumentRepository) -> UIImage? {
        if let img = cache.object(forKey: id as NSUUID) { return img }
        guard let data = repository.thumbnail(notebook: id), let img = UIImage(data: data) else { return nil }
        cache.setObject(img, forKey: id as NSUUID)
        return img
    }

    func invalidate(_ id: UUID) { cache.removeObject(forKey: id as NSUUID) }
    func removeAll() { cache.removeAllObjects() }
}
