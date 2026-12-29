import CoreGraphics
import Testing
@testable import Core

struct BoardLayoutTests {
    @Test(arguments: [
        // One project uses the whole window.
        (1, CGSize(width: 1068, height: 636), BoardLayout.Detail.large, 1),
        // Side by side in a wide window, below each other in a narrow one.
        (2, CGSize(width: 1068, height: 636), .large, 2),
        (2, CGSize(width: 500, height: 1000), .large, 1),
        // More projects or less room mean less detail.
        (4, CGSize(width: 1068, height: 636), .medium, 2),
        (6, CGSize(width: 1068, height: 636), .medium, 3),
        (6, CGSize(width: 1880, height: 1000), .large, 3),
        (2, CGSize(width: 288, height: 500), .medium, 1),
        (20, CGSize(width: 1068, height: 636), .compact, 5),
        (3, CGSize(width: 268, height: 200), .compact, 1),
    ])
    func detailFollowsTheRoom(count: Int, size: CGSize, detail: BoardLayout.Detail, columns: Int) {
        let layout = BoardLayout(projects: count, in: size)
        #expect(layout.detail == detail)
        #expect(layout.columns == columns)
    }

    /// Checks many windows, because cards that are too small or cut off are easy to miss by eye.
    @Test func cardsAlwaysFit() {
        for count in 1...12 {
            for width in stride(from: 268, through: 2500, by: 61) {
                for height in stride(from: 150, through: 1400, by: 67) {
                    let size = CGSize(width: width, height: height)
                    let layout = BoardLayout(projects: count, in: size)
                    let widths = (0..<count).map { layout.cardWidth(at: $0, of: count, in: size.width) }
                    #expect(widths.min()! >= layout.detail.minimumSize.width)
                    guard layout.detail != .compact else { continue }
                    let rows = CGFloat((count + layout.columns - 1) / layout.columns)
                    #expect(layout.cardHeight >= layout.detail.minimumSize.height)
                    #expect(rows * layout.cardHeight + (rows - 1) * BoardLayout.spacing <= size.height + 0.01)
                }
            }
        }
    }

    @Test func lastRowFillsTheWidth() {
        let layout = BoardLayout(projects: 5, in: CGSize(width: 1068, height: 636))
        #expect(layout.columns == 3)
        let widths = (0..<5).map { layout.cardWidth(at: $0, of: 5, in: 1068).rounded() }
        #expect(widths == [345, 345, 345, 526, 526])
    }

    @Test func listsShareTheCard() {
        #expect(ListsLayout(lists: 1, in: CGSize(width: 240, height: 140)).lines == 4)
        let four = ListsLayout(lists: 4, in: CGSize(width: 260, height: 140))
        #expect(four.columns == 2)
        #expect(four.lines == 1)
        #expect(ListsLayout(lists: 4, in: CGSize(width: 600, height: 140)).columns == 4)
    }

    @Test func onlyLinesInTheCornerMakeRoom() {
        // 24 for the title, four lines of 24 and 20 to spare.
        let one = ListsLayout(lists: 1, in: CGSize(width: 240, height: 140))
        #expect(one.linesBesideCorner(ofHeight: 20, list: 0) == 0)
        #expect(one.linesBesideCorner(ofHeight: 44, list: 0) == 1)
        #expect(one.linesBesideCorner(ofHeight: 48, list: 0) == 2)
        #expect(one.linesBesideCorner(ofHeight: 500, list: 0) == 5)

        let four = ListsLayout(lists: 4, in: CGSize(width: 260, height: 140))
        #expect((0..<4).map { four.linesBesideCorner(ofHeight: 48, list: $0) } == [0, 0, 0, 1])
        // With three lists in two columns, the corner is free.
        let three = ListsLayout(lists: 3, in: CGSize(width: 260, height: 140))
        #expect((0..<3).map { three.linesBesideCorner(ofHeight: 48, list: $0) } == [0, 0, 0])
    }
}
