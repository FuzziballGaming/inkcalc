import UIKit
import PencilKit
import NotebookCore
import MathEngine

/// Renders pages to PDF: paper, photos, handwriting, text, graphs and answers.
///
/// Pages are loaded and drawn one at a time so exporting a long notebook does
/// not hold every page in memory. PencilKit has no vector export API on
/// iPadOS 16, so handwriting is embedded as a 2x raster image per page.
@MainActor
enum PDFExporter {
    struct PageInput {
        var model: PageModel
        var drawing: PKDrawing
    }

    static func render(pageIDs: [UUID], notebookID: UUID, repository: DocumentRepository,
                       settings: NotebookSettings, override: (UUID, PageInput)? = nil) -> Data {
        let first = override?.1.model.size ?? PageSize.letter
        let bounds = CGRect(x: 0, y: 0, width: first.width, height: first.height)
        let renderer = UIGraphicsPDFRenderer(bounds: bounds)
        return renderer.pdfData { ctx in
            for id in pageIDs {
                autoreleasepool {
                    let input: PageInput
                    if let o = override, o.0 == id {
                        input = o.1
                    } else if let content = try? repository.loadPage(notebook: notebookID, page: id) {
                        input = PageInput(model: content.model, drawing: (try? PKDrawing(data: content.drawing)) ?? PKDrawing())
                    } else { return }
                    let rect = CGRect(x: 0, y: 0, width: input.model.size.width, height: input.model.size.height)
                    ctx.beginPage(withBounds: rect, pageInfo: [:])
                    draw(input, in: ctx.cgContext, rect: rect, repository: repository, notebookID: notebookID, settings: settings)
                }
            }
        }
    }

    static func draw(_ input: PageInput, in cg: CGContext, rect: CGRect, repository: DocumentRepository,
                     notebookID: UUID, settings: NotebookSettings) {
        let model = input.model
        PaperRenderer.draw(model.paper, pageSize: rect.size, in: rect, context: cg, scale: 2)
        for img in model.images {
            if let data = repository.asset(notebook: notebookID, name: img.assetName), let ui = UIImage(data: data) {
                ui.draw(in: aspectFit(ui.size, in: img.frame.cgRect))
            }
        }
        // Light ink on light paper: render the drawing in light appearance.
        let style: UIUserInterfaceStyle = model.paper.dark ? .dark : .light
        var inkImage: UIImage?
        UITraitCollection(userInterfaceStyle: style).performAsCurrent {
            inkImage = input.drawing.image(from: rect, scale: 2)
        }
        inkImage?.draw(in: rect)

        let textColor: UIColor = model.paper.dark ? .white : .black
        for box in model.textBoxes {
            let font: UIFont = box.isMath ? .monospacedSystemFont(ofSize: box.fontSize, weight: .regular) : .systemFont(ofSize: box.fontSize)
            (box.text as NSString).draw(in: box.frame.cgRect.insetBy(dx: 2, dy: 4), withAttributes: [.font: font, .foregroundColor: textColor])
        }

        // Answers, recomputed so the PDF matches the current math.
        let calc = PageCalculator(settings: settings)
        let typed = model.textBoxes.filter(\.isMath).map { ($0.id, $0.text) }
        let answers = calc.update(records: model.expressions, typedLines: typed)
        let color = settings.answerColorHex.flatMap { UIColor(hex: $0) } ?? UIColor(named: "AccentColor") ?? .systemBlue
        for r in model.expressions where !r.isHidden {
            guard let d = answers[r.id], showable(d) else { continue }
            let font = AnswerFont.font(size: CGFloat(min(max(r.lineHeight * 0.95, 14), 90)))
            let at = CGPoint(x: r.anchor.x + r.answerOffsetX, y: r.anchor.maxY - Double(font.ascender) + r.answerOffsetY)
            (d.text as NSString).draw(at: at, withAttributes: [.font: font, .foregroundColor: color])
        }
        for box in model.textBoxes where box.isMath {
            guard let d = answers[box.id], showable(d) else { continue }
            let font = AnswerFont.font(size: CGFloat(box.fontSize * 1.2))
            (d.text as NSString).draw(at: CGPoint(x: box.frame.maxX + 8, y: box.frame.y), withAttributes: [.font: font, .foregroundColor: color])
        }

        for g in model.graphs {
            let view = GraphView(item: g)
            view.update(item: g, environment: calc.sheet.environment, context: calc.sheet.parseContext, settings: settings.math)
            cg.saveGState()
            cg.translateBy(x: CGFloat(g.frame.x), y: CGFloat(g.frame.y))
            UITraitCollection(userInterfaceStyle: .light).performAsCurrent {
                view.draw(in: cg)
            }
            cg.setStrokeColor(UIColor.gray.cgColor)
            cg.stroke(CGRect(x: 0, y: 0, width: g.frame.width, height: g.frame.height))
            cg.restoreGState()
        }
    }

    static func showable(_ d: AnswerDisplay) -> Bool {
        switch d.kind {
        case .exact, .approximate, .undefined: return true
        default: return false
        }
    }

    static func aspectFit(_ size: CGSize, in r: CGRect) -> CGRect {
        let s = min(r.width / max(1, size.width), r.height / max(1, size.height))
        let w = size.width * s, h = size.height * s
        return CGRect(x: r.midX - w / 2, y: r.midY - h / 2, width: w, height: h)
    }
}

extension NotebookViewController {
    func exportPDF(allPages: Bool, from source: UIView) {
        guard let m = metadata, let s = session else { return }
        s.saveNow()
        let currentID = m.pageIDs[pageIndex]
        let ids = allPages ? m.pageIDs : [currentID]
        let override = (currentID, PDFExporter.PageInput(model: s.model, drawing: s.currentDrawing))
        showToast("Preparing PDF…")
        let data = PDFExporter.render(pageIDs: ids, notebookID: notebookID, repository: env.repository, settings: m.settings, override: override)
        let name = m.title.replacingOccurrences(of: "/", with: "-") + (allPages ? "" : " – page \(pageIndex + 1)") + ".pdf"
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        do {
            try data.write(to: url, options: .atomic)
            share(url, from: source)
        } catch {
            showError("Could not export: \(error)")
        }
    }

    func exportArchive(from source: UIView) {
        guard let m = metadata else { return }
        session?.saveNow { [weak self] in
            guard let self else { return }
            do {
                let data = try self.env.repository.exportNotebook(self.notebookID)
                let url = FileManager.default.temporaryDirectory.appendingPathComponent(m.title.replacingOccurrences(of: "/", with: "-") + ".inkcalc")
                try data.write(to: url, options: .atomic)
                self.share(url, from: source)
            } catch {
                self.showError("Could not export: \(error)")
            }
        }
    }

    /// Shares this page's strokes and recognized/corrected text for tuning recognition.
    func exportRecognitionSamples(from source: UIView) {
        guard let s = session else { return }
        do {
            let url = try RecognitionSampleExporter.export(records: s.model.expressions, drawing: canvasView.canvas.drawing)
            share(url, from: source)
        } catch {
            showError("Could not export samples: \(error)")
        }
    }

    func share(_ url: URL, from source: UIView) {
        let vc = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        vc.popoverPresentationController?.sourceView = source
        vc.popoverPresentationController?.sourceRect = source.bounds
        present(vc, animated: true)
    }
}
