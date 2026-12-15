import UIKit
import SwiftUI
import PencilKit
import PhotosUI
import NotebookCore
import InkRecognition
import MathEngine

enum ArrangeTarget {
    case image(UUID), graph(UUID), text(UUID)
}

// MARK: - Rendering

extension NotebookViewController {
    var answerColor: UIColor {
        if let hex = metadata?.settings.answerColorHex, let c = UIColor(hex: hex) { return c }
        return UIColor(named: "AccentColor") ?? .systemBlue
    }

    func renderAnswers(animated: Bool) {
        guard let s = session else { return }
        var keep = Set<UUID>()
        let records = Dictionary(uniqueKeysWithValues: s.model.expressions.map { ($0.id, $0) })
        let boxes = Dictionary(uniqueKeysWithValues: s.model.textBoxes.map { ($0.id, $0) })
        for (id, display) in s.answers {
            let hidden = records[id]?.isHidden ?? false
            if hidden || display.kind == .definition { continue }
            let anchor: InkRect
            let height: Double
            var offset = CGPoint.zero
            if let r = records[id] {
                anchor = r.anchor
                height = r.lineHeight
                offset = CGPoint(x: r.answerOffsetX, y: r.answerOffsetY)
            } else if let b = boxes[id] {
                anchor = InkRect(x: b.frame.maxX + 8, y: b.frame.y, width: b.fontSize * 1.4, height: b.fontSize * 1.4)
                height = b.fontSize * 1.3
            } else { continue }
            keep.insert(id)
            let fontSize = CGFloat(min(max(height * 0.95, 14), 90))
            let view: AnswerView
            if let existing = answerViews[id] {
                view = existing
                view.update(display)
                view.fontSize = fontSize
                view.color = answerColor
            } else {
                view = AnswerView(expressionID: id, display: display, fontSize: fontSize, color: answerColor)
                view.delegate = self
                answerViews[id] = view
                canvasView.answersLayer.addSubview(view)
                if animated { view.animateIn() }
            }
            view.showApproximateSign = inspectorModel.showApproximateSign
            view.bounds.size = view.intrinsicContentSize
            let font = AnswerFont.font(size: fontSize)
            // Align the answer's baseline with the handwriting's baseline.
            let baseline = CGFloat(anchor.maxY)
            let y: CGFloat
            switch display.value {
            case .fraction?: y = baseline - CGFloat(height) * 0.45 - view.bounds.height / 2
            default: y = baseline - font.ascender - (display.kind == .equation ? -4 : 0)
            }
            view.frame.origin = CGPoint(x: CGFloat(anchor.x) + offset.x, y: y + offset.y)
            view.setRenderScale(canvasView.canvas.zoomScale)
        }
        for (id, v) in answerViews where !keep.contains(id) {
            v.removeFromSuperview()
            answerViews[id] = nil
        }
    }

    func renderItems() {
        guard let s = session else { return }
        let model = s.model
        // Images (under the ink).
        var seen = Set<UUID>()
        for item in model.images {
            seen.insert(item.id)
            let v = imageViews[item.id] ?? {
                let iv = UIImageView()
                iv.contentMode = .scaleAspectFit
                if let data = env.repository.asset(notebook: notebookID, name: item.assetName) { iv.image = UIImage(data: data) }
                canvasView.imageLayer.addSubview(iv)
                imageViews[item.id] = iv
                return iv
            }()
            v.frame = item.frame.cgRect
        }
        for (id, v) in imageViews where !seen.contains(id) { v.removeFromSuperview(); imageViews[id] = nil }

        seen = []
        for box in model.textBoxes {
            seen.insert(box.id)
            if let v = textViews[box.id] { v.apply(box) } else {
                let v = TextBoxView(box: box)
                v.boxDelegate = self
                textViews[box.id] = v
                canvasView.itemsLayer.addSubview(v)
                v.apply(box)
            }
        }
        for (id, v) in textViews where !seen.contains(id) { v.removeFromSuperview(); textViews[id] = nil }

        seen = []
        for g in model.graphs {
            seen.insert(g.id)
            let v = graphViews[g.id] ?? {
                let gv = GraphView(item: g)
                gv.delegate = self
                canvasView.itemsLayer.addSubview(gv)
                graphViews[g.id] = gv
                return gv
            }()
            v.update(item: g, environment: s.environment, context: s.parseContext, settings: s.settings.math)
            v.setRenderScale(canvasView.canvas.zoomScale)
        }
        for (id, v) in graphViews where !seen.contains(id) { v.removeFromSuperview(); graphViews[id] = nil }
    }

    /// Visible page area center, in page coordinates.
    var visibleCenter: CGPoint {
        let c = canvasView.canvas
        let mid = CGPoint(x: c.bounds.midX, y: c.bounds.midY)
        return canvasView.pagePoint(mid, from: c)
    }
}

extension InkRect {
    var cgRect: CGRect { CGRect(x: x, y: y, width: width, height: height) }
    init(_ r: CGRect) { self.init(x: Double(r.minX), y: Double(r.minY), width: Double(r.width), height: Double(r.height)) }
}

// MARK: - Session

extension NotebookViewController: PageSessionDelegate {
    func sessionAnswersChanged(_ session: PageSession) {
        renderAnswers(animated: true)
        // Graphs depend on page variables.
        for g in session.model.graphs { graphViews[g.id]?.update(item: g, environment: session.environment, context: session.parseContext, settings: session.settings.math) }
        inspectorModel.refresh()
    }

    func sessionModelChanged(_ session: PageSession) {
        renderItems()
        renderAnswers(animated: false)
        inspectorModel.refresh()
    }
}

// MARK: - Canvas

extension NotebookViewController: PageCanvasViewDelegate {
    func canvasDrawingChanged(_ view: PageCanvasView) {
        session?.drawingChanged(view.canvas.drawing)
        toolbar.undoButton.isEnabled = view.canvas.undoManager?.canUndo ?? false
        toolbar.redoButton.isEnabled = view.canvas.undoManager?.canRedo ?? false
    }

    func canvasZoomChanged(_ view: PageCanvasView) {
        view.refreshRenderScale()
    }

    func canvas(_ view: PageCanvasView, selectedPath path: UIBezierPath) {
        guard let s = session else { return }
        let strokes = StrokeConversion.inkStrokes(view.canvas.drawing).filter { st in
            let c = CGPoint(x: st.bounds.midX, y: st.bounds.midY)
            return path.contains(c)
        }
        guard !strokes.isEmpty else { showToast("No handwriting inside the selection"); return }
        if s.addSelection(strokes) {
            showToast("Calculating the selection")
        } else {
            showToast("Could not read the selection")
        }
    }

    func canvas(_ view: PageCanvasView, tappedForTextAt point: CGPoint) {
        // Edit an existing text box under the tap, or create a new one.
        if let (id, v) = textViews.first(where: { $0.value.frame.contains(point) }) {
            _ = id
            v.beginEditing()
            return
        }
        addTextBox(at: point, isMath: false)
    }

    func addTextBox(at point: CGPoint, isMath: Bool) {
        let box = TextBox(frame: InkRect(x: Double(point.x), y: Double(point.y) - 14, width: isMath ? 260 : 300, height: 36),
                          text: "", fontSize: isMath ? 20 : 18, isMath: isMath)
        session?.mutateModel { $0.textBoxes.append(box) }
        textViews[box.id]?.beginEditing()
    }

    func canvas(_ view: PageCanvasView, finishedShape points: [CGPoint], closed: Bool) {
        let width = toolWidths[currentTool == .pencil ? .pencil : .pen] ?? 3
        let ink = PKInk(.pen, color: inkColor)
        let now = Date()
        let controlPoints = points.enumerated().map { i, p in
            PKStrokePoint(location: p, timeOffset: TimeInterval(i) * 0.004, size: CGSize(width: width, height: width),
                          opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
        }
        let path = PKStrokePath(controlPoints: controlPoints, creationDate: now)
        var drawing = view.canvas.drawing
        drawing.strokes.append(PKStroke(ink: ink, path: path))
        view.applyDrawing(drawing, actionName: "Shape")
        session?.drawingChanged(drawing)
    }

    func canvas(_ view: PageCanvasView, arrangeBeganAt point: CGPoint) -> Bool {
        guard let s = session else { return false }
        if let g = s.model.graphs.last(where: { $0.frame.cgRect.contains(point) }) { arrangeTarget = .graph(g.id); return true }
        if let t = s.model.textBoxes.last(where: { $0.frame.cgRect.insetBy(dx: -6, dy: -6).contains(point) }) { arrangeTarget = .text(t.id); return true }
        if let i = s.model.images.last(where: { $0.frame.cgRect.contains(point) }) { arrangeTarget = .image(i.id); return true }
        arrangeTarget = nil
        return false
    }

    func canvas(_ view: PageCanvasView, arrangeMovedBy delta: CGPoint, scale: CGFloat, ended: Bool) {
        guard let target = arrangeTarget else { return }
        func transform(_ r: InkRect) -> InkRect {
            var c = r.cgRect.offsetBy(dx: delta.x, dy: delta.y)
            if scale != 1 {
                let w = max(40, c.width * scale), h = max(30, c.height * scale)
                c = CGRect(x: c.midX - w / 2, y: c.midY - h / 2, width: w, height: h)
            }
            return InkRect(c)
        }
        // Move the view live; commit to the model at the end.
        switch target {
        case .graph(let id):
            if let v = graphViews[id] { v.frame = transform(InkRect(v.frame)).cgRect }
        case .text(let id):
            if let v = textViews[id] { v.frame = transform(InkRect(v.frame)).cgRect }
        case .image(let id):
            if let v = imageViews[id] { v.frame = transform(InkRect(v.frame)).cgRect }
        }
        guard ended else { return }
        session?.mutateModel { m in
            switch target {
            case .graph(let id):
                if let i = m.graphs.firstIndex(where: { $0.id == id }), let v = graphViews[id] { m.graphs[i].frame = InkRect(v.frame) }
            case .text(let id):
                if let i = m.textBoxes.firstIndex(where: { $0.id == id }), let v = textViews[id] { m.textBoxes[i].frame = InkRect(v.frame) }
            case .image(let id):
                if let i = m.images.firstIndex(where: { $0.id == id }), let v = imageViews[id] { m.images[i].frame = InkRect(v.frame) }
            }
        }
        arrangeTarget = nil
    }

    func canvas(_ view: PageCanvasView, arrangeLongPressAt point: CGPoint) {
        guard canvas(view, arrangeBeganAt: point), let target = arrangeTarget else { return }
        arrangeTarget = nil
        let sheet = UIAlertController(title: nil, message: nil, preferredStyle: .actionSheet)
        if case .graph(let id) = target {
            sheet.addAction(UIAlertAction(title: "Edit Graph", style: .default) { [weak self] _ in self?.editGraph(id) })
        }
        sheet.addAction(UIAlertAction(title: "Delete", style: .destructive) { [weak self] _ in
            self?.session?.mutateModel { m in
                switch target {
                case .graph(let id): m.graphs.removeAll { $0.id == id }
                case .text(let id): m.textBoxes.removeAll { $0.id == id }
                case .image(let id): m.images.removeAll { $0.id == id }
                }
            }
        })
        sheet.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        sheet.popoverPresentationController?.sourceView = view.overlay
        sheet.popoverPresentationController?.sourceRect = CGRect(origin: point, size: CGSize(width: 1, height: 1))
        present(sheet, animated: true)
    }
}

// MARK: - Toolbar

extension NotebookViewController: ToolbarViewDelegate {
    func toolbarSelectedTool(_ tool: DrawingToolKind) {
        currentTool = tool
        applyTool()
    }

    func toolbarSelectedMode(_ mode: InteractionMode) {
        canvasView.mode = mode
        if mode == .mathSelect { showToast("Circle handwriting to calculate it") }
        if mode == .arrange { showToast("Drag or pinch photos, graphs and text. Long-press for options.") }
    }

    func toolbarColorChanged(_ color: UIColor) {
        inkColor = color
        applyTool()
    }

    func toolbarWidthChanged(_ width: CGFloat) {
        let key: DrawingToolKind = currentTool == .marker ? .marker : (currentTool == .pencil ? .pencil : .pen)
        toolWidths[key] = currentTool == .marker ? width * 4 : width
        applyTool()
    }

    func toolbarUndo() { canvasView.canvas.undoManager?.undo() }
    func toolbarRedo() { canvasView.canvas.undoManager?.redo() }

    func toolbarToggleMath() {
        guard let s = session else { return }
        s.mathEnabled.toggle()
        toolbar.mathOn = s.mathEnabled
        renderAnswers(animated: false)
        showToast(s.mathEnabled ? "Math answers on" : "Math answers hidden")
    }

    func toolbarToggleFingerDrawing() {
        fingerDrawing.toggle()
        applyTool()
        showToast(fingerDrawing ? "Finger drawing on; scroll with two fingers" : "Finger drawing follows your Apple Pencil setting")
    }

    func toolbarInsertTypedMath() {
        addTextBox(at: visibleCenter, isMath: true)
    }

    func toolbarInsertGraph() {
        presentGraphEditor(existing: nil, suggested: suggestedGraphFunctions())
    }

    func toolbarInsertImage() {
        var config = PHPickerConfiguration()
        config.filter = .images
        config.selectionLimit = 1
        let picker = PHPickerViewController(configuration: config)
        picker.delegate = self
        present(picker, animated: true)
    }
}

// MARK: - Answers

extension NotebookViewController: AnswerViewDelegate {
    func answerTapped(_ view: AnswerView) {
        guard let s = session, let display = s.answers[view.expressionID] else { return }
        if display.kind == .equation {
            s.solve(view.expressionID)
            return
        }
        presentAnswerInspector(for: view.expressionID, from: view)
    }

    func answerMoved(_ view: AnswerView, by delta: CGPoint, ended: Bool) {
        // Move the view live; store the offset once when the drag ends.
        view.frame.origin.x += delta.x
        view.frame.origin.y += delta.y
        let total = CGPoint(x: (answerDrag[view.expressionID]?.x ?? 0) + delta.x, y: (answerDrag[view.expressionID]?.y ?? 0) + delta.y)
        answerDrag[view.expressionID] = total
        guard ended, let s = session else { return }
        answerDrag[view.expressionID] = nil
        if s.record(view.expressionID) != nil {
            s.updateRecord(view.expressionID) { r in
                r.answerOffsetX += Double(total.x)
                r.answerOffsetY += Double(total.y)
            }
        }
    }

    func answerCopied(_ view: AnswerView) {
        UIPasteboard.general.string = view.display.text
        showToast("Copied \(view.display.text)")
    }

    func presentAnswerInspector(for id: UUID, from source: UIView) {
        guard let s = session else { return }
        let vm = AnswerInspectorModel(id: id, session: s, controller: self)
        let host = UIHostingController(rootView: AnswerInspectorView(model: vm))
        host.modalPresentationStyle = .popover
        host.preferredContentSize = CGSize(width: 360, height: 420)
        host.popoverPresentationController?.sourceView = source
        host.popoverPresentationController?.sourceRect = source.bounds
        present(host, animated: true)
    }

    /// Candidate functions for a new graph: definitions on the page that depend on x.
    func suggestedGraphFunctions() -> [String] {
        guard let s = session else { return [] }
        var out: [String] = []
        for r in PageCalculator.readingOrder(s.model.expressions) {
            var t = r.effectiveText
            if t.hasSuffix("=") { t.removeLast() }
            if let hint = Parser.definitionHint(t) {
                if hint.isFunction && hint.parameters.count == 1 { out.append(t) }
                else if hint.name == "y" { out.append(t) }
            }
        }
        return out
    }

    func graphFromExpression(_ id: UUID) {
        guard let r = session?.record(id) else { return }
        var t = r.effectiveText
        if t.hasSuffix("=") { t.removeLast() }
        addGraph(functions: [t], near: CGPoint(x: r.bounds.x, y: r.bounds.maxY + 12))
    }

    static let graphPalette = ["#2F6FDE", "#D9480F", "#2B8A3E", "#862E9C", "#C2255C"]

    func addGraph(functions: [String], near point: CGPoint?) {
        let fs = functions.enumerated().map { GraphFunction(text: $0.element, colorHex: Self.graphPalette[$0.offset % Self.graphPalette.count]) }
        let item = GraphItem(frame: defaultGraphFrame(near: point), functions: fs)
        session?.mutateModel { $0.graphs.append(item) }
    }

    func defaultGraphFrame(near point: CGPoint?) -> InkRect {
        let size = CGSize(width: 380, height: 280)
        let page = session.map { CGSize(width: $0.model.size.width, height: $0.model.size.height) } ?? CGSize(width: 816, height: 1056)
        var origin = point ?? CGPoint(x: visibleCenter.x - size.width / 2, y: visibleCenter.y - size.height / 2)
        origin.x = min(max(8, origin.x), page.width - size.width - 8)
        origin.y = min(max(8, origin.y), page.height - size.height - 8)
        return InkRect(CGRect(origin: origin, size: size))
    }
}

// MARK: - Text boxes

extension NotebookViewController: TextBoxViewDelegate {
    func textBoxChanged(_ view: TextBoxView, text: String) {
        session?.mutateModel { m in
            if let i = m.textBoxes.firstIndex(where: { $0.id == view.boxID }) {
                m.textBoxes[i].text = text
                m.textBoxes[i].frame.height = Double(view.frame.height)
            }
        }
    }

    func textBoxEnded(_ view: TextBoxView) {
        if view.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            session?.mutateModel { $0.textBoxes.removeAll { $0.id == view.boxID } }
        }
    }
}

// MARK: - Graphs

extension NotebookViewController: GraphViewDelegate {
    func graphViewportChanged(_ view: GraphView, viewport: GraphViewport, ended: Bool) {
        guard ended else { return }
        session?.mutateModel { m in
            if let i = m.graphs.firstIndex(where: { $0.id == view.item.id }) { m.graphs[i].viewport = viewport }
        }
    }

    func graphEditRequested(_ view: GraphView) {
        editGraph(view.item.id)
    }

    func editGraph(_ id: UUID) {
        guard let g = session?.model.graphs.first(where: { $0.id == id }) else { return }
        presentGraphEditor(existing: g, suggested: suggestedGraphFunctions())
    }

    func presentGraphEditor(existing: GraphItem?, suggested: [String]) {
        let free = existing.map { g -> [String] in
            guard let s = session else { return [] }
            var names = Set<String>()
            for f in g.functions {
                if let pf = try? PlotFunction(text: f.text, environment: s.environment, context: s.parseContext) {
                    names.formUnion(pf.freeParameters(environment: s.environment))
                }
            }
            return names.sorted()
        } ?? []
        let editor = GraphEditorView(item: existing, suggestions: suggested, freeParameters: free) { [weak self] result in
            self?.dismiss(animated: true)
            guard let self, let result else { return }
            if let existing {
                self.session?.mutateModel { m in
                    if let i = m.graphs.firstIndex(where: { $0.id == existing.id }) {
                        m.graphs[i].functions = result.functions
                        m.graphs[i].parameters = result.parameters
                        m.graphs[i].viewport = result.viewport
                    }
                }
            } else if !result.functions.isEmpty {
                var item = GraphItem(frame: self.defaultGraphFrame(near: nil), functions: result.functions, viewport: result.viewport)
                item.parameters = result.parameters
                self.session?.mutateModel { $0.graphs.append(item) }
            }
        }
        let host = UIHostingController(rootView: editor)
        host.modalPresentationStyle = .formSheet
        present(host, animated: true)
    }
}

// MARK: - Photos

extension NotebookViewController: PHPickerViewControllerDelegate {
    nonisolated func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
        Task { @MainActor in
            picker.dismiss(animated: true)
            guard let provider = results.first?.itemProvider, provider.canLoadObject(ofClass: UIImage.self) else { return }
            provider.loadObject(ofClass: UIImage.self) { object, _ in
                guard let image = object as? UIImage else { return }
                // Downscale to keep memory and file size modest on a 2 GB device.
                let maxSide: CGFloat = 1600
                let scale = min(1, maxSide / max(image.size.width, image.size.height))
                let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
                let format = UIGraphicsImageRendererFormat()
                format.scale = 1
                let resized = UIGraphicsImageRenderer(size: size, format: format).image { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
                guard let data = resized.jpegData(compressionQuality: 0.85) else { return }
                Task { @MainActor [weak self] in self?.insertImage(data: data, size: size) }
            }
        }
    }

    func insertImage(data: Data, size: CGSize) {
        let name = "\(UUID().uuidString).jpg"
        do {
            try env.repository.saveAsset(data, notebook: notebookID, name: name)
        } catch { showError("Could not save the photo: \(error)"); return }
        let page = session.map { CGSize(width: $0.model.size.width, height: $0.model.size.height) } ?? CGSize(width: 816, height: 1056)
        let w = min(size.width, page.width * 0.6)
        let h = size.height * (w / max(1, size.width))
        let c = visibleCenter
        let item = ImageItem(frame: InkRect(CGRect(x: max(8, c.x - w / 2), y: max(8, c.y - h / 2), width: w, height: h)), assetName: name)
        session?.mutateModel { $0.images.append(item) }
        showToast("Photo added. Use Move Objects to position it.")
    }
}
