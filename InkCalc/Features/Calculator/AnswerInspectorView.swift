import SwiftUI
import InkRecognition
import NotebookCore
import MathEngine

/// State for the popover that inspects and corrects one answer.
@MainActor
final class AnswerInspectorModel: ObservableObject {
    let id: UUID
    let session: PageSession
    weak var controller: NotebookViewController?
    @Published var editedText: String

    init(id: UUID, session: PageSession, controller: NotebookViewController) {
        self.id = id
        self.session = session
        self.controller = controller
        editedText = session.record(id)?.effectiveText ?? ""
    }

    var record: ExpressionRecord? { session.record(id) }
    var display: AnswerDisplay? { session.answers[id] }

    var kindText: String {
        switch display?.kind {
        case .exact?: return "Exact"
        case .approximate?: return "Approximate"
        case .undefined?: return "Undefined"
        case .unsupported?: return "Not supported yet"
        case .error?: return "Could not calculate"
        case .needsConfirmation?: return "Needs checking"
        case .equation?: return "Equation"
        case .definition?: return "Definition"
        case nil: return ""
        }
    }

    func applyCorrection() {
        let t = editedText.trimmingCharacters(in: .whitespaces)
        session.updateRecord(id) { r in
            r.correctedText = (t.isEmpty || t == r.recognizedText) ? nil : t
            r.confirmed = true
        }
        objectWillChange.send()
    }

    func confirm() {
        session.updateRecord(id) { $0.confirmed = true }
        objectWillChange.send()
    }

    func revert() {
        session.updateRecord(id) { r in r.correctedText = nil; r.confirmed = false }
        editedText = record?.recognizedText ?? ""
    }

    func toggleHidden() {
        session.updateRecord(id) { $0.isHidden.toggle() }
        controller?.dismiss(animated: true)
    }

    func resetPosition() {
        session.updateRecord(id) { r in r.answerOffsetX = 0; r.answerOffsetY = 0 }
    }

    func copy() {
        UIPasteboard.general.string = display?.text
        controller?.dismiss(animated: true)
    }

    func solve() {
        session.solve(id)
        objectWillChange.send()
    }

    func graph() {
        controller?.dismiss(animated: true)
        controller?.graphFromExpression(id)
    }

    /// Writes the answer as a permanent text annotation and hides the live answer.
    func convertToAnnotation() {
        guard let r = record, let d = display else { return }
        let box = TextBox(frame: InkRect(x: r.anchor.x + r.answerOffsetX, y: r.anchor.y + r.answerOffsetY, width: 200, height: r.lineHeight * 1.2),
                          text: d.text, fontSize: max(14, r.lineHeight * 0.8), isMath: false, isConvertedAnswer: true)
        session.mutateModel { m in
            m.textBoxes.append(box)
            if let i = m.expressions.firstIndex(where: { $0.id == r.id }) { m.expressions[i].isHidden = true }
        }
        controller?.dismiss(animated: true)
    }

    func delete() {
        session.deleteRecord(id)
        controller?.dismiss(animated: true)
    }
}

struct AnswerInspectorView: View {
    @ObservedObject var model: AnswerInspectorModel

    var body: some View {
        NavigationStack {
            Form {
                if let d = model.display {
                    Section("Result") {
                        HStack(alignment: .firstTextBaseline) {
                            Text(d.text).font(.title2.monospacedDigit()).textSelection(.enabled)
                            Spacer()
                            Text(model.kindText).font(.caption).foregroundStyle(.secondary)
                        }
                        if let alt = d.alternate {
                            Text("≈ \(alt)").font(.body.monospacedDigit()).foregroundStyle(.secondary)
                        }
                        if !d.detail.isEmpty {
                            Text(d.detail).font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                }
                Section {
                    TextField("Expression", text: $model.editedText)
                        .font(.body.monospaced())
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .onSubmit { model.applyCorrection() }
                    if let interpreted = model.display?.interpretedAs {
                        LabeledContent("Interpreted as", value: interpreted).font(.footnote)
                    }
                    if let r = model.record, r.source == .handwriting {
                        LabeledContent("Recognition confidence", value: "\(Int((r.confidence * 100).rounded()))%").font(.footnote)
                    }
                    HStack {
                        Button("Use This") { model.applyCorrection() }
                        if model.display?.kind == .needsConfirmation {
                            Spacer()
                            Button("It's Correct") { model.confirm() }
                        }
                        if model.record?.correctedText != nil {
                            Spacer()
                            Button("Revert", role: .destructive) { model.revert() }
                        }
                    }
                } header: {
                    Text("Read as")
                } footer: {
                    Text("Fix a misread symbol here. The correction applies until the handwriting changes.")
                }
                Section {
                    if model.display?.kind == .equation {
                        Button { model.solve() } label: { Label("Solve", systemImage: "equal.circle") }
                    }
                    Button { model.graph() } label: { Label("Graph", systemImage: "chart.xyaxis.line") }
                    Button { model.copy() } label: { Label("Copy Result", systemImage: "doc.on.doc") }
                    Button { model.convertToAnnotation() } label: { Label("Convert to Text", systemImage: "character.cursor.ibeam") }
                    Button { model.resetPosition() } label: { Label("Reset Position", systemImage: "arrow.counterclockwise") }
                    Button { model.toggleHidden() } label: { Label("Hide Answer", systemImage: "eye.slash") }
                    Button(role: .destructive) { model.delete() } label: { Label("Stop Calculating This", systemImage: "xmark.circle") }
                }
            }
            .navigationTitle("Answer")
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}
