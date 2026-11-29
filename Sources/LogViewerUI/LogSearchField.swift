import AppKit
import SwiftUI

/// A native search field: the system look, a clear button, Escape clears it,
/// and Edit → Find (⌘F) focuses it through `focusRequest`.
public struct LogSearchField: NSViewRepresentable {
    @Environment(\.isEnabled) private var isEnabled
    @Binding var text: String
    var prompt: String
    /// Incremented by the view's Find action to make the field first responder.
    var focusRequest = 0

    public init(text: Binding<String>, prompt: String, focusRequest: Int = 0) {
        self._text = text
        self.prompt = prompt
        self.focusRequest = focusRequest
    }

    public func makeCoordinator() -> Coordinator { Coordinator(self) }

    public func makeNSView(context: Context) -> NSSearchField {
        let field = NSSearchField()
        field.isEnabled = isEnabled
        field.placeholderString = prompt
        field.sendsSearchStringImmediately = true
        field.sendsWholeSearchString = false
        field.delegate = context.coordinator
        field.target = context.coordinator
        field.action = #selector(Coordinator.searched(_:))
        field.stringValue = text
        field.setAccessibilityLabel(prompt)
        field.setContentHuggingPriority(.defaultLow, for: .horizontal)
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return field
    }

    public func updateNSView(_ field: NSSearchField, context: Context) {
        context.coordinator.parent = self
        // Collapsed sections stay mounted to retain their search and scroll
        // state. Their native controls must leave the keyboard focus chain.
        if !isEnabled, field.currentEditor() != nil {
            field.window?.makeFirstResponder(nil)
        }
        field.isEnabled = isEnabled
        if field.stringValue != text { field.stringValue = text }
        if field.placeholderString != prompt {
            field.placeholderString = prompt
            field.setAccessibilityLabel(prompt)
        }
        if focusRequest != context.coordinator.focusRequest {
            context.coordinator.focusRequest = focusRequest
            Task { @MainActor in
                guard field.isEnabled, let window = field.window else { return }
                window.makeFirstResponder(field)
                field.currentEditor()?.selectAll(nil)
            }
        }
    }

    @MainActor
    public final class Coordinator: NSObject, NSSearchFieldDelegate, NSControlTextEditingDelegate {
        var parent: LogSearchField
        var focusRequest: Int

        init(_ parent: LogSearchField) {
            self.parent = parent
            focusRequest = parent.focusRequest
        }

        @objc func searched(_ sender: NSSearchField) {
            if parent.text != sender.stringValue { parent.text = sender.stringValue }
        }

        /// Escape clears the field, and a second Escape releases keyboard
        /// focus — the behaviour every NSSearchField on macOS has.
        @objc(control:textView:doCommandBySelector:)
        public func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
            guard commandSelector == #selector(NSResponder.cancelOperation(_:)) else { return false }
            if parent.text.isEmpty {
                control.window?.makeFirstResponder(nil)
            } else {
                parent.text = ""
            }
            return true
        }

        public func controlTextDidChange(_ notification: Notification) {
            guard let field = notification.object as? NSSearchField else { return }
            if parent.text != field.stringValue { parent.text = field.stringValue }
        }
    }
}
