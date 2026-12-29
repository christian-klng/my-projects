import CoreGraphics

/// Arranges the projects in the window. The less room there is, the less detail each one shows.
public struct BoardLayout: Equatable, Sendable {
    public enum Detail: CaseIterable, Sendable {
        /// All to-dos of all lists.
        case large
        /// The first to-dos of each list.
        case medium
        /// Only the title and the number of to-dos.
        case compact

        /// The smallest card that can show this much detail.
        var minimumSize: CGSize {
            switch self {
            case .large: CGSize(width: 480, height: 380)
            case .medium: CGSize(width: 270, height: 210)
            case .compact: CGSize(width: 200, height: 60)
            }
        }
    }

    public static let spacing: CGFloat = 16

    public let detail: Detail
    public let columns: Int
    public let cardHeight: CGFloat

    /// Finds the most detail with which all projects fit without scrolling. Compact cards may scroll.
    ///
    /// - Parameter size: The room inside the margins.
    public init(projects count: Int, in size: CGSize) {
        for detail in [Detail.large, .medium] {
            if let columns = Self.bestColumns(for: count, detail, in: size) {
                self.detail = detail
                self.columns = columns
                cardHeight = Self.length(size.height, dividedBy: Self.rows(count, columns))
                return
            }
        }
        detail = .compact
        columns = max(1, min(count, Self.maximumColumns(Detail.compact, in: size)))
        cardHeight = Detail.compact.minimumSize.height
    }

    /// The width of the cards in the row of an item. The cards of an incomplete last row are wider.
    public func cardWidth(at index: Int, of count: Int, in width: CGFloat) -> CGFloat {
        let isInLastRow = index / columns == (count - 1) / columns
        let itemsInRow = isInLastRow ? count - index / columns * columns : columns
        return Self.length(width, dividedBy: itemsInRow)
    }

    private static func bestColumns(for count: Int, _ detail: Detail, in size: CGSize) -> Int? {
        let candidates = (1...max(1, min(count, maximumColumns(detail, in: size)))).filter { columns in
            length(size.width, dividedBy: columns) >= detail.minimumSize.width
                && length(size.height, dividedBy: rows(count, columns)) >= detail.minimumSize.height
        }
        // Full rows look calmest. Among those, prefer cards that are neither flat nor narrow.
        return candidates.min { left, right in
            let gaps = (left * rows(count, left) - count, right * rows(count, right) - count)
            return gaps.0 != gaps.1 ? gaps.0 < gaps.1 : room(left) > room(right)
        }

        func room(_ columns: Int) -> CGFloat {
            min(length(size.width, dividedBy: columns) / 1.3, length(size.height, dividedBy: rows(count, columns)))
        }
    }

    private static func maximumColumns(_ detail: Detail, in size: CGSize) -> Int {
        Int((size.width + spacing) / (detail.minimumSize.width + spacing))
    }

    private static func rows(_ count: Int, _ columns: Int) -> Int { max(1, (count + columns - 1) / columns) }

    private static func length(_ total: CGFloat, dividedBy count: Int) -> CGFloat {
        (total - CGFloat(count - 1) * spacing) / CGFloat(count)
    }
}

/// Arranges the lists inside a medium card, and decides how many to-dos each one shows.
public struct ListsLayout: Equatable, Sendable {
    public static let headerHeight: CGFloat = 24
    public static let rowHeight: CGFloat = 24
    public static let spacing: CGFloat = 12
    private static let minimumWidth: CGFloat = 120

    public let columns: Int
    /// The number of lines below the title of each list.
    public let lines: Int
    private let count: Int
    /// The free room below the last row of lists.
    private let remainder: CGFloat

    public init(lists count: Int, in size: CGSize) {
        self.count = count
        columns = max(1, min(count, Int((size.width + Self.spacing) / (Self.minimumWidth + Self.spacing))))
        let rows = CGFloat(max(1, (count + columns - 1) / columns))
        let height = (size.height - (rows - 1) * Self.spacing) / rows
        lines = max(0, Int((height - Self.headerHeight) / Self.rowHeight))
        let used = Self.headerHeight + CGFloat(lines) * Self.rowHeight
        remainder = size.height - rows * used - (rows - 1) * Self.spacing
    }

    /// How many of the last lines of a list are beside something of this height in the bottom right corner.
    /// The title counts as a line, too.
    public func linesBesideCorner(ofHeight height: CGFloat, list index: Int) -> Int {
        guard index == count - 1, count.isMultiple(of: columns) else { return 0 }
        return min(lines + 1, max(0, Int(((height - remainder) / Self.rowHeight).rounded(.up))))
    }
}
