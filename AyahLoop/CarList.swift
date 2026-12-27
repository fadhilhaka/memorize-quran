/// Fits long lists into the number of rows a car allows, which can be as few as 12.
enum CarList {
    /// Consecutive groups, at most `limit` of them, that cover `count` rows.
    static func groups(count: Int, limit: Int) -> [Range<Int>] {
        guard count > 0 else { return [] }
        let size = max(1, (count + max(1, limit) - 1) / max(1, limit))
        return stride(from: 0, to: count, by: size).map { $0..<min(count, $0 + size) }
    }

    /// The ayahs to list: all of them, or as many as fit, from a few before the current one.
    static func window(around ayah: Int, count: Int, limit: Int) -> ClosedRange<Int> {
        let rows = min(count, max(1, limit))
        let first = min(max(1, ayah - rows / 4), count - rows + 1)
        return first...(first + rows - 1)
    }
}
