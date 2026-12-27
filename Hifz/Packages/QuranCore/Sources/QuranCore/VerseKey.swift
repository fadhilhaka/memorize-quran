import Foundation

/// A single ayah address such as `2:255`.
public struct VerseKey: Hashable, Codable, Comparable, CustomStringConvertible, Sendable {
    public let surah: Int
    public let ayah: Int

    public init(surah: Int, ayah: Int) {
        self.surah = surah
        self.ayah = ayah
    }

    /// Parses `"2:255"`. Returns nil for anything else.
    public init?(_ string: String) {
        let parts = string.split(separator: ":")
        guard parts.count == 2,
              let s = Int(parts[0].trimmingCharacters(in: .whitespaces)),
              let a = Int(parts[1].trimmingCharacters(in: .whitespaces)),
              s >= 1, a >= 1 else { return nil }
        self.init(surah: s, ayah: a)
    }

    public var description: String { "\(surah):\(ayah)" }

    public static func < (lhs: VerseKey, rhs: VerseKey) -> Bool {
        lhs.surah == rhs.surah ? lhs.ayah < rhs.ayah : lhs.surah < rhs.surah
    }
}

/// A contiguous run of ayahs inside one surah, inclusive on both ends.
/// Memorization lessons stay inside one surah so one chapter audio file covers them.
public struct AyahRange: Hashable, Codable, CustomStringConvertible, Sendable {
    public let surah: Int
    public let start: Int
    public let end: Int

    /// Swaps the ends if they are reversed and keeps both at 1 or more.
    public init(surah: Int, start: Int, end: Int) {
        let lo = max(1, min(start, end))
        let hi = max(1, max(start, end))
        self.surah = surah
        self.start = lo
        self.end = hi
    }

    public init(single key: VerseKey) {
        self.init(surah: key.surah, start: key.ayah, end: key.ayah)
    }

    public var count: Int { end - start + 1 }
    public var ayahs: ClosedRange<Int> { start...end }
    public var keys: [VerseKey] { ayahs.map { VerseKey(surah: surah, ayah: $0) } }
    public var isSingleAyah: Bool { start == end }

    public func contains(_ key: VerseKey) -> Bool {
        key.surah == surah && ayahs.contains(key.ayah)
    }

    /// `"67:1-5"`, or `"67:3"` for one ayah.
    public var description: String {
        isSingleAyah ? "\(surah):\(start)" : "\(surah):\(start)-\(end)"
    }
}
