import SwiftUI

/// Text that turns into a text field when clicked. While it is only text, its row can be dragged.
struct EditableText: View {
    let text: String
    /// Shown while the text is empty.
    let prompt: String
    var allowsEmpty = false
    var startsEditing = false
    var lineLimit = 1
    let onCommit: (String) -> Void

    @State private var isEditing = false
    @State private var draft = ""
    @State private var original = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        Group {
            if isEditing {
                TextField(prompt, text: $draft, axis: .vertical)
                    .textFieldStyle(.plain)
                    .lineLimit(1...max(lineLimit, 4))
                    .focused($isFocused)
                    .onAppear { isFocused = true }
                    .onSubmit(finish)
                    .onExitCommand(perform: cancel)
                    .onChange(of: isFocused) { if !isFocused { finish() } }
                    .task(id: draft) {
                        // Saves while typing, so that nothing is lost if the app quits.
                        guard (try? await Task.sleep(for: .milliseconds(500))) != nil else { return }
                        commit()
                    }
            } else {
                Text(text.isEmpty ? prompt : text)
                    .foregroundStyle(text.isEmpty ? AnyShapeStyle(.tertiary) : AnyShapeStyle(.foreground))
                    .lineLimit(lineLimit)
                    .contentShape(.rect)
                    .onTapGesture(perform: edit)
                    .accessibilityAddTraits(.isButton)
                    .accessibilityAction(.default, edit)
            }
        }
        .onAppear { if startsEditing { edit() } }
    }

    private func edit() {
        draft = text
        original = text
        isEditing = true
    }

    private func finish() {
        guard isEditing else { return }
        commit()
        isEditing = false
    }

    private func cancel() {
        draft = original
        finish()
    }

    private func commit() {
        let value = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard value != text, allowsEmpty || !value.isEmpty else { return }
        onCommit(value)
    }
}
