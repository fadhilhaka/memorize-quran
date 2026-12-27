import Foundation

/// How a memorization session walks through a range.
public enum MemorizationMethod: String, Codable, CaseIterable, Sendable {
    /// Each ayah on its own, repeated, then the whole range joined together.
    case ayahByAyah
    /// The "chain" method: ayah 1, ayah 2, then 1–2, ayah 3, then 1–3, and so on.
    case chain
    /// The whole range played through, for review of passages already memorized.
    case wholeRange
}

public struct MemorizationSettings: Hashable, Codable, Sendable {
    public var method: MemorizationMethod
    /// Times each ayah (or each chain link) is heard. At least 1.
    public var repeatsPerAyah: Int
    /// Passes over the full range at the end (ayah by ayah), or in total (whole range).
    public var rangeRepeats: Int
    /// Silence after each pass, as a multiple of what was just played, so the
    /// listener can recite it back. 0 turns it off.
    public var recitationGap: Double
    /// Short spoken prompts ("Ayah 5, three times") so no one has to look at a screen.
    public var spokenCues: Bool

    public init(
        method: MemorizationMethod = .ayahByAyah,
        repeatsPerAyah: Int = 3,
        rangeRepeats: Int = 2,
        recitationGap: Double = 0,
        spokenCues: Bool = true
    ) {
        self.method = method
        self.repeatsPerAyah = max(1, repeatsPerAyah)
        self.rangeRepeats = max(0, rangeRepeats)
        self.recitationGap = max(0, recitationGap)
        self.spokenCues = spokenCues
    }

    /// Defaults for a review pass in the car: whole range, once, with a prompt.
    public static let review = MemorizationSettings(method: .wholeRange, repeatsPerAyah: 1, rangeRepeats: 1)
}

/// A spoken prompt. The app turns these into words in the listener's language.
public enum SessionCue: Hashable, Sendable {
    case ayah(Int, times: Int)
    case link(AyahRange, times: Int)
    case wholeRange(AyahRange, times: Int)
    case sessionComplete
}

public enum PlaybackStep: Hashable, Sendable {
    case cue(SessionCue)
    /// Play `segment` from the chapter file. `pass` counts from 1.
    case play(segment: AyahRange, pass: Int, of: Int)
    /// Silence after `segment`, `multiplier` times its length.
    case gap(after: AyahRange, multiplier: Double)

    public var segment: AyahRange? {
        switch self {
        case let .play(segment, _, _): return segment
        case let .gap(segment, _): return segment
        case .cue: return nil
        }
    }

    public var isPlay: Bool {
        if case .play = self { return true }
        return false
    }
}

public enum RepeatPlanner {
    public static func steps(for range: AyahRange, settings: MemorizationSettings) -> [PlaybackStep] {
        var steps: [PlaybackStep] = []
        let r = settings.repeatsPerAyah

        func passes(_ segment: AyahRange, _ times: Int) {
            guard times > 0 else { return }
            for pass in 1...times {
                steps.append(.play(segment: segment, pass: pass, of: times))
                if settings.recitationGap > 0 {
                    steps.append(.gap(after: segment, multiplier: settings.recitationGap))
                }
            }
        }

        func cue(_ c: SessionCue) {
            if settings.spokenCues { steps.append(.cue(c)) }
        }

        switch settings.method {
        case .ayahByAyah:
            for ayah in range.ayahs {
                cue(.ayah(ayah, times: r))
                passes(AyahRange(surah: range.surah, start: ayah, end: ayah), r)
            }
            if range.count > 1 && settings.rangeRepeats > 0 {
                cue(.wholeRange(range, times: settings.rangeRepeats))
                passes(range, settings.rangeRepeats)
            }

        case .chain:
            for ayah in range.ayahs {
                cue(.ayah(ayah, times: r))
                passes(AyahRange(surah: range.surah, start: ayah, end: ayah), r)
                if ayah > range.start {
                    let link = AyahRange(surah: range.surah, start: range.start, end: ayah)
                    cue(.link(link, times: r))
                    passes(link, r)
                }
            }

        case .wholeRange:
            let times = max(1, settings.rangeRepeats)
            cue(.wholeRange(range, times: times))
            passes(range, times)
        }

        cue(.sessionComplete)
        return steps
    }

    /// Recitation and gap time for the plan, in milliseconds. Spoken cues are not counted.
    public static func estimatedDurationMs(of steps: [PlaybackStep], timeline: AyahTimeline) -> Int {
        var total = 0.0
        for step in steps {
            switch step {
            case let .play(segment, _, _):
                total += Double(timeline.durationMs(of: segment))
            case let .gap(segment, multiplier):
                total += Double(timeline.durationMs(of: segment)) * multiplier
            case .cue:
                break
            }
        }
        return Int(total.rounded())
    }

    /// Index of the first step of the next ayah or link after `index`, so
    /// "next" on a steering wheel skips the remaining repeats of the current one.
    public static func nextBlockIndex(in steps: [PlaybackStep], after index: Int) -> Int? {
        guard index < steps.count else { return nil }
        let current = steps[index].segment
        var j = index + 1
        while j < steps.count {
            if case let .play(segment, _, _) = steps[j], segment != current {
                if j > 0, case .cue = steps[j - 1], j - 1 > index { return j - 1 }
                return j
            }
            j += 1
        }
        return nil
    }

    /// Index of the first pass of the block that contains `index`, so "previous" restarts it.
    public static func blockStartIndex(in steps: [PlaybackStep], containing index: Int) -> Int {
        guard index < steps.count, let segment = steps[index].segment else { return index }
        var j = index
        while j > 0, steps[j - 1].segment == segment { j -= 1 }
        return j
    }
}
