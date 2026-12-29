import Foundation
import Testing
@testable import Core

struct PlantTests {
    private let timeZone = TimeZone(identifier: "Europe/Berlin")!

    private static let histories: [(perWeek: [Int], stage: Int)] = [
        ([0], 0), ([1], 0), ([2], 1), ([3], 2), ([4], 3), ([9], 3),
        // One per week keeps the size.
        ([4, 1, 1, 1, 1], 3),
        // An empty week shrinks it, but not before the week is over.
        ([4, 0], 3), ([4, 0, 0], 2), ([4, 0, 0, 0], 1),
        // It never shrinks below a seedling or grows beyond the last stage.
        ([2, 0, 0, 0, 0, 0, 2], 1), ([4, 4, 4, 4, 4, 0, 1], 10), ([4, 4, 4, 4, 4], 11),
        // The first week never shrinks it.
        ([0, 2], 1),
    ]

    /// Each number is how many to-dos were completed in that week. The last one is the current week.
    @Test(arguments: histories)
    func growsWithCompletedTodos(perWeek: [Int], stage: Int) {
        let monday = date("2026-06-01T08:00:00+02:00")
        let completions = perWeek.enumerated().flatMap { week, count in
            (0..<count).map { monday.addingTimeInterval(Double(week * 7 * 86400 + $0 * 60)) }
        }
        let now = monday.addingTimeInterval(Double((perWeek.count - 1) * 7 * 86400 + 86400))
        let plant = Plant(createdAt: monday, completions: completions.shuffled(), now: now, timeZone: timeZone)
        #expect(plant.stage == stage)
        #expect(plant.completedThisWeek == perWeek.last)
    }

    /// Monday, December 28 to Sunday, January 3 is one week.
    @Test func weekAcrossNewYearIsOneWeek() {
        let plant = Plant(
            createdAt: date("2026-12-28T09:00:00+01:00"),
            completions: [date("2026-12-31T23:59:00+01:00"), date("2027-01-01T00:01:00+01:00")],
            now: date("2027-01-03T23:00:00+01:00"), timeZone: timeZone
        )
        #expect(plant.stage == 1)
        #expect(plant.completedThisWeek == 2)
    }

    @Test func weekStartsOnMondayInTheLocalTimeZone() {
        // Sunday 23:30 and Monday 00:30 in Berlin, although both are Sunday in UTC.
        let completions = [date("2026-06-07T23:30:00+02:00"), date("2026-06-08T00:30:00+02:00")]
        func stage(_ timeZone: TimeZone) -> Int {
            Plant(createdAt: date("2026-06-01T08:00:00+02:00"), completions: completions,
                  now: date("2026-06-08T12:00:00+02:00"), timeZone: timeZone).stage
        }
        #expect(stage(timeZone) == 0)
        #expect(stage(.gmt) == 1)
    }

    /// Weeks with a clock change are an hour shorter or longer.
    @Test func clockChangesDoNotMatter() {
        let created = date("2026-01-05T08:00:00+01:00")
        var calendar = Calendar(identifier: .iso8601)
        calendar.timeZone = timeZone
        let mondays = (0..<52).map { calendar.date(byAdding: .weekOfYear, value: $0, to: created)! }
        let growing = Plant(createdAt: created, completions: mondays.prefix(2).flatMap { [$0, $0] } + mondays.dropFirst(2),
                            now: mondays[51], timeZone: timeZone)
        #expect(growing.stage == 2)
    }

    @Test func longBreakLeavesASeedling() {
        let created = date("2016-01-04T08:00:00+01:00")
        let plant = Plant(createdAt: created, completions: Array(repeating: created, count: 4),
                          now: date("2026-12-29T08:00:00+01:00"), timeZone: timeZone)
        #expect(plant.stage == 0)
    }

    /// A to-do from an older project brings its history along.
    @Test func completionsBeforeTheProjectAreIgnored() {
        let early = date("2026-01-05T08:00:00+01:00")
        let plant = Plant(createdAt: date("2026-06-01T08:00:00+02:00"), completions: [early, early, early],
                          now: date("2026-06-02T08:00:00+02:00"), timeZone: timeZone)
        #expect(plant.stage == 0)
    }

    private func date(_ text: String) -> Date { try! Date(text, strategy: .iso8601) }
}
