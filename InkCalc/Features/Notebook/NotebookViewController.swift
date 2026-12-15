import UIKit
import SwiftUI
import PencilKit
import PhotosUI
import NotebookCore
import InkRecognition
import MathEngine

/// The writing interface for one notebook.
@MainActor
final class NotebookViewController: UIViewController {
    let env: AppEnvironment
    let notebookID: UUID
    let onClose: () -> Void

    private(set) var metadata: NotebookMetadata?
    private(set) var pageIndex = 0
    var session: PageSession?

    let canvasView = PageCanvasView()
    let toolbar = ToolbarView()
    private let topBar = UIView()
    private let titleButton = UIButton(type: .system)
    private let pageLabel = UILabel()
    private let prevButton = UIButton(type: .system)
    private let nextButton = UIButton(type: .system)
    private let inspectorButton = UIButton(type: .system)
    private var inspectorHost: UIHostingController<InspectorPanel>?
    private var inspectorWidth: NSLayoutConstraint?
    let inspectorModel = InspectorModel()

    var answerViews: [UUID: AnswerView] = [:]
    var textViews: [UUID: TextBoxView] = [:]
    var graphViews: [UUID: GraphView] = [:]
    var imageViews: [UUID: UIImageView] = [:]
    var arrangeTarget: ArrangeTarget?
    var answerDrag: [UUID: CGPoint] = [:]

    var inkColor: UIColor = .label
    var toolWidths: [DrawingToolKind: CGFloat] = [.pen: 3, .pencil: 3, .marker: 14]
    var currentTool: DrawingToolKind = .pen
    /// App-wide input setting (Inspector › Input). Off (default): a finger or
    /// passive stylus draws and two fingers scroll. On: only Apple Pencil draws.
    static let pencilOnlyKey = "pencilOnlyDrawing"
    var pencilOnlyDrawing: Bool {
        get { UserDefaults.standard.bool(forKey: Self.pencilOnlyKey) }
        set { UserDefaults.standard.set(newValue, forKey: Self.pencilOnlyKey); applyTool() }
    }

    init(env: AppEnvironment, notebookID: UUID, onClose: @escaping () -> Void) {
        self.env = env
        self.notebookID = notebookID
        self.onClose = onClose
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    // MARK: Lifecycle

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemGroupedBackground
        buildLayout()
        canvasView.delegate = self
        toolbar.delegate = self
        inspectorModel.controller = self
        applyTool()

        do {
            var m = try env.repository.loadNotebook(notebookID)
            m.lastOpenedAt = Date()
            try env.repository.saveNotebook(m)
            metadata = m
            titleButton.setTitle(m.title, for: .normal)
            openPage(at: 0)
        } catch {
            showError("Could not open the notebook: \(error)")
        }

        let nc = NotificationCenter.default
        nc.addObserver(self, selector: #selector(appWillResign), name: UIApplication.willResignActiveNotification, object: nil)
        nc.addObserver(self, selector: #selector(appWillResign), name: UIApplication.didEnterBackgroundNotification, object: nil)
    }

    @objc private func appWillResign() {
        session?.saveNow()
    }

    private func buildLayout() {
        canvasView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(canvasView)

        topBar.translatesAutoresizingMaskIntoConstraints = false
        topBar.backgroundColor = .clear
        view.addSubview(topBar)

        let close = UIButton(type: .system)
        close.setImage(UIImage(systemName: "chevron.backward"), for: .normal)
        close.setTitle(" Library", for: .normal)
        close.addAction(UIAction { [weak self] _ in self?.closeNotebook() }, for: .primaryActionTriggered)
        titleButton.titleLabel?.font = .preferredFont(forTextStyle: .headline)
        titleButton.tintColor = .label
        titleButton.addAction(UIAction { [weak self] _ in self?.promptRename() }, for: .primaryActionTriggered)
        titleButton.accessibilityHint = "Renames the notebook"

        prevButton.setImage(UIImage(systemName: "chevron.left"), for: .normal)
        prevButton.accessibilityLabel = "Previous page"
        prevButton.addAction(UIAction { [weak self] _ in self?.goToPage(offset: -1) }, for: .primaryActionTriggered)
        nextButton.setImage(UIImage(systemName: "chevron.right"), for: .normal)
        nextButton.accessibilityLabel = "Next page"
        nextButton.addAction(UIAction { [weak self] _ in self?.goToPage(offset: 1) }, for: .primaryActionTriggered)
        pageLabel.font = .monospacedDigitSystemFont(ofSize: 15, weight: .regular)
        pageLabel.textColor = .secondaryLabel

        let addPage = UIButton(type: .system)
        addPage.setImage(UIImage(systemName: "doc.badge.plus"), for: .normal)
        addPage.accessibilityLabel = "Add page"
        addPage.addAction(UIAction { [weak self] _ in self?.addPage() }, for: .primaryActionTriggered)
        let pages = UIButton(type: .system)
        pages.setImage(UIImage(systemName: "square.grid.2x2"), for: .normal)
        pages.accessibilityLabel = "Pages"
        pages.addAction(UIAction { [weak self] _ in self?.showPageManager() }, for: .primaryActionTriggered)
        let share = UIButton(type: .system)
        share.setImage(UIImage(systemName: "square.and.arrow.up"), for: .normal)
        share.accessibilityLabel = "Share and export"
        share.showsMenuAsPrimaryAction = true
        share.menu = UIMenu(children: [
            UIAction(title: "Export Page as PDF", image: UIImage(systemName: "doc.richtext")) { [weak self] _ in self?.exportPDF(allPages: false, from: share) },
            UIAction(title: "Export Notebook as PDF", image: UIImage(systemName: "doc.on.doc")) { [weak self] _ in self?.exportPDF(allPages: true, from: share) },
            UIAction(title: "Export InkCalc File", image: UIImage(systemName: "square.and.arrow.up.on.square")) { [weak self] _ in self?.exportArchive(from: share) },
            UIAction(title: "Export Handwriting Samples", image: UIImage(systemName: "scribble")) { [weak self] _ in self?.exportRecognitionSamples(from: share) },
        ])
        inspectorButton.setImage(UIImage(systemName: "sidebar.right"), for: .normal)
        inspectorButton.accessibilityLabel = "Inspector"
        inspectorButton.addAction(UIAction { [weak self] _ in self?.toggleInspector() }, for: .primaryActionTriggered)

        let left = UIStackView(arrangedSubviews: [close, titleButton])
        left.spacing = 12
        let right = UIStackView(arrangedSubviews: [prevButton, pageLabel, nextButton, addPage, pages, share, inspectorButton])
        right.spacing = 14
        for s in [left, right] {
            s.translatesAutoresizingMaskIntoConstraints = false
            s.alignment = .center
            topBar.addSubview(s)
        }

        toolbar.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(toolbar)

        let guide = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            topBar.topAnchor.constraint(equalTo: guide.topAnchor),
            topBar.leadingAnchor.constraint(equalTo: guide.leadingAnchor),
            topBar.trailingAnchor.constraint(equalTo: guide.trailingAnchor),
            topBar.heightAnchor.constraint(equalToConstant: 44),
            left.leadingAnchor.constraint(equalTo: topBar.leadingAnchor, constant: 16),
            left.centerYAnchor.constraint(equalTo: topBar.centerYAnchor),
            right.trailingAnchor.constraint(equalTo: topBar.trailingAnchor, constant: -16),
            right.centerYAnchor.constraint(equalTo: topBar.centerYAnchor),
            left.trailingAnchor.constraint(lessThanOrEqualTo: right.leadingAnchor, constant: -12),

            toolbar.topAnchor.constraint(equalTo: topBar.bottomAnchor, constant: 4),
            toolbar.centerXAnchor.constraint(equalTo: canvasView.centerXAnchor),
            toolbar.leadingAnchor.constraint(greaterThanOrEqualTo: guide.leadingAnchor, constant: 8),

            canvasView.topAnchor.constraint(equalTo: topBar.bottomAnchor),
            canvasView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            canvasView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
        // Inspector column (collapsed by default).
        let host = UIHostingController(rootView: InspectorPanel(model: inspectorModel))
        addChild(host)
        host.view.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(host.view)
        host.didMove(toParent: self)
        let w = host.view.widthAnchor.constraint(equalToConstant: 0)
        inspectorWidth = w
        NSLayoutConstraint.activate([
            host.view.topAnchor.constraint(equalTo: topBar.bottomAnchor),
            host.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            host.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            host.view.leadingAnchor.constraint(equalTo: canvasView.trailingAnchor),
            toolbar.trailingAnchor.constraint(lessThanOrEqualTo: host.view.leadingAnchor, constant: -8),
            w,
        ])
        host.view.clipsToBounds = true
        inspectorHost = host
    }

    // MARK: Pages

    func openPage(at index: Int) {
        guard let m = metadata, m.pageIDs.indices.contains(index) else { return }
        session?.close()
        clearPageViews()
        pageIndex = index
        let pageID = m.pageIDs[index]
        do {
            let content = try env.repository.loadPage(notebook: notebookID, page: pageID)
            var drawing = PKDrawing()
            if !content.drawing.isEmpty {
                if let d = try? PKDrawing(data: content.drawing) {
                    drawing = d
                } else if let backup = env.repository.backupDrawing(notebook: notebookID, page: pageID), let d = try? PKDrawing(data: backup) {
                    drawing = d
                    showError("This page's handwriting was damaged and has been restored from the last backup.")
                } else {
                    showError("This page's handwriting could not be read. The page opened empty; the damaged file was kept.")
                }
            }
            if content.recovered && content.model.expressions.isEmpty == false {
                NSLog("InkCalc: page \(pageID) was recovered from backup")
            }
            let s = PageSession(notebookID: notebookID, content: content, drawing: drawing, settings: m.settings,
                                repository: env.repository, recognizer: env.recognizer, outer: nil)
            s.delegate = self
            session = s
            canvasView.configure(pageSize: CGSize(width: content.model.size.width, height: content.model.size.height),
                                 paper: content.model.paper, drawing: drawing)
            renderItems()
            renderAnswers(animated: false)
            s.scheduleRecognition(immediately: true)
        } catch {
            showError("Could not open the page: \(error)")
        }
        updatePageControls()
        inspectorModel.refresh()
    }

    private func clearPageViews() {
        for v in answerViews.values { v.removeFromSuperview() }
        for v in textViews.values { v.removeFromSuperview() }
        for v in graphViews.values { v.removeFromSuperview() }
        for v in imageViews.values { v.removeFromSuperview() }
        answerViews = [:]; textViews = [:]; graphViews = [:]; imageViews = [:]
    }

    func updatePageControls() {
        let count = metadata?.pageIDs.count ?? 0
        pageLabel.text = "\(pageIndex + 1) / \(count)"
        pageLabel.accessibilityLabel = "Page \(pageIndex + 1) of \(count)"
        prevButton.isEnabled = pageIndex > 0
        nextButton.isEnabled = pageIndex + 1 < count
    }

    func goToPage(offset: Int) {
        let target = pageIndex + offset
        guard let m = metadata, m.pageIDs.indices.contains(target) else { return }
        openPage(at: target)
    }

    func addPage() {
        guard let m = metadata else { return }
        session?.saveNow()
        do {
            let (nm, _) = try env.repository.addPage(to: notebookID, after: m.pageIDs[pageIndex])
            metadata = nm
            openPage(at: pageIndex + 1)
        } catch { showError("Could not add a page: \(error)") }
    }

    /// The open page moved within the notebook (reordering); nothing to reload.
    func pageIndexChanged(to index: Int) {
        pageIndex = index
        updatePageControls()
    }

    func reloadMetadata() {
        if let m = try? env.repository.loadNotebook(notebookID) { metadata = m }
        updatePageControls()
    }

    func closeNotebook() {
        session?.close()
        if pageIndex == 0 { makeThumbnail() }
        // Saving is queued on a serial queue; give the final write a moment before reloading the library.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            self?.env.thumbnails.invalidate(self?.notebookID ?? UUID())
            self?.onClose()
        }
    }

    func makeThumbnail() {
        guard let s = session else { return }
        let size = CGSize(width: s.model.size.width, height: s.model.size.height)
        let drawing = s.currentDrawing
        let paper = s.model.paper
        let repo = env.repository
        let id = notebookID
        DispatchQueue.global(qos: .utility).async {
            let scale: CGFloat = 0.3
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            let img = UIGraphicsImageRenderer(size: CGSize(width: size.width * scale, height: size.height * scale), format: format).image { ctx in
                ctx.cgContext.scaleBy(x: scale, y: scale)
                PaperRenderer.draw(paper, pageSize: size, in: CGRect(origin: .zero, size: size), context: ctx.cgContext, scale: scale)
                drawing.image(from: CGRect(origin: .zero, size: size), scale: scale * 2).draw(in: CGRect(origin: .zero, size: size))
            }
            if let png = img.pngData() { try? repo.saveThumbnail(png, notebook: id) }
        }
    }

    private func promptRename() {
        let alert = UIAlertController(title: "Rename Notebook", message: nil, preferredStyle: .alert)
        alert.addTextField { $0.text = self.metadata?.title }
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        alert.addAction(UIAlertAction(title: "Rename", style: .default) { [weak self] _ in
            guard let self, var m = self.metadata, let t = alert.textFields?.first?.text?.trimmingCharacters(in: .whitespaces), !t.isEmpty else { return }
            m.title = t
            do { try self.env.repository.saveNotebook(m); self.metadata = m; self.titleButton.setTitle(t, for: .normal) } catch { self.showError("\(error)") }
        })
        present(alert, animated: true)
    }

    func showError(_ message: String) {
        let alert = UIAlertController(title: "InkCalc", message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .default))
        if presentedViewController == nil { present(alert, animated: true) } else { NSLog("InkCalc: \(message)") }
    }

    func showToast(_ text: String) {
        let label = PaddedLabel()
        label.text = text
        label.font = .preferredFont(forTextStyle: .subheadline)
        label.textColor = .label
        label.backgroundColor = .secondarySystemBackground
        label.layer.cornerRadius = 8
        label.clipsToBounds = true
        label.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(label)
        NSLayoutConstraint.activate([label.centerXAnchor.constraint(equalTo: canvasView.centerXAnchor),
                                     label.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -24)])
        UIAccessibility.post(notification: .announcement, argument: text)
        UIView.animate(withDuration: 0.3, delay: 1.4, options: []) { label.alpha = 0 } completion: { _ in label.removeFromSuperview() }
    }

    // MARK: Inspector

    func toggleInspector() {
        let open = (inspectorWidth?.constant ?? 0) == 0
        inspectorWidth?.constant = open ? 320 : 0
        inspectorButton.backgroundColor = open ? UIColor.tintColor.withAlphaComponent(0.16) : .clear
        inspectorButton.layer.cornerRadius = 6
        if open { inspectorModel.refresh() }
        UIView.animate(withDuration: UIAccessibility.isReduceMotionEnabled ? 0 : 0.25) { self.view.layoutIfNeeded() }
    }

    func updateSettings(_ change: (inout NotebookSettings) -> Void) {
        guard var m = metadata else { return }
        change(&m.settings)
        metadata = m
        try? env.repository.saveNotebook(m)
        session?.settingsChanged(m.settings)
        renderAnswers(animated: false)
    }

    // MARK: Tools

    func applyTool() {
        let c = canvasView.canvas
        switch currentTool {
        case .pen: c.tool = PKInkingTool(.pen, color: inkColor, width: toolWidths[.pen] ?? 3)
        case .pencil: c.tool = PKInkingTool(.pencil, color: inkColor, width: toolWidths[.pencil] ?? 3)
        case .marker: c.tool = PKInkingTool(.marker, color: inkColor == .label ? .systemYellow : inkColor, width: toolWidths[.marker] ?? 14)
        case .eraser: c.tool = PKEraserTool(.vector)
        case .pixelEraser: c.tool = PKEraserTool(.bitmap)
        case .lasso: c.tool = PKLassoTool()
        }
        c.drawingPolicy = pencilOnlyDrawing ? .pencilOnly : .anyInput
    }
}

/// UILabel with padding, for toasts.
final class PaddedLabel: UILabel {
    override func drawText(in rect: CGRect) { super.drawText(in: rect.insetBy(dx: 12, dy: 6)) }
    override var intrinsicContentSize: CGSize {
        let s = super.intrinsicContentSize
        return CGSize(width: s.width + 24, height: s.height + 12)
    }
}

/// SwiftUI entry point.
struct NotebookScreen: UIViewControllerRepresentable {
    @EnvironmentObject var env: AppEnvironment
    let notebookID: UUID
    let onClose: () -> Void

    init(notebookID: UUID, onClose: @escaping () -> Void) {
        self.notebookID = notebookID
        self.onClose = onClose
    }

    func makeUIViewController(context: Context) -> NotebookViewController {
        NotebookViewController(env: env, notebookID: notebookID, onClose: onClose)
    }

    func updateUIViewController(_ vc: NotebookViewController, context: Context) {}
}
