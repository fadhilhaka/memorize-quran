import Foundation

/// Where one ayah sits inside a full-surah recording, in milliseconds.
public struct AyahTiming: Hashable, Codable, Sendable {
    public let ayah: Int
    public let startMs: Int
    public let endMs: Int

    public init(ayah: Int, startMs: Int, endMs: Int) {
        self.ayah = ayah
        self.startMs = startMs
        self.endMs = max(startMs, endMs)
    }

    public var durationMs: Int { endMs - startMs }
}

/// Ayah timing for one chapter recording. Lets playback loop an ayah or a range
/// inside one surah file and lets the reader highlight the ayah being recited.
public struct AyahTimeline: Hashable, Codable, Sendable {
    public let surah: Int
    public let timings: [AyahTiming]

    public init(surah: Int, timings: [AyahTiming]) {
        self.surah = surah
        self.timings = timings.sorted { $0.startMs < $1.startMs }
    }

    public var isEmpty: Bool { timings.isEmpty }

    public func timing(for ayah: Int) -> AyahTiming? {
        timings.first { $0.ayah == ayah }
    }

    /// The ayah being recited at `ms`. Inside a pause between two ayahs it returns
    /// the ayah that just ended. Before the first ayah (for example the isti'adha)
    /// and after the last one it returns nil.
    public func ayah(atMilliseconds ms: Int) -> Int? {
        guard let first = timings.first, ms >= first.startMs else { return nil }
        var lo = 0
        var hi = timings.count - 1
        while lo < hi {
            let mid = (lo + hi + 1) / 2
            if timings[mid].startMs <= ms { lo = mid } else { hi = mid - 1 }
        }
        let match = timings[lo]
        if lo == timings.count - 1 && ms >= match.endMs { return nil }
        return match.ayah
    }

    /// Start of the first ayah and end of the last ayah in the range.
    public func bounds(for range: AyahRange) -> (startMs: Int, endMs: Int)? {
        guard range.surah == surah,
              let first = timing(for: range.start),
              let last = timing(for: range.end) else { return nil }
        return (first.startMs, last.endMs)
    }

    public func durationMs(of range: AyahRange) -> Int {
        guard let b = bounds(for: range) else { return 0 }
        return b.endMs - b.startMs
    }
}
