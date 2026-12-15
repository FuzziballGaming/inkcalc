import UIKit
import NotebookCore

protocol TextBoxViewDelegate: AnyObject {
    func textBoxChanged(_ view: TextBoxView, text: String)
    func textBoxEnded(_ view: TextBoxView)
}

/// A typed text box on the page. Typed math boxes (isMath) take part in the
/// page's calculations and show an answer like handwritten lines.
final class TextBoxView: UITextView, UITextViewDelegate {
    weak var boxDelegate: TextBoxViewDelegate?
    let boxID: UUID
    private(set) var isMath: Bool

    init(box: TextBox) {
        boxID = box.id
        isMath = box.isMath
        super.init(frame: CGRect(x: box.frame.x, y: box.frame.y, width: box.frame.width, height: box.frame.height), textContainer: nil)
        text = box.text
        font = box.isMath ? .monospacedSystemFont(ofSize: box.fontSize, weight: .regular) : .systemFont(ofSize: box.fontSize)
        backgroundColor = .clear
        textColor = .label
        isScrollEnabled = false
        textContainerInset = UIEdgeInsets(top: 4, left: 2, bottom: 4, right: 2)
        delegate = self
        isEditable = false
        isSelectable = false
        autocorrectionType = box.isMath ? .no : .default
        autocapitalizationType = box.isMath ? .none : .sentences
        smartDashesType = .no
        smartQuotesType = .no
        if box.isMath {
            layer.borderWidth = 1
            layer.borderColor = UIColor.tintColor.withAlphaComponent(0.25).cgColor
            layer.cornerRadius = 4
            accessibilityHint = "Typed calculation"
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    func apply(_ box: TextBox) {
        if !isFirstResponder && text != box.text { text = box.text }
        frame = CGRect(x: box.frame.x, y: box.frame.y, width: box.frame.width, height: max(box.frame.height, sizeThatFits(CGSize(width: box.frame.width, height: .greatestFiniteMagnitude)).height))
    }

    func beginEditing() {
        isEditable = true
        isSelectable = true
        becomeFirstResponder()
    }

    func textViewDidChange(_ textView: UITextView) {
        let fit = sizeThatFits(CGSize(width: bounds.width, height: .greatestFiniteMagnitude))
        if abs(fit.height - bounds.height) > 1 { frame.size.height = fit.height }
        boxDelegate?.textBoxChanged(self, text: text)
    }

    func textViewDidEndEditing(_ textView: UITextView) {
        isEditable = false
        isSelectable = false
        boxDelegate?.textBoxEnded(self)
    }
}
