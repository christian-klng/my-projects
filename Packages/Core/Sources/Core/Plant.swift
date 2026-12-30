import Foundation

/// The plant of a project. It grows when more than one to-do is completed in a calendar week and
/// shrinks after a week without any.
///
/// The stage is always calculated from the completion dates. So it is the same on every Mac, and it
/// is right even if the app was closed for weeks.
public struct Plant: Equatable, Sendable {
    public static let lastStage = 11
    private static let maximumGrowthPerWeek = 3

    /// From 0, a seedling, to `lastStage`.
    public let stage: Int
    public let completedThisWeek: Int

    /// - Parameters:
    ///   - completions: When the to-dos of the project were completed, in any order.
    ///   - timeZone: Decides when a week starts. Weeks run from Monday to Sunday.
    public init(createdAt: Date, completions: [Date], now: Date, timeZone: TimeZone = .current) {
        let calendar = Calendar.weeks(in: timeZone)
        func week(of date: Date) -> Date { calendar.startOfWeek(for: date) }

        let counts = Dictionary(completions.map { (week(of: $0), 1) }, uniquingKeysWith: +)
        let firstWeek = week(of: createdAt)
        let currentWeek = week(of: now)
        var stage = 0
        var current = firstWeek
        while current <= currentWeek {
            let count = counts[current] ?? 0
            // A week without a completed to-do only counts once it is over, and never when the
            // project was just created.
            let canShrink = current != currentWeek && current != firstWeek
            let change = count == 0 ? (canShrink ? -1 : 0) : min(count - 1, Self.maximumGrowthPerWeek)
            stage = min(max(stage + change, 0), Self.lastStage)
            current = calendar.date(byAdding: .weekOfYear, value: 1, to: current)!
        }
        self.stage = stage
        completedThisWeek = counts[currentWeek] ?? 0
    }
}

extension Calendar {
    /// A calendar whose weeks run from Monday to Sunday.
    static func weeks(in timeZone: TimeZone) -> Calendar {
        var calendar = Calendar(identifier: .iso8601)
        calendar.timeZone = timeZone
        return calendar
    }

    func startOfWeek(for date: Date) -> Date { dateInterval(of: .weekOfYear, for: date)!.start }
}
