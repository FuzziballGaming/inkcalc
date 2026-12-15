import SwiftUI
import NotebookCore
import MathEngine

/// Backing state for the collapsible inspector column.
@MainActor
final class InspectorModel: ObservableObject {
    weak var controller: NotebookViewController?
    @Published var showApproximateSign = UserDefaults.standard.bool(forKey: "showApproximateSign") {
        didSet {
            UserDefaults.standard.set(showApproximateSign, forKey: "showApproximateSign")
            controller?.renderAnswers(animated: false)
        }
    }
    @Published private(set) var tick = 0

    func refresh() { tick += 1 }

    var settings: NotebookSettings { controller?.metadata?.settings ?? NotebookSettings() }
    var session: PageSession? { controller?.session }

    func update(_ change: (inout NotebookSettings) -> Void) {
        controller?.updateSettings(change)
        refresh()
    }

    var paper: PaperStyle { session?.model.paper ?? .default }

    func setPaper(_ p: PaperStyle) {
        controller?.session?.mutateModel { $0.paper = p }
        controller?.canvasView.setPaper(p)
        refresh()
    }

    var answers: [(id: UUID, text: String, result: String)] {
        guard let s = session else { return [] }
        return PageCalculator.readingOrder(s.model.expressions).map { r in
            (r.id, r.effectiveText, s.answers[r.id]?.text ?? "")
        }
    }
}

struct InspectorPanel: View {
    @ObservedObject var model: InspectorModel
    @State private var showTraining = false

    var body: some View {
        let _ = model.tick
        NavigationStack {
            Form {
                Section("On this page") {
                    if model.answers.isEmpty {
                        Text("Write an expression and an = sign.").foregroundStyle(.secondary).font(.footnote)
                    }
                    ForEach(model.answers, id: \.id) { a in
                        HStack {
                            Text(a.text).font(.footnote.monospaced()).lineLimit(1)
                            Spacer()
                            Text(a.result).font(.footnote.monospacedDigit()).foregroundStyle(.secondary)
                        }
                    }
                }
                Section("Variables") {
                    let vars = model.session?.variableTable ?? []
                    if vars.isEmpty { Text("None defined").foregroundStyle(.secondary).font(.footnote) }
                    ForEach(vars, id: \.name) { v in
                        LabeledContent(v.name, value: v.value).font(.footnote.monospaced())
                    }
                }
                Section {
                    Picker("Draw with", selection: Binding(
                        get: { model.controller?.pencilOnlyDrawing ?? false },
                        set: { v in model.controller?.pencilOnlyDrawing = v; model.refresh() })) {
                        Text("Finger or Stylus").tag(false)
                        Text("Apple Pencil Only").tag(true)
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                } header: {
                    Text("Input")
                } footer: {
                    Text((model.controller?.pencilOnlyDrawing ?? false)
                         ? "Only Apple Pencil draws. One finger scrolls."
                         : "A finger or stylus draws. Scroll and zoom with two fingers.")
                }
                Section("Calculation") {
                    Toggle("Calculate after =", isOn: Binding(get: { model.settings.autoCalculate }, set: { v in model.update { $0.autoCalculate = v } }))
                    Picker("Angles", selection: Binding(get: { model.settings.math.angleUnit }, set: { v in model.update { $0.math.angleUnit = v } })) {
                        Text("Radians").tag(MathSettings.AngleUnit.radians)
                        Text("Degrees").tag(MathSettings.AngleUnit.degrees)
                    }
                    Toggle("Complex numbers", isOn: Binding(get: { model.settings.math.allowComplex }, set: { v in model.update { $0.math.allowComplex = v } }))
                    Toggle("Show fractions", isOn: Binding(get: { model.settings.format.preferFractions }, set: { v in model.update { $0.format.preferFractions = v } }))
                    Stepper("Significant digits: \(model.settings.format.significantDigits)",
                            value: Binding(get: { model.settings.format.significantDigits }, set: { v in model.update { $0.format.significantDigits = v } }), in: 2...15)
                    Toggle("Fixed decimals", isOn: Binding(get: { model.settings.format.fixedDecimalPlaces != nil },
                                                           set: { v in model.update { $0.format.fixedDecimalPlaces = v ? 2 : nil } }))
                    if let places = model.settings.format.fixedDecimalPlaces {
                        Stepper("Decimal places: \(places)", value: Binding(get: { places }, set: { v in model.update { $0.format.fixedDecimalPlaces = v } }), in: 0...10)
                    }
                    Toggle("Mark approximate answers with ≈", isOn: $model.showApproximateSign)
                    ColorPicker("Answer color", selection: Binding(
                        get: { Color(uiColor: model.controller?.answerColor ?? .systemBlue) },
                        set: { c in model.update { $0.answerColorHex = UIColor(c).hexString } }), supportsOpacity: false)
                }
                Section("Paper") {
                    Picker("Style", selection: Binding(get: { model.paper.kind }, set: { k in var p = model.paper; p.kind = k; model.setPaper(p) })) {
                        ForEach(PaperStyle.Kind.allCases, id: \.self) { Text($0.displayName).tag($0) }
                    }
                    Stepper("Spacing: \(Int(model.paper.spacing)) pt",
                            value: Binding(get: { model.paper.spacing }, set: { v in var p = model.paper; p.spacing = v; model.setPaper(p) }), in: 12...60, step: 2)
                    Toggle("Dark paper", isOn: Binding(get: { model.paper.dark }, set: { v in var p = model.paper; p.dark = v; model.setPaper(p) }))
                }
                Section {
                    Button("Teach InkCalc My Handwriting") { showTraining = true }
                    if let ms = model.session?.lastRecognitionMilliseconds, ms > 0 {
                        LabeledContent("Last recognition", value: String(format: "%.0f ms", ms)).font(.footnote)
                    }
                } header: {
                    Text("Recognition")
                } footer: {
                    Text("Recognition runs on this iPad. Nothing is sent anywhere.")
                }
            }
            .navigationTitle("Inspector")
            .navigationBarTitleDisplayMode(.inline)
        }
        .sheet(isPresented: $showTraining) {
            if let env = model.controller?.env {
                HandwritingTrainingView(store: env.templateStore, classifier: env.recognizer.classifier) {
                    env.recognizer.clearCache()
                    model.controller?.session?.scheduleRecognition(immediately: true)
                }
            }
        }
    }
}
