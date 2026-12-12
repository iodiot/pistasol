import SwiftUI
import UIKit

/// A short value at the end of a row, such as a court's number. What is in it is mostly there to be replaced, so a
/// touch puts the cursor after it, wherever the finger fell: the first key to delete it is the right one.
struct ShortField: UIViewRepresentable {
    let title: String
    @Binding var text: String
    let keyboard: UIKeyboardType
    /// For one or two digits the cursor has no other place; in a longer text it can be moved once it is there.
    let staysAtEnd: Bool

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> Field {
        let field = Field()
        field.staysAtEnd = staysAtEnd
        field.keyboardType = keyboard
        field.textAlignment = .right
        field.font = UIFontMetrics(forTextStyle: .body).scaledFont(for: UIFont(name: "Georgia", size: 15) ?? .systemFont(ofSize: 15))
        field.adjustsFontForContentSizeCategory = true
        field.textColor = StyleE.ink
        field.tintColor = StyleE.ink
        field.placeholder = String(localized: "Not known", bundle: .app)
        field.accessibilityLabel = title
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        field.addTarget(context.coordinator, action: #selector(Coordinator.typed), for: .editingChanged)
        return field
    }

    func updateUIView(_ field: Field, context: Context) {
        context.coordinator.write = { text = $0 }
        field.isEnabled = context.environment.isEnabled
        if field.text != text { field.text = text }   // another court was picked; the cursor goes after its number
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: Field, context: Context) -> CGSize? {
        CGSize(width: proposal.width ?? 120, height: max(32, uiView.intrinsicContentSize.height))
    }

    @MainActor final class Coordinator: NSObject {
        var write: (String) -> Void = { _ in }
        @objc func typed(_ field: UITextField) { write(field.text ?? "") }
    }

    final class Field: UITextField {
        var staysAtEnd = false
        /// The touch that opened it is still placing the cursor.
        private var isOpening = false

        override func becomeFirstResponder() -> Bool {
            if !isFirstResponder {
                isOpening = true
                Task { [weak self] in
                    try? await Task.sleep(for: .seconds(0.5))
                    self?.isOpening = false
                }
            }
            return super.becomeFirstResponder()
        }

        override func closestPosition(to point: CGPoint) -> UITextPosition? {
            staysAtEnd || isOpening || !isFirstResponder ? endOfDocument : super.closestPosition(to: point)
        }

        /// "Select" and "Paste" over two digits would only cover the row above.
        override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool {
            !staysAtEnd && super.canPerformAction(action, withSender: sender)
        }
    }
}
