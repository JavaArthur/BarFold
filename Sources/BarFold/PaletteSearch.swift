import SwiftUI

/// Route result navigation through the field editor so IME composition keeps
/// priority over the panel's arrow keys, Return and Escape.
struct PaletteSearch: NSViewRepresentable {
    @Binding var query: String
    let focusRequest: Int
    let move: (Int) -> Void
    let submit: () -> Void
    let close: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeNSView(context: Context) -> NSSearchField {
        let field = NSSearchField()
        field.placeholderString = "查找图标或应用"
        field.setAccessibilityLabel("查找图标或应用")
        field.controlSize = .large
        field.delegate = context.coordinator
        return field
    }
    func updateNSView(_ field: NSSearchField, context: Context) {
        context.coordinator.search = self
        if field.stringValue != query { field.stringValue = query }
        if context.coordinator.request != focusRequest {
            context.coordinator.request = focusRequest
            DispatchQueue.main.async { [weak field] in
                guard let field, let window = field.window, window.isVisible else { return }
                window.makeFirstResponder(field)
            }
        }
    }

    final class Coordinator: NSObject, NSSearchFieldDelegate {
        var search: PaletteSearch
        var request: Int?
        init(_ search: PaletteSearch) { self.search = search }
        func controlTextDidChange(_ notification: Notification) {
            if let field = notification.object as? NSSearchField { search.query = field.stringValue }
        }
        func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            guard !textView.hasMarkedText() else { return false }
            switch selector {
            case #selector(NSResponder.moveDown(_:)): search.move(1)
            case #selector(NSResponder.moveUp(_:)): search.move(-1)
            case #selector(NSResponder.insertNewline(_:)): search.submit()
            case #selector(NSResponder.cancelOperation(_:)): search.close()
            default: return false
            }
            return true
        }
    }
}
