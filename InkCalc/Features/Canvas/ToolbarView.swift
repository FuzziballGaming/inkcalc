import UIKit
import PencilKit

enum DrawingToolKind: String, CaseIterable {
    case pen, pencil, marker, eraser, pixelEraser, lasso
}

protocol ToolbarViewDelegate: AnyObject {
    func toolbarSelectedTool(_ tool: DrawingToolKind)
    func toolbarSelectedMode(_ mode: InteractionMode)
    func toolbarColorChanged(_ color: UIColor)
    func toolbarWidthChanged(_ width: CGFloat)
    func toolbarUndo()
    func toolbarRedo()
    func toolbarToggleMath()
    func toolbarInsertImage()
    func toolbarInsertGraph()
    func toolbarInsertTypedMath()
    func toolbarToggleFingerDrawing()
}

/// Compact floating toolbar for the writing interface.
final class ToolbarView: UIView {
    weak var delegate: ToolbarViewDelegate?
    private let stack = UIStackView()
    private var toolButtons: [DrawingToolKind: UIButton] = [:]
    private var modeButtons: [String: UIButton] = [:]
    let colorWell = UIColorWell()
    private let widthButton = UIButton(type: .system)
    private let mathButton = UIButton(type: .system)
    private let eraserButton = UIButton(type: .system)
    private let shapeButton = UIButton(type: .system)
    let undoButton = UIButton(type: .system)
    let redoButton = UIButton(type: .system)
    private let fingerButton = UIButton(type: .system)
    /// Shown state of the finger-drawing switch; the controller owns the setting.
    var fingerDrawing = false { didSet { updateFingerButton() } }

    private(set) var selectedTool: DrawingToolKind = .pen
    private(set) var mode: InteractionMode = .draw
    var mathOn = true { didSet { updateMathButton() } }

    override init(frame: CGRect) {
        super.init(frame: frame)
        let blur = UIVisualEffectView(effect: UIBlurEffect(style: .systemChromeMaterial))
        blur.layer.cornerRadius = 12
        blur.layer.cornerCurve = .continuous
        blur.clipsToBounds = true
        blur.translatesAutoresizingMaskIntoConstraints = false
        addSubview(blur)
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.12
        layer.shadowRadius = 8
        layer.shadowOffset = CGSize(width: 0, height: 2)

        stack.axis = .horizontal
        stack.spacing = 2
        stack.alignment = .center
        stack.translatesAutoresizingMaskIntoConstraints = false
        blur.contentView.addSubview(stack)
        NSLayoutConstraint.activate([
            blur.leadingAnchor.constraint(equalTo: leadingAnchor), blur.trailingAnchor.constraint(equalTo: trailingAnchor),
            blur.topAnchor.constraint(equalTo: topAnchor), blur.bottomAnchor.constraint(equalTo: bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: blur.contentView.leadingAnchor, constant: 8),
            stack.trailingAnchor.constraint(equalTo: blur.contentView.trailingAnchor, constant: -8),
            stack.topAnchor.constraint(equalTo: blur.contentView.topAnchor, constant: 4),
            stack.bottomAnchor.constraint(equalTo: blur.contentView.bottomAnchor, constant: -4),
        ])

        addTool(.pen, "pencil.tip", "Pen")
        addTool(.pencil, "pencil", "Pencil")
        addTool(.marker, "highlighter", "Highlighter")
        eraserButton.setImage(UIImage(systemName: "eraser"), for: .normal)
        eraserButton.accessibilityLabel = "Eraser"
        eraserButton.menu = UIMenu(children: [
            UIAction(title: "Stroke Eraser", image: UIImage(systemName: "eraser")) { [weak self] _ in self?.select(.eraser) },
            UIAction(title: "Pixel Eraser", image: UIImage(systemName: "eraser.line.dashed")) { [weak self] _ in self?.select(.pixelEraser) },
        ])
        eraserButton.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            self.select(self.selectedTool == .pixelEraser ? .pixelEraser : .eraser)
        }, for: .primaryActionTriggered)
        style(eraserButton)
        toolButtons[.eraser] = eraserButton
        toolButtons[.pixelEraser] = eraserButton
        stack.addArrangedSubview(eraserButton)
        addTool(.lasso, "lasso", "Lasso")
        addSeparator()

        colorWell.supportsAlpha = false
        colorWell.selectedColor = .label
        colorWell.addAction(UIAction { [weak self] _ in
            if let c = self?.colorWell.selectedColor { self?.delegate?.toolbarColorChanged(c) }
        }, for: .valueChanged)
        colorWell.widthAnchor.constraint(equalToConstant: 30).isActive = true
        stack.addArrangedSubview(colorWell)
        widthButton.setImage(UIImage(systemName: "lineweight"), for: .normal)
        widthButton.accessibilityLabel = "Stroke width"
        widthButton.showsMenuAsPrimaryAction = true
        widthButton.menu = UIMenu(title: "Width", children: [("Fine", 1.5), ("Medium", 3.0), ("Bold", 6.0), ("Extra bold", 12.0)].map { name, w in
            UIAction(title: name) { [weak self] _ in self?.delegate?.toolbarWidthChanged(CGFloat(w)) }
        })
        style(widthButton)
        stack.addArrangedSubview(widthButton)
        addSeparator()

        addMode(.mathSelect, key: "select", "function", "Select and calculate")
        shapeButton.setImage(UIImage(systemName: "square.on.circle"), for: .normal)
        shapeButton.accessibilityLabel = "Shapes"
        shapeButton.showsMenuAsPrimaryAction = true
        shapeButton.menu = UIMenu(title: "Shapes", children: [
            UIAction(title: "Straight Line", image: UIImage(systemName: "line.diagonal")) { [weak self] _ in self?.selectMode(.shape(.line)) },
            UIAction(title: "Arrow", image: UIImage(systemName: "arrow.up.right")) { [weak self] _ in self?.selectMode(.shape(.arrow)) },
            UIAction(title: "Rectangle", image: UIImage(systemName: "rectangle")) { [weak self] _ in self?.selectMode(.shape(.rectangle)) },
            UIAction(title: "Ellipse", image: UIImage(systemName: "circle")) { [weak self] _ in self?.selectMode(.shape(.ellipse)) },
        ])
        style(shapeButton)
        modeButtons["shape"] = shapeButton
        stack.addArrangedSubview(shapeButton)
        addMode(.text, key: "text", "textformat", "Text")
        addMode(.arrange, key: "arrange", "hand.point.up.left", "Move objects")
        addSeparator()

        undoButton.setImage(UIImage(systemName: "arrow.uturn.backward"), for: .normal)
        undoButton.accessibilityLabel = "Undo"
        undoButton.addAction(UIAction { [weak self] _ in self?.delegate?.toolbarUndo() }, for: .primaryActionTriggered)
        redoButton.setImage(UIImage(systemName: "arrow.uturn.forward"), for: .normal)
        redoButton.accessibilityLabel = "Redo"
        redoButton.addAction(UIAction { [weak self] _ in self?.delegate?.toolbarRedo() }, for: .primaryActionTriggered)
        for b in [undoButton, redoButton] { style(b); stack.addArrangedSubview(b) }
        addSeparator()

        fingerButton.addAction(UIAction { [weak self] _ in self?.delegate?.toolbarToggleFingerDrawing() }, for: .primaryActionTriggered)
        style(fingerButton)
        stack.addArrangedSubview(fingerButton)
        updateFingerButton()

        let insert = UIButton(type: .system)
        insert.setImage(UIImage(systemName: "plus.circle"), for: .normal)
        insert.accessibilityLabel = "Insert"
        insert.showsMenuAsPrimaryAction = true
        insert.menu = UIMenu(title: "Insert", children: [
            UIAction(title: "Graph", image: UIImage(systemName: "chart.xyaxis.line")) { [weak self] _ in self?.delegate?.toolbarInsertGraph() },
            UIAction(title: "Typed Calculation", image: UIImage(systemName: "keyboard")) { [weak self] _ in self?.delegate?.toolbarInsertTypedMath() },
            UIAction(title: "Photo", image: UIImage(systemName: "photo")) { [weak self] _ in self?.delegate?.toolbarInsertImage() },
        ])
        style(insert)
        stack.addArrangedSubview(insert)

        mathButton.addAction(UIAction { [weak self] _ in self?.delegate?.toolbarToggleMath() }, for: .primaryActionTriggered)
        style(mathButton)
        stack.addArrangedSubview(mathButton)
        updateMathButton()
        refreshSelection()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    private func updateFingerButton() {
        fingerButton.setImage(UIImage(systemName: fingerDrawing ? "hand.draw.fill" : "hand.draw"), for: .normal)
        fingerButton.tintColor = fingerDrawing ? tintColor : .secondaryLabel
        fingerButton.accessibilityLabel = "Draw with Finger"
        fingerButton.accessibilityValue = fingerDrawing ? "On" : "Off"
    }

    private func style(_ b: UIButton) {
        b.widthAnchor.constraint(equalToConstant: 38).isActive = true
        b.heightAnchor.constraint(equalToConstant: 38).isActive = true
        b.layer.cornerRadius = 8
        b.layer.cornerCurve = .continuous
        b.tintColor = .label
    }

    private func addSeparator() {
        let v = UIView()
        v.backgroundColor = .separator
        v.widthAnchor.constraint(equalToConstant: 1).isActive = true
        v.heightAnchor.constraint(equalToConstant: 22).isActive = true
        let wrap = UIView()
        wrap.addSubview(v)
        v.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([v.centerXAnchor.constraint(equalTo: wrap.centerXAnchor), v.centerYAnchor.constraint(equalTo: wrap.centerYAnchor),
                                     wrap.widthAnchor.constraint(equalToConstant: 9), wrap.heightAnchor.constraint(equalToConstant: 30)])
        stack.addArrangedSubview(wrap)
    }

    private func addTool(_ t: DrawingToolKind, _ symbol: String, _ label: String) {
        let b = UIButton(type: .system)
        b.setImage(UIImage(systemName: symbol), for: .normal)
        b.accessibilityLabel = label
        b.addAction(UIAction { [weak self] _ in self?.select(t) }, for: .primaryActionTriggered)
        style(b)
        toolButtons[t] = b
        stack.addArrangedSubview(b)
    }

    private func addMode(_ m: InteractionMode, key: String, _ symbol: String, _ label: String) {
        let b = UIButton(type: .system)
        b.setImage(UIImage(systemName: symbol), for: .normal)
        b.accessibilityLabel = label
        b.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            self.selectMode(self.mode == m ? .draw : m)
        }, for: .primaryActionTriggered)
        style(b)
        modeButtons[key] = b
        stack.addArrangedSubview(b)
    }

    func select(_ t: DrawingToolKind) {
        selectedTool = t
        mode = .draw
        delegate?.toolbarSelectedMode(.draw)
        delegate?.toolbarSelectedTool(t)
        refreshSelection()
    }

    func selectMode(_ m: InteractionMode) {
        mode = m
        delegate?.toolbarSelectedMode(m)
        refreshSelection()
    }

    private func refreshSelection() {
        let highlight = UIColor.tintColor.withAlphaComponent(0.16)
        for (kind, b) in toolButtons {
            let on = mode == .draw && (kind == selectedTool || (b === eraserButton && (selectedTool == .eraser || selectedTool == .pixelEraser)))
            b.backgroundColor = on ? highlight : .clear
            b.accessibilityTraits = on ? [.button, .selected] : .button
        }
        eraserButton.setImage(UIImage(systemName: selectedTool == .pixelEraser ? "eraser.line.dashed" : "eraser"), for: .normal)
        for (key, b) in modeButtons {
            let on: Bool
            switch (key, mode) {
            case ("select", .mathSelect), ("text", .text), ("arrange", .arrange): on = true
            case ("shape", .shape): on = true
            default: on = false
            }
            b.backgroundColor = on ? highlight : .clear
        }
    }

    private func updateMathButton() {
        mathButton.setImage(UIImage(systemName: mathOn ? "x.squareroot" : "x.squareroot"), for: .normal)
        mathButton.backgroundColor = mathOn ? UIColor.tintColor.withAlphaComponent(0.16) : .clear
        mathButton.tintColor = mathOn ? .tintColor : .secondaryLabel
        mathButton.accessibilityLabel = mathOn ? "Math answers on" : "Math answers off"
    }
}
