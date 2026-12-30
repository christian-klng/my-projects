import Core
import SwiftUI

struct ProjectCard: View {
    @Environment(AppModel.self) private var model
    let content: Board.ProjectContent
    let detail: BoardLayout.Detail

    /// Whether a large card has so many to-dos that they need to make room for the plant.
    @State private var listsReachPlant = false

    private var lists: [TodoList] { content.lists.map(\.list) }
    private var color: Color { content.project.color.color }
    private var plantHeight: CGFloat { detail == .large ? 72 : 48 }

    /// To-dos dropped outside of a list go to the end of the first one.
    private var isTodoTarget: Bool {
        guard let list = content.lists.first else { return false }
        return model.dropTarget == .todo(listId: list.id, index: list.current(now: model.now).count)
    }

    private var highlight: some View {
        RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(.tint, lineWidth: 2.5)
    }

    var body: some View {
        card
            .overlay { if model.dropTarget == .project(content.id) { highlight } }
            .areaDrop(list: content.lists.first)
            .modifier(ProjectDrag(project: content.project))
            .environment(\.projectId, content.id)
    }

    @ViewBuilder
    private var card: some View {
        switch detail {
        case .large:
            VStack(alignment: .leading, spacing: 14) {
                ProjectHeader(content: content, detail: detail)
                GeometryReader { geometry in
                    let columns = max(1, min(lists.count, Int((geometry.size.width + 16) / (190 + 16))))
                    ScrollView {
                        listGrid(columns: columns, spacing: 16) { list in
                            TodoListView(content: list, siblings: lists, color: color)
                        }
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    .contentMargins(
                        .trailing, listsReachPlant ? PlantView.width(forHeight: plantHeight) : 0, for: .scrollContent
                    )
                    .onScrollGeometryChange(for: Bool.self) {
                        $0.contentSize.height > $0.containerSize.height - plantHeight
                    } action: { listsReachPlant = $1 }
                }
            }
            .overlay(alignment: .bottomTrailing) { ProjectPlant(content: content, height: plantHeight) }
            .padding(16)
            .cardBackground()
        case .medium:
            VStack(alignment: .leading, spacing: 8) {
                ProjectHeader(content: content, detail: detail)
                GeometryReader { geometry in
                    let layout = ListsLayout(lists: lists.count, in: geometry.size)
                    listGrid(columns: layout.columns, spacing: ListsLayout.spacing) { list in
                        let index = lists.firstIndex { $0.id == list.id } ?? 0
                        TodoListView(
                            content: list, siblings: lists, color: color, lines: layout.lines,
                            shortLines: layout.linesBesideCorner(ofHeight: plantHeight, list: index),
                            shortLineInset: PlantView.width(forHeight: plantHeight), onOpen: open
                        )
                            .frame(
                                height: ListsLayout.headerHeight + CGFloat(layout.lines) * ListsLayout.rowHeight,
                                alignment: .top
                            )
                    }
                }
            }
            .overlay(alignment: .bottomTrailing) { ProjectPlant(content: content, height: plantHeight) }
            .padding(14)
            .cardBackground()
        case .compact:
            compact
        }
    }

    private func listGrid(
        columns: Int, spacing: CGFloat, @ViewBuilder list: @escaping (Board.ListContent) -> some View
    ) -> some View {
        LazyVGrid(
            columns: Array(repeating: GridItem(.flexible(), spacing: spacing, alignment: .top), count: columns),
            alignment: .leading, spacing: spacing
        ) {
            ForEach(content.lists, content: list)
        }
    }

    private var compact: some View {
        ProjectHeader(content: content, detail: detail)
            .padding(.horizontal, 14)
            .frame(maxHeight: .infinity)
            .cardBackground()
            .contentShape(.rect)
            .onTapGesture(perform: open)
            .accessibilityAction(named: "Open", open)
            .overlay { if isTodoTarget { highlight } }
    }

    private func open() {
        withAnimation(.snappy) { model.openedProjectId = content.id }
    }
}

private struct ProjectPlant: View {
    @Environment(AppModel.self) private var model
    let content: Board.ProjectContent
    let height: CGFloat

    var body: some View {
        PlantView(
            plant: Plant(createdAt: content.project.createdAt, completions: content.completions, now: model.now),
            color: content.project.color.color, height: height
        )
    }
}

struct ProjectHeader: View {
    @Environment(AppModel.self) private var model
    let content: Board.ProjectContent
    let detail: BoardLayout.Detail

    @State private var isPickingStyle = false
    @State private var isConfirmingDeletion = false

    private var project: Project { content.project }

    var body: some View {
        HStack(spacing: 10) {
            Button { isPickingStyle = true } label: { ProjectLogo(project: project) }
                .accessibilityLabel("Color, Logo and GitHub")
                .help("Color, Logo and GitHub")
                .popover(isPresented: $isPickingStyle, arrowEdge: .bottom) { ProjectStylePicker(project: project) }

            if detail == .compact {
                Text(project.title.isEmpty ? "Project" : project.title).font(.headline).lineLimit(1)
            } else {
                VStack(alignment: .leading, spacing: 2) {
                    EditableText(
                        text: project.title, prompt: "Project", startsEditing: model.newProjectId == project.id
                    ) { title in
                        model.perform { try $0.updateProject(project.id) { $0.title = title } }
                    }
                    .font(detail == .large ? .title3.weight(.semibold) : .headline)
                    if let repository = project.githubRepo {
                        GitHubStatusView(repository: repository, isDetailed: detail == .large)
                    }
                }
            }

            Spacer(minLength: 0)

            // A project that is alone on screen has this button in the toolbar.
            if detail != .compact, model.projectInView == nil, content.hasRoomForList {
                NewListButton(project: content).foregroundStyle(.secondary)
            }
            switch detail {
            case .large:
                EmptyView()
            case .medium:
                Button("Open", systemImage: "arrow.up.left.and.arrow.down.right") {
                    withAnimation(.snappy) { model.openedProjectId = project.id }
                }
                .foregroundStyle(.secondary)
                .help("Open")
            case .compact:
                counts
            }
            // Larger cards have the plant in their bottom corner.
            if detail == .compact { ProjectPlant(content: content, height: 40) }
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.plain)
        .contentShape(.rect)
        .contextMenu {
            Button("Color, Logo and GitHub", systemImage: "paintpalette") { isPickingStyle = true }
            Button("New List", systemImage: "rectangle.stack.badge.plus") { model.createList(in: project.id) }
                .disabled(!content.hasRoomForList)
            Divider()
            Button("Delete", systemImage: "trash", role: .destructive) { isConfirmingDeletion = true }
        }
        .confirmationDialog("Delete this project and its to-dos?", isPresented: $isConfirmingDeletion) {
            Button("Delete", role: .destructive) { model.perform { try $0.deleteProject(project.id) } }
        }
    }

    private var counts: some View {
        let open = content.lists.flatMap(\.open)
        let urgent = open.count(where: \.isUrgent)
        return HStack(spacing: 8) {
            if urgent > 0 {
                Label { Text(urgent, format: .number) } icon: { Image(systemName: "exclamationmark.circle.fill") }
                    .foregroundStyle(.red)
                    .accessibilityLabel("\(urgent) urgent")
            }
            Label { Text(open.count, format: .number) } icon: { Image(systemName: "circle") }
                .foregroundStyle(.secondary)
                .accessibilityLabel("\(open.count) open")
        }
        .labelStyle(TightLabelStyle())
        .font(.callout.monospacedDigit())
    }
}

private struct TightLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 3) {
            configuration.icon
            configuration.title
        }
    }
}

struct NewListButton: View {
    @Environment(AppModel.self) private var model
    let project: Board.ProjectContent

    var body: some View {
        Button("New List", systemImage: "rectangle.stack.badge.plus") { model.createList(in: project.id) }
            .disabled(!project.hasRoomForList)
            .help("New List")
    }
}

extension Board.ProjectContent {
    var hasRoomForList: Bool { lists.count < TodoList.maximumPerProject }
}

extension View {
    func cardBackground() -> some View { modifier(CardBackground()) }
}

private struct CardBackground: ViewModifier {
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        content
            .background(colorScheme == .dark ? Color(white: 0.17) : .white, in: shape)
            .overlay { shape.strokeBorder(.primary.opacity(0.08)) }
            .shadow(color: .black.opacity(0.05), radius: 8, y: 2)
    }
}
