import Core
import SwiftUI

struct TodoRow: View {
    @Environment(AppModel.self) private var model
    let todo: Todo
    let color: Color
    var lineLimit = 3
    /// Shows the day of completion at the end of the row.
    var showsCompletionDate = false

    @State private var isHovered = false
    @State private var isPickingEmoji = false

    private var isCompleted: Bool { todo.completedAt != nil }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 7) {
            Button(isCompleted ? "Reopen" : "Complete", systemImage: isCompleted ? "checkmark.circle.fill" : "circle") {
                model.perform { try $0.setCompleted(todo.id, !isCompleted) }
            }
            .foregroundStyle(isCompleted ? AnyShapeStyle(color) : AnyShapeStyle(.secondary))
            .contentTransition(.symbolEffect(.replace))
            .help(completionHelp)

            if let emoji = todo.emoji {
                Button { isPickingEmoji = true } label: { Text(emoji) }
                    .accessibilityLabel("Emoji \(emoji)")
            }

            EditableText(text: todo.title, prompt: "To-do", lineLimit: lineLimit) { title in
                model.perform { try $0.updateTodo(todo.id) { $0.title = title } }
            }
            .strikethrough(isCompleted)
            .foregroundStyle(isCompleted ? AnyShapeStyle(.secondary) : AnyShapeStyle(.primary))
            .fontWeight(todo.isUrgent && !isCompleted ? .semibold : .regular)

            Spacer(minLength: 0)

            if todo.isUrgent && !isCompleted && !isHovered {
                Image(systemName: "exclamationmark.circle.fill")
                    .foregroundStyle(.red)
                    .accessibilityLabel("Urgent")
            }
            if showsCompletionDate, let date = todo.completedAt {
                Text(date, format: Self.format(for: date, now: model.now))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
                    .fixedSize()
                    .help(completionHelp)
            }
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.plain)
        .padding(.vertical, 4)
        .padding(.horizontal, 6)
        .background(.primary.opacity(isHovered ? 0.05 : 0), in: .rect(cornerRadius: 7))
        .overlay(alignment: .trailing) { if isHovered && !isCompleted { hoverControls } }
        .contentShape(.rect)
        .onHover { isHovered = $0 }
        .popover(isPresented: $isPickingEmoji, arrowEdge: .bottom) {
            EmojiPicker(selection: todo.emoji) { emoji in
                isPickingEmoji = false
                model.perform { try $0.updateTodo(todo.id) { $0.emoji = emoji } }
            }
        }
        // The buttons above only show up under the pointer.
        .accessibilityElement(children: .contain)
        .accessibilityAction(named: todo.isUrgent ? "Not Urgent" : "Urgent", toggleUrgent)
        .accessibilityAction(named: "Emoji") { isPickingEmoji = true }
        .contextMenu {
            if !isCompleted {
                Button(todo.isUrgent ? "Not Urgent" : "Urgent", systemImage: "exclamationmark.circle", action: toggleUrgent)
                Button("Emoji", systemImage: "face.smiling") { isPickingEmoji = true }
                Divider()
            }
            Button("Delete", systemImage: "trash", role: .destructive) {
                model.perform { try $0.deleteTodo(todo.id) }
            }
        }
    }

    private var completionHelp: String {
        guard let date = todo.completedAt else { return "Complete" }
        return "Completed \(date.formatted(date: .abbreviated, time: .shortened))"
    }

    /// The day and month, and the year if it is not the current one.
    private static func format(for date: Date, now: Date) -> Date.FormatStyle {
        let format = Date.FormatStyle.dateTime.day().month(.abbreviated)
        return Calendar.current.isDate(date, equalTo: now, toGranularity: .year) ? format : format.year()
    }

    private var hoverControls: some View {
        HStack(spacing: 6) {
            if todo.emoji == nil {
                Button("Emoji", systemImage: "face.smiling") { isPickingEmoji = true }
                    .help("Emoji")
            }
            Button(todo.isUrgent ? "Not Urgent" : "Urgent",
                   systemImage: todo.isUrgent ? "exclamationmark.circle.fill" : "exclamationmark.circle",
                   action: toggleUrgent)
                .foregroundStyle(todo.isUrgent ? AnyShapeStyle(.red) : AnyShapeStyle(.secondary))
                .help(todo.isUrgent ? "Not Urgent" : "Urgent")
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.plain)
        .foregroundStyle(.secondary)
        .padding(.horizontal, 6)
        .padding(.vertical, 3)
        .background(.regularMaterial, in: .capsule)
        .padding(.trailing, 2)
    }

    private func toggleUrgent() {
        model.perform { try $0.updateTodo(todo.id) { $0.isUrgent.toggle() } }
    }
}
