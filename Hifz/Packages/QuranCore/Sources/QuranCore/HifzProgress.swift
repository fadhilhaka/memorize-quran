import Foundation

/// How the listener rated a review, after the session, on the phone.
public enum ReviewRating: String, Codable, CaseIterable, Sendable {
    case again, hard, good, easy
}

/// Order in which new lessons are taken.
public enum MemorizationPath: String, Codable, CaseIterable, Sendable {
    /// Juz 'Amma first: An-Nas, Al-Falaq, ... then backward through the mushaf.
    case fromEnd
    /// From Al-Fatihah forward.
    case fromStart

    public var surahOrder: [Int] {
        switch self {
        case .fromEnd: return Array((1...114).reversed())
        case .fromStart: return Array(1...114)
        }
    }
}

/// A passage the listener has memorized, with its review schedule.
public struct MemorizedPassage: Hashable, Codable, Identifiable, Sendable {
    public var id: UUID
    public var range: AyahRange
    public var addedOn: Date
    public var lastReviewed: Date?
    public var intervalDays: Int
    public var ease: Double
    public var reviewCount: Int
    public var lapses: Int
    public var dueOn: Date

    public init(id: UUID = UUID(), range: AyahRange, addedOn: Date, dueOn: Date) {
        self.id = id
        self.range = range
        self.addedOn = addedOn
        self.lastReviewed = nil
        self.intervalDays = 1
        self.ease = 2.5
        self.reviewCount = 0
        self.lapses = 0
        self.dueOn = dueOn
    }

    /// Recent passages (sabqi) are reviewed often; settled ones (manzil) rotate slowly.
    public var isRecent: Bool { intervalDays < ReviewScheduler.manzilThresholdDays }
}

/// A finished session that still needs the listener's rating. Sessions run in
/// the car can't ask for a rating, so the phone asks next time it opens.
public struct PendingCompletion: Hashable, Codable, Identifiable, Sendable {
    public enum Kind: String, Codable, Sendable { case newLesson, review }
    public var id: UUID
    public var kind: Kind
    public var range: AyahRange
    public var passageID: UUID?
    public var finishedAt: Date

    public init(id: UUID = UUID(), kind: Kind, range: AyahRange, passageID: UUID?, finishedAt: Date) {
        self.id = id
        self.kind = kind
        self.range = range
        self.passageID = passageID
        self.finishedAt = finishedAt
    }
}

public struct HifzProgress: Hashable, Codable, Sendable {
    public var passages: [MemorizedPassage]
    public var path: MemorizationPath
    public var dailyNewAyahs: Int
    /// Most ayahs of manzil review per day, so old review never crowds out the rest.
    public var dailyManzilAyahs: Int
    /// Days with any listening or memorizing, as yyyy-MM-dd.
    public var activeDays: Set<String>
    public var pending: [PendingCompletion]

    public init(
        passages: [MemorizedPassage] = [],
        path: MemorizationPath = .fromEnd,
        dailyNewAyahs: Int = 5,
        dailyManzilAyahs: Int = 40,
        activeDays: Set<String> = [],
        pending: [PendingCompletion] = []
    ) {
        self.passages = passages
        self.path = path
        self.dailyNewAyahs = max(1, dailyNewAyahs)
        self.dailyManzilAyahs = max(1, dailyManzilAyahs)
        self.activeDays = activeDays
        self.pending = pending
    }

    public var memorizedKeys: Set<VerseKey> {
        var keys = Set<VerseKey>()
        for p in passages { keys.formUnion(p.range.keys) }
        return keys
    }

    public var memorizedAyahCount: Int { memorizedKeys.count }

    /// Memorized ayahs in each juz, index 0 = juz 1.
    public var memorizedPerJuz: [Int] {
        var counts = Array(repeating: 0, count: 30)
        for key in memorizedKeys { counts[SurahCatalog.juz(of: key) - 1] += 1 }
        return counts
    }
}

/// Today's three parts of a classic hifz routine.
public struct DailyPlan: Hashable, Sendable {
    /// Sabaq: the next new lesson, if anything is left to memorize.
    public var newLesson: AyahRange?
    /// Sabqi: recent passages that are due.
    public var recentReview: [MemorizedPassage]
    /// Manzil: older passages that are due, capped by `dailyManzilAyahs`.
    public var oldReview: [MemorizedPassage]

    public var isEmpty: Bool { newLesson == nil && recentReview.isEmpty && oldReview.isEmpty }
}

public struct ReviewScheduler: Sendable {
    public static let manzilThresholdDays = 7
    public var calendar: Calendar

    public init(calendar: Calendar = .current) {
        self.calendar = calendar
    }

    public func startOfDay(_ date: Date) -> Date { calendar.startOfDay(for: date) }

    public func day(_ date: Date, plus days: Int) -> Date {
        calendar.date(byAdding: .day, value: days, to: startOfDay(date)) ?? date
    }

    /// A freshly memorized passage is first reviewed the next day.
    public func newPassage(_ range: AyahRange, on date: Date) -> MemorizedPassage {
        MemorizedPassage(range: range, addedOn: date, dueOn: day(date, plus: 1))
    }

    /// A small SM-2 style update: "again" resets to tomorrow, the rest stretch the gap.
    public func review(_ passage: MemorizedPassage, rating: ReviewRating, on date: Date) -> MemorizedPassage {
        var p = passage
        switch rating {
        case .again:
            p.lapses += 1
            p.intervalDays = 1
            p.ease = max(1.3, p.ease - 0.2)
        case .hard:
            p.intervalDays = max(1, Int((Double(p.intervalDays) * 1.2).rounded()))
            p.ease = max(1.3, p.ease - 0.15)
        case .good:
            p.intervalDays = max(p.intervalDays + 1, Int((Double(p.intervalDays) * p.ease).rounded()))
        case .easy:
            p.intervalDays = max(p.intervalDays + 2, Int((Double(p.intervalDays) * p.ease * 1.3).rounded()))
            p.ease += 0.15
        }
        p.reviewCount += 1
        p.lastReviewed = date
        p.dueOn = day(date, plus: p.intervalDays)
        return p
    }

    public func isDue(_ passage: MemorizedPassage, on date: Date) -> Bool {
        startOfDay(passage.dueOn) <= startOfDay(date)
    }

    /// The first unmemorized run of ayahs along the path, at most `dailyNewAyahs` long.
    public func nextNewLesson(in progress: HifzProgress) -> AyahRange? {
        let known = progress.memorizedKeys
        for surahNumber in progress.path.surahOrder {
            guard let surah = SurahCatalog.surah(surahNumber) else { continue }
            var start: Int?
            var end = 0
            for ayah in 1...surah.ayahCount {
                let isKnown = known.contains(VerseKey(surah: surahNumber, ayah: ayah))
                if start == nil {
                    if !isKnown { start = ayah; end = ayah }
                } else if !isKnown && ayah - start! < progress.dailyNewAyahs {
                    end = ayah
                } else {
                    break
                }
            }
            if let s = start { return AyahRange(surah: surahNumber, start: s, end: end) }
        }
        return nil
    }

    public func plan(for progress: HifzProgress, on date: Date) -> DailyPlan {
        let due = progress.passages
            .filter { isDue($0, on: date) }
            .sorted { ($0.dueOn, $0.range.surah, $0.range.start) < ($1.dueOn, $1.range.surah, $1.range.start) }
        let recent = due.filter { $0.isRecent }
        var old: [MemorizedPassage] = []
        var budget = progress.dailyManzilAyahs
        for p in due where !p.isRecent {
            if old.isEmpty || p.range.count <= budget {
                old.append(p)
                budget -= p.range.count
            }
            if budget <= 0 { break }
        }
        return DailyPlan(newLesson: nextNewLesson(in: progress), recentReview: recent, oldReview: old)
    }

    // MARK: Streak

    public func dayKey(_ date: Date) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    /// Consecutive active days ending today, or ending yesterday if today has no activity yet.
    public func streak(in progress: HifzProgress, on date: Date) -> Int {
        var cursor = startOfDay(date)
        if !progress.activeDays.contains(dayKey(cursor)) {
            cursor = day(cursor, plus: -1)
        }
        var count = 0
        while progress.activeDays.contains(dayKey(cursor)) {
            count += 1
            cursor = day(cursor, plus: -1)
        }
        return count
    }
}
