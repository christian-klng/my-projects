import Core
import SwiftUI

struct TodoListView: View {
    @Environment(AppModel.self) private var model
    let content: Board.ListContent
    let siblings: [TodoList]
    let color: Color
    /// How many lines fit below the title. Without a limit, everything is shown.
    var lines: Int?
    /// How many of the last lines, including the title, end earlier, because something else is beside them.
    var shortLines = 0
    var shortLineInset: CGFloat = 0
    /// Shows the whole project.
    var onOpen: () -> Void = {}

    @State private var showsArchived = false
    @State private var isConfirmingDeletion = false

    private var todos: [Todo] { content.current(now: model.now) }
    private var visible: ArraySlice<Todo> { todos.prefix(lines ?? .max) }
    /// To-dos completed before this week.
    private var archived: [Todo] { content.archived(now: model.now) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            ForEach(Array(visible.enumerated()), id: \.element.id) { index, todo in
                TodoRow(todo: todo, color: color, lineLimit: lines == nil ? 3 : 1)
                    .frame(height: lines == nil ? nil : ListsLayout.rowHeight)
                    .onDrag { model.startDragging(.todo(todo.id)) }
                    .padding(.trailing, inset(ofLine: index))
                    .todoRowDrop(listId: content.id, index: index, isLast: index == visible.count - 1)
            }
            if visible.count < lines ?? .max {
                NewTodoField(listId: content.id)
                    .frame(height: lines == nil ? nil : ListsLayout.rowHeight)
                    .padding(.trailing, inset(ofLine: visible.count))
                    .overlay(alignment: .top) {
                        if todos.isEmpty { InsertionLine(target: .todo(listId: content.id, index: 0)) }
                    }
            }
            if lines == nil && !archived.isEmpty { archive }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .contentShape(.rect)
        .areaDrop(list: content)
    }

    private func inset(ofLine index: Int) -> CGFloat {
        guard let lines, index >= lines - shortLines else { return 0 }
        return shortLineInset
    }

    private var header: some View {
        HStack(spacing: 6) {
            EditableText(text: content.list.title, prompt: "List", allowsEmpty: true) { title in
                model.perform { try $0.updateList(content.id) { $0.title = title } }
            }
            Spacer(minLength: 0)
            if visible.count < todos.count {
                Button("+\(todos.count - visible.count)", action: onOpen)
                    .buttonStyle(.plain)
                    .monospacedDigit()
                    .accessibilityLabel("\(todos.count - visible.count) more")
                    .help("Show All")
            }
        }
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(.secondary)
        .padding(.horizontal, 6)
        .padding(.trailing, inset(ofLine: -1))
        .frame(height: ListsLayout.headerHeight, alignment: .center)
        .contentShape(.rect)
        .contextMenu {
            let index = siblings.firstIndex { $0.id == content.id } ?? 0
            Button("Move Left", systemImage: "arrow.left") {
                model.perform { try $0.moveList(content.id, after: index > 1 ? siblings[index - 2].id : nil) }
            }
            .disabled(index == 0)
            Button("Move Right", systemImage: "arrow.right") {
                model.perform { try $0.moveList(content.id, after: siblings[index + 1].id) }
            }
            .disabled(index >= siblings.count - 1)
            Divider()
            Button("Delete", systemImage: "trash", role: .destructive) {
                if content.open.isEmpty { delete() } else { isConfirmingDeletion = true }
            }
        }
        .confirmationDialog("Delete this list and its to-dos?", isPresented: $isConfirmingDeletion) {
            Button("Delete", role: .destructive, action: delete)
        }
    }

    @ViewBuilder
    private var archive: some View {
        Button {
            withAnimation(.snappy) { showsArchived.toggle() }
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "checkmark")
                Text(archived.count, format: .number)
                Image(systemName: "chevron.right").rotationEffect(.degrees(showsArchived ? 90 : 0))
            }
            .font(.caption.weight(.medium))
            .foregroundStyle(.tertiary)
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(archived.count) completed")

        if showsArchived {
            ForEach(archived) { TodoRow(todo: $0, color: color, showsCompletionDate: true) }
        }
    }

    private func delete() {
        model.perform { try $0.deleteList(content.id) }
    }
}

/// Adds to-dos to a list. It keeps the focus, so several can be typed in a row.
struct NewTodoField: View {
    @Environment(AppModel.self) private var model
    let listId: UUID

    @State private var title = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 7) {
            Image(systemName: "plus.circle")
                .foregroundStyle(.tertiary)
            TextField("New To-do", text: $title, prompt: Text(verbatim: ""))
                .labelsHidden()
                .textFieldStyle(.plain)
                .focused($isFocused)
                .onSubmit {
                    add()
                    isFocused = true
                }
                .onChange(of: isFocused) { if !isFocused { add() } }
        }
        .padding(.vertical, 4)
        .padding(.horizontal, 6)
        .contentShape(.rect)
        .onTapGesture { isFocused = true }
        .help("New To-do")
    }

    private func add() {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return }
        if model.perform({ try $0.createTodo(in: listId, title: title) }) != nil { self.title = "" }
    }
}
