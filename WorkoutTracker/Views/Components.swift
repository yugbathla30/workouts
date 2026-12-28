import SwiftUI
import UIKit

/// Number field that writes to its binding on every keystroke.
///
/// `TextField(value:format:)` only commits when the field loses focus or Return is pressed –
/// the number pad has no Return key, so tapping ✓ right after typing could save the *old* value.
struct NumberField<Value: Numeric & LosslessStringConvertible>: View {
    let placeholder: String
    @Binding var value: Value?
    var decimal: Bool = false

    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        TextField(placeholder, text: $text)
            .keyboardType(decimal ? .decimalPad : .numberPad)
            .focused($focused)
            .onAppear { text = Self.format(value) }
            .onChange(of: text) { _, new in
                let cleaned = new.replacingOccurrences(of: ",", with: ".")
                if cleaned.isEmpty { value = nil }
                else if let v = Value(cleaned) { value = v }
                // An in-progress entry such as "2." keeps the last valid value.
            }
            .onChange(of: value) { _, new in
                // Reflect outside changes (e.g. "Use suggestion") without fighting the user's typing.
                if !focused, Self.format(new) != text { text = Self.format(new) }
            }
            .onChange(of: focused) { _, isFocused in
                if !isFocused { text = Self.format(value) }
            }
    }

    private static func format(_ v: Value?) -> String {
        guard let v else { return "" }
        var s = String(describing: v)
        if s.hasSuffix(".0") { s.removeLast(2) }   // 10.0 → 10
        return s
    }
}

extension View {
    /// Adds a "Done" button above the number pad (which has no Return key) and lets scrolling dismiss it.
    func numberPadDoneButton() -> some View {
        self
            .scrollDismissesKeyboard(.interactively)
            .toolbar {
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") {
                        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder),
                                                        to: nil, from: nil, for: nil)
                    }
                    .bold()
                }
            }
    }
}
