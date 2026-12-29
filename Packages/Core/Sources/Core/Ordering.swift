/// Positions of items the user sorts by hand.
enum Ordering {
    /// A position strictly between two neighbors, or `nil` when no number fits between them.
    static func position(after previous: Double?, before next: Double?) -> Double? {
        switch (previous, next) {
        case (nil, nil): return 1
        case let (previous?, nil): return previous + 1
        case let (nil, next?): return next - 1
        case let (previous?, next?):
            let middle = previous + (next - previous) / 2
            return previous < middle && middle < next ? middle : nil
        }
    }
}
