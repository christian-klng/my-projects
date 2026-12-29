import Core
import SwiftUI

struct MainView: View {
    @Environment(AppModel.self) private var model

    private var projects: [Board.ProjectContent] { model.board.projects }
    private var opened: Board.ProjectContent? { projects.first { $0.id == model.openedProjectId } }

    var body: some View {
        Group {
            if let opened {
                ProjectCard(content: opened, detail: .large)
                    .padding(BoardLayout.spacing)
                    .transition(.scale(scale: 0.96).combined(with: .opacity))
            } else if projects.isEmpty {
                Button("New Project", systemImage: "square.grid.2x2", action: model.createProject)
                    .labelStyle(.iconOnly)
                    .buttonStyle(.plain)
                    .font(.system(size: 56, weight: .light))
                    .foregroundStyle(.tertiary)
                    .help("New Project")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                board
            }
        }
        .frame(minWidth: 300, minHeight: 200)
        .background(.primary.opacity(0.03))
        .background(Color(nsColor: .windowBackgroundColor))
        .toolbar(removing: .title)
        .toolbar {
            if opened != nil {
                ToolbarItem(placement: .navigation) {
                    Button("Back", systemImage: "chevron.left") {
                        withAnimation(.snappy) { model.openedProjectId = nil }
                    }
                    .keyboardShortcut("[")
                    .help("Back")
                }
            }
            ToolbarSpacer(.flexible)
            ToolbarItemGroup {
                SyncButton(sync: model.sync)
                newListButton
                Button("New Project", systemImage: "plus", action: model.createProject)
                    .keyboardShortcut("n")
                    .help("New Project")
            }
        }
    }

    /// Adds a list to the project in view. With several projects in view, a menu asks for which one.
    @ViewBuilder
    private var newListButton: some View {
        let symbol = "rectangle.stack.badge.plus"
        if let project = opened ?? (projects.count == 1 ? projects.first : nil) {
            Button("New List", systemImage: symbol) { model.createList(in: project.id) }
                .disabled(!project.hasRoomForList)
                .help("New List")
        } else if !projects.isEmpty {
            Menu("New List", systemImage: symbol) {
                ForEach(projects) { content in
                    let title = content.project.title
                    Button(title.isEmpty ? "Project" : title, systemImage: content.project.symbol) {
                        model.createList(in: content.id)
                    }
                    .disabled(!content.hasRoomForList)
                }
            }
            .menuIndicator(.hidden)
            .help("New List")
        }
    }

    private var board: some View {
        GeometryReader { geometry in
            let margin = BoardLayout.spacing
            let room = CGSize(width: geometry.size.width - 2 * margin, height: geometry.size.height - 2 * margin)
            let layout = BoardLayout(projects: projects.count, in: room)
            ScrollView {
                BoardGrid(layout: layout) {
                    ForEach(projects) { ProjectCard(content: $0, detail: layout.detail) }
                }
                .padding(margin)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }
}

/// Places the cards row by row. The cards stay the same views when the number of columns changes,
/// so they move smoothly and keep their state.
private struct BoardGrid: Layout {
    let layout: BoardLayout

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = (subviews.count + layout.columns - 1) / layout.columns
        return CGSize(
            width: proposal.width ?? 0,
            height: CGFloat(rows) * (layout.cardHeight + BoardLayout.spacing) - BoardLayout.spacing
        )
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (index, subview) in subviews.enumerated() {
            let width = layout.cardWidth(at: index, of: subviews.count, in: bounds.width)
            let column = CGFloat(index % layout.columns)
            let row = CGFloat(index / layout.columns)
            subview.place(
                at: CGPoint(
                    x: bounds.minX + column * (width + BoardLayout.spacing),
                    y: bounds.minY + row * (layout.cardHeight + BoardLayout.spacing)
                ),
                proposal: ProposedViewSize(width: width, height: layout.cardHeight)
            )
        }
    }
}
