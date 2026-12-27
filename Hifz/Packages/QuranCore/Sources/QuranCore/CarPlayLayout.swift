import Foundation

public enum CarPlayLayout {
    /// Splits items 1...count into contiguous groups so no list shows more than
    /// `maxItems` rows. Some cars show only 12 rows, so 30 juz become 10 groups of 3.
    public static func buckets(count: Int, maxItems: Int) -> [ClosedRange<Int>] {
        guard count > 0 else { return [] }
        let limit = max(1, maxItems)
        if count <= limit { return (1...count).map { $0...$0 } }
        let size = Int((Double(count) / Double(limit)).rounded(.up))
        return stride(from: 1, through: count, by: size).map { $0...min(count, $0 + size - 1) }
    }
}
