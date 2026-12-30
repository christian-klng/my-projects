import Core
import SwiftUI
import UniformTypeIdentifiers

extension UTType {
    static let todo = UTType(exportedAs: "io.github.christian-klng.myprojects.todo")
    static let project = UTType(exportedAs: "io.github.christian-klng.myprojects.project")
}

/// The item being dragged. Drops only accept the app's own types, so it is always set by then.
enum DragItem: Equatable {
    case todo(UUID)
    case project(UUID)
}

enum DropTarget: Equatable {
    /// A place in a list, shown as a line. The index counts the to-dos in front of it.
    case todo(listId: UUID, index: Int)
    /// A project whose place the dragged one takes.
    case project(UUID)
}

extension EnvironmentValues {
    /// The project that a view belongs to.
    @Entry var projectId: UUID?
}

extension AppModel {
    func startDragging(_ item: DragItem) -> NSItemProvider {
        dragged = item
        let (type, id) = switch item {
        case .todo(let id): (UTType.todo, id)
        case .project(let id): (UTType.project, id)
        }
        let provider = NSItemProvider()
        provider.registerDataRepresentation(for: type, visibility: .ownProcess) { completion in
            completion(Data(id.uuidString.utf8), nil)
            return nil
        }
        return provider
    }

    fileprivate func drop() -> Bool {
        defer {
            dragged = nil
            dropTarget = nil
        }
        switch (dragged, dropTarget) {
        case let (.todo(id), .todo(listId, index)):
            let todos = board.projects.flatMap(\.lists).first { $0.id == listId }?.current(now: now) ?? []
            let previous = todos.prefix(index).last { $0.id != id }?.id
            perform { try $0.moveTodo(id, to: listId, after: previous) }
        case let (.project(id), .project(targetId)) where id != targetId:
            let ids = board.projects.map(\.id)
            guard let source = ids.firstIndex(of: id), let target = ids.firstIndex(of: targetId) else { return false }
            let previous = source < target ? targetId : ids.prefix(target).last
            perform { try $0.moveProject(id, after: previous) }
        default:
            return false
        }
        return true
    }
}

/// Accepts to-dos and projects. SwiftUI only asks the innermost view under the pointer, so every view
/// inside a project has to accept projects as well.
private struct ItemDrop: DropDelegate {
    let model: AppModel
    let projectId: UUID?
    let todoTarget: (CGPoint) -> DropTarget?

    private func target(_ info: DropInfo) -> DropTarget? {
        info.hasItemsConforming(to: [.project]) ? projectId.map(DropTarget.project) : todoTarget(info.location)
    }

    func validateDrop(info: DropInfo) -> Bool { target(info) != nil }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        let target = target(info)
        if model.dropTarget != target { model.dropTarget = target }
        return DropProposal(operation: .move)
    }

    func dropExited(info: DropInfo) { model.dropTarget = nil }

    func performDrop(info: DropInfo) -> Bool {
        model.dropTarget = target(info)
        return model.drop()
    }
}

/// Lets to-dos be dropped above or below a row, and shows a line there.
private struct TodoRowDrop: ViewModifier {
    @Environment(AppModel.self) private var model
    @Environment(\.projectId) private var projectId
    @State private var height: CGFloat = 0

    let listId: UUID
    let index: Int
    /// The last row also shows the line below itself.
    let isLast: Bool

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGFloat.self, of: \.size.height) { height = $0 }
            .overlay(alignment: .top) { InsertionLine(target: .todo(listId: listId, index: index)) }
            .overlay(alignment: .bottom) {
                if isLast { InsertionLine(target: .todo(listId: listId, index: index + 1)) }
            }
            .onDrop(of: [.todo, .project], delegate: ItemDrop(model: model, projectId: projectId) { location in
                .todo(listId: listId, index: location.y > height / 2 ? index + 1 : index)
            })
    }
}

private struct AreaDrop: ViewModifier {
    @Environment(AppModel.self) private var model
    @Environment(\.projectId) private var projectId
    let list: Board.ListContent?

    func body(content: Content) -> some View {
        content.onDrop(of: [.todo, .project], delegate: ItemDrop(model: model, projectId: projectId) { _ in
            list.map { .todo(listId: $0.id, index: $0.current(now: model.now).count) }
        })
    }
}

/// Lets a project be dragged by any part of its card. To-dos inside it are still dragged on their own.
struct ProjectDrag: ViewModifier {
    @Environment(AppModel.self) private var model
    let project: Project

    func body(content: Content) -> some View {
        if model.projectInView == nil {
            content.onDrag { model.startDragging(.project(project.id)) } preview: {
                HStack(spacing: 10) {
                    ProjectLogo(project: project)
                    Text(project.title.isEmpty ? "Project" : project.title).font(.headline)
                }
                .padding(10)
            }
        } else {
            // There is no other place to drag it to.
            content
        }
    }
}

struct InsertionLine: View {
    @Environment(AppModel.self) private var model
    let target: DropTarget

    var body: some View {
        if model.dropTarget == target { Capsule().fill(.tint).frame(height: 3) }
    }
}

extension View {
    func todoRowDrop(listId: UUID, index: Int, isLast: Bool) -> some View {
        modifier(TodoRowDrop(listId: listId, index: index, isLast: isLast))
    }

    /// Puts to-dos dropped anywhere on this view at the end of a list.
    func areaDrop(list: Board.ListContent?) -> some View {
        modifier(AreaDrop(list: list))
    }
}
