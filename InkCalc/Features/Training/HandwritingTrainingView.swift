import SwiftUI
import PencilKit
import InkRecognition

/// Lets the user write each symbol a few times. Samples are stored on the
/// device and used by the recognizer alongside the built-in prototypes.
struct HandwritingTrainingView: View {
    let store: UserTemplateStore
    let classifier: HybridSymbolClassifier
    let onDone: () -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var index = 0
    @State private var drawing = PKDrawing()
    @State private var counts: [SymbolLabel: Int] = [:]
    @State private var confirmReset = false

    private let labels: [SymbolLabel] = [.d0, .d1, .d2, .d3, .d4, .d5, .d6, .d7, .d8, .d9,
                                         .plus, .times, .lparen, .rparen, .sqrt, .pi, .x, .y, .z, .a, .b, .c]

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                Text("Write the symbol below, as you normally would.").font(.callout).foregroundStyle(.secondary)
                Text(labels[index].rawValue).font(.system(size: 56, weight: .light))
                Text("\(counts[labels[index]] ?? store.count(for: labels[index])) samples saved").font(.footnote).foregroundStyle(.secondary)
                TrainingCanvas(drawing: $drawing)
                    .frame(width: 260, height: 260)
                    .background(Color(uiColor: .secondarySystemBackground))
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                HStack(spacing: 20) {
                    Button("Clear") { drawing = PKDrawing() }
                    Button("Save Sample") { save() }.buttonStyle(.borderedProminent).disabled(drawing.strokes.isEmpty)
                    Button("Next Symbol") { advance() }
                }
                Spacer()
            }
            .padding()
            .navigationTitle("Teach My Handwriting")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { onDone(); dismiss() } }
                ToolbarItem(placement: .destructiveAction) { Button("Reset", role: .destructive) { confirmReset = true } }
            }
            .confirmationDialog("Remove all your handwriting samples?", isPresented: $confirmReset, titleVisibility: .visible) {
                Button("Remove Samples", role: .destructive) {
                    store.removeAll(classifier: classifier)
                    counts = [:]
                }
            }
        }
    }

    private func save() {
        let strokes = StrokeConversion.inkStrokes(drawing)
        guard !strokes.isEmpty else { return }
        let label = labels[index]
        store.add(label, strokes: strokes, classifier: classifier)
        counts[label] = store.count(for: label)
        drawing = PKDrawing()
        // Three samples per symbol is a good start; move on automatically.
        if store.count(for: label) % 3 == 0 { advance() }
    }

    private func advance() {
        drawing = PKDrawing()
        index = (index + 1) % labels.count
    }
}

private struct TrainingCanvas: UIViewRepresentable {
    @Binding var drawing: PKDrawing

    func makeUIView(context: Context) -> PKCanvasView {
        let v = PKCanvasView()
        v.drawingPolicy = .anyInput
        v.tool = PKInkingTool(.pen, color: .label, width: 4)
        v.backgroundColor = .clear
        v.delegate = context.coordinator
        return v
    }

    func updateUIView(_ v: PKCanvasView, context: Context) {
        // Only external resets (Clear / Save) push a drawing into the view.
        if drawing.strokes.isEmpty && !v.drawing.strokes.isEmpty { v.drawing = drawing }
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, PKCanvasViewDelegate {
        let parent: TrainingCanvas
        init(_ p: TrainingCanvas) { parent = p }
        func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) {
            parent.drawing = canvasView.drawing
        }
    }
}
