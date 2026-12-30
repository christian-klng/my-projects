import Foundation

public struct Project: Codable, Identifiable, Hashable, Sendable {
    public let id: UUID
    public var title: String
    public var color = ProjectColor.blue
    /// Name of an SF Symbol, shown when there is no `logo`.
    public var symbol = "folder"
    /// Image data of a custom logo.
    public var logo: Data?
    /// The linked GitHub repository as `owner/name`.
    public var githubRepo: String?
    public internal(set) var position: Double
    public let createdAt: Date
    var deletedAt: Date?
}

public struct TodoList: Codable, Identifiable, Hashable, Sendable {
    public static let maximumPerProject = 4

    public let id: UUID
    public let projectId: UUID
    public var title: String
    public internal(set) var position: Double
    public let createdAt: Date
    var deletedAt: Date?
}

public struct Todo: Codable, Identifiable, Hashable, Sendable {
    public let id: UUID
    public internal(set) var listId: UUID
    public var title: String
    public var emoji: String?
    public var isUrgent = false
    public internal(set) var position: Double
    public internal(set) var completedAt: Date?
    public let createdAt: Date
    var deletedAt: Date?
}

/// Apple's system colors.
public enum ProjectColor: String, Codable, CaseIterable, Sendable {
    case red, orange, yellow, green, mint, teal, cyan, blue, indigo, purple, pink, brown, gray
}

/// Everything the main window shows, in display order.
public struct Board: Equatable, Sendable {
    public struct ProjectContent: Identifiable, Equatable, Sendable {
        public let project: Project
        public let lists: [ListContent]
        /// When to-dos of this project were completed, including deleted ones.
        public let completions: [Date]
        public var id: UUID { project.id }
    }

    public struct ListContent: Identifiable, Equatable, Sendable {
        public let list: TodoList
        /// All to-dos in the order the user chose.
        public let todos: [Todo]
        public var id: UUID { list.id }

        public var open: [Todo] { todos.filter { $0.completedAt == nil } }

        /// Open to-dos and those completed in this week, which stay in their place until the week is over.
        public func current(now: Date, timeZone: TimeZone = .current) -> [Todo] {
            let week = Calendar.weeks(in: timeZone).startOfWeek(for: now)
            return todos.filter { $0.completedAt.map { $0 >= week } ?? true }
        }

        /// To-dos completed before this week, most recently completed first.
        public func archived(now: Date, timeZone: TimeZone = .current) -> [Todo] {
            let week = Calendar.weeks(in: timeZone).startOfWeek(for: now)
            return todos.filter { $0.completedAt.map { $0 < week } ?? false }
                .sorted { $0.completedAt! > $1.completedAt! }
        }
    }

    public let projects: [ProjectContent]

    public init(projects: [ProjectContent] = []) {
        self.projects = projects
    }
}
