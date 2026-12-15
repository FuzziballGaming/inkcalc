import SwiftUI
import NotebookCore

struct GraphEditorResult {
    var functions: [GraphFunction]
    var parameters: [String: Double]
    var viewport: GraphViewport
}

/// Sheet for creating or editing a graph: functions, colors, visibility,
/// window and parameter sliders.
struct GraphEditorView: View {
    let suggestions: [String]
    let freeParameters: [String]
    let onDone: (GraphEditorResult?) -> Void

    @State private var functions: [GraphFunction]
    @State private var parameters: [String: Double]
    @State private var viewport: GraphViewport
    @State private var newText = ""

    init(item: GraphItem?, suggestions: [String], freeParameters: [String], onDone: @escaping (GraphEditorResult?) -> Void) {
        self.suggestions = suggestions
        self.freeParameters = freeParameters
        self.onDone = onDone
        _functions = State(initialValue: item?.functions ?? [])
        var p = item?.parameters ?? [:]
        for name in freeParameters where p[name] == nil { p[name] = 1 }
        _parameters = State(initialValue: p)
        _viewport = State(initialValue: item?.viewport ?? GraphViewport())
    }

    private func nextColor() -> String {
        NotebookViewController.graphPalette[functions.count % NotebookViewController.graphPalette.count]
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ForEach($functions) { $f in
                        HStack {
                            ColorPicker("", selection: Binding(get: { Color(uiColor: UIColor(hex: f.colorHex) ?? .systemBlue) },
                                                              set: { f.colorHex = UIColor($0).hexString }), supportsOpacity: false)
                                .labelsHidden()
                            TextField("y = …", text: $f.text)
                                .font(.body.monospaced())
                                .autocorrectionDisabled()
                                .textInputAutocapitalization(.never)
                            Toggle("", isOn: $f.isVisible).labelsHidden()
                        }
                    }
                    .onDelete { functions.remove(atOffsets: $0) }
                    HStack {
                        TextField("Add a function, e.g. y = x² - 4", text: $newText)
                            .font(.body.monospaced())
                            .autocorrectionDisabled()
                            .textInputAutocapitalization(.never)
                            .onSubmit(add)
                        Button("Add", action: add).disabled(newText.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                } header: {
                    Text("Functions")
                } footer: {
                    Text("Use y = …, f(x) = …, or an expression in x. Names defined on the page can be used.")
                }
                let unused = suggestions.filter { s in !functions.contains { $0.text == s } }
                if !unused.isEmpty {
                    Section("From this page") {
                        ForEach(unused, id: \.self) { s in
                            Button { functions.append(GraphFunction(text: s, colorHex: nextColor())) } label: {
                                Label(s, systemImage: "plus").font(.body.monospaced())
                            }
                        }
                    }
                }
                if !parameters.isEmpty {
                    Section("Sliders") {
                        ForEach(parameters.keys.sorted(), id: \.self) { name in
                            VStack(alignment: .leading) {
                                Text("\(name) = \(String(format: "%.2f", parameters[name] ?? 0))").font(.footnote.monospaced())
                                Slider(value: Binding(get: { parameters[name] ?? 0 }, set: { parameters[name] = $0 }), in: -10...10)
                            }
                        }
                    }
                }
                Section("Window") {
                    windowRow("x", min: $viewport.xMin, max: $viewport.xMax)
                    windowRow("y", min: $viewport.yMin, max: $viewport.yMax)
                    Button("Standard window") { viewport = GraphViewport() }
                }
            }
            .navigationTitle(functions.isEmpty ? "New Graph" : "Graph")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { onDone(nil) } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        add()
                        onDone(GraphEditorResult(functions: functions, parameters: parameters, viewport: viewport))
                    }
                }
            }
        }
    }

    private func add() {
        let t = newText.trimmingCharacters(in: .whitespaces)
        guard !t.isEmpty else { return }
        functions.append(GraphFunction(text: t, colorHex: nextColor()))
        newText = ""
    }

    private func windowRow(_ axis: String, min: Binding<Double>, max: Binding<Double>) -> some View {
        HStack {
            Text(axis).font(.body.monospaced()).frame(width: 20)
            TextField("min", value: min, format: .number).keyboardType(.numbersAndPunctuation)
            Text("to")
            TextField("max", value: max, format: .number).keyboardType(.numbersAndPunctuation)
        }
    }
}
