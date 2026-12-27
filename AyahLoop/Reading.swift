import Foundation

enum TajwidRule: String, Decodable, CaseIterable {
    case wasl = "hamzat_wasl", sunLam = "lam_shamsiyyah", silent
    case natural = "madd_2", stopping = "madd_246", joined = "madd_muttasil", separate = "madd_munfasil", necessary = "madd_6"
    case qalqalah, ghunnah, ikhfa, lipIkhfa = "ikhfa_shafawi", iqlab
    case nasalMerge = "idghaam_ghunnah", merge = "idghaam_no_ghunnah", lipMerge = "idghaam_shafawi"
    case sameOrigin = "idghaam_mutajanisayn", nearOrigin = "idghaam_mutaqaribayn"

    var guide: (title: String, explanation: String) {
        switch self {
        case .wasl: return ("Hamzat al-wasl", "When joining from the previous word, skip the opening sound. Pronounce it when starting here.")
        case .sunLam: return ("Lam shamsiyyah", "Blend the lam into the doubled sun letter that follows it.")
        case .silent: return ("Silent letter", "This letter is written but not pronounced.")
        case .natural: return ("Natural madd", "Stretch this vowel for two counts.")
        case .stopping: return ("Madd when stopping", "When stopping here, hold the vowel for two, four or six counts.")
        case .joined: return ("Madd muttasil", "A hamzah follows in the same word. Hold the vowel for four or five counts.")
        case .separate: return ("Madd munfasil", "The next word begins with a hamzah. When joining, hold the vowel for four or five counts.")
        case .necessary: return ("Madd lazim", "Hold the vowel for six counts.")
        case .qalqalah: return ("Qalqalah", "Let the consonant echo lightly when it has no vowel, including when you stop on it. Do not add a vowel.")
        case .ghunnah: return ("Ghunnah", "Hold the nasal sound of the doubled nun or mim for two counts.")
        case .ikhfa: return ("Ikhfa", "Soften the n sound before the next letter, keeping a nasal sound for two counts.")
        case .lipIkhfa: return ("Ikhfa shafawi", "Soften the mim before the following ba, keeping a nasal sound for two counts.")
        case .iqlab: return ("Iqlab", "Before the following ba, turn the n sound into a mim, with a nasal sound for two counts.")
        case .nasalMerge: return ("Idgham with ghunnah", "Merge the n into the letter that follows, keeping a nasal sound for two counts.")
        case .merge: return ("Idgham without ghunnah", "Merge the n into the following lam or ra without a nasal hold.")
        case .lipMerge: return ("Idgham shafawi", "Merge the mim into the following mim, with a nasal sound for two counts.")
        case .sameOrigin: return ("Idgham mutajanisayn", "Merge this letter into the next one, which is formed at the same place in the mouth.")
        case .nearOrigin: return ("Idgham mutaqaribayn", "Merge this letter into the next one, which is formed close to the same place in the mouth.")
        }
    }

    /// Rules that need the following word to be heard.
    var joinsWords: Bool {
        switch self {
        case .merge, .nasalMerge, .lipMerge, .ikhfa, .lipIkhfa, .iqlab, .sameOrigin, .nearOrigin: return true
        default: return false
        }
    }
}

struct ReadingWord: Decodable {
    struct Mark: Decodable {
        let offset: Int
        let length: Int
        let rule: TajwidRule
    }
    let text: String
    /// Missing for the few words whose special signs the Latin hints cannot show.
    let latin: String?
    /// Missing where the timing source could not place the word.
    let timing: Range<Int>?
    let marks: [Mark]

    private enum Key: CodingKey { case text, latin, startMS, endMS, marks }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: Key.self)
        text = try values.decode(String.self, forKey: .text)
        latin = try values.decodeIfPresent(String.self, forKey: .latin)
        marks = try values.decodeIfPresent([Mark].self, forKey: .marks) ?? []
        if let start = try values.decodeIfPresent(Int.self, forKey: .startMS) {
            let end = try values.decode(Int.self, forKey: .endMS)
            guard start >= 0, start < end else {
                throw DecodingError.dataCorruptedError(forKey: .endMS, in: values, debugDescription: "The word ends before it starts")
            }
            timing = start..<end
        } else {
            timing = nil
        }
    }
}

/// The text of one surah at a time, so that opening the app does not read the whole Quran.
final class ReadingBook {
    static let shared = ReadingBook { Bundle.main.url(forResource: $0, withExtension: "json", subdirectory: "Readings") }
    struct Page: Decodable {
        let surah: Int
        /// The line above the first ayah, as Tanzil writes it for this surah. Al-Fatihah has it as its first ayah and At-Tawbah has none.
        let basmalah: String?
        let verses: [[ReadingWord]]
    }
    private let locate: (String) -> URL?
    private let lock = NSLock()
    private var pages: [(surah: Surah, page: Page)] = []

    init(locate: @escaping (String) -> URL?) { self.locate = locate }

    func page(_ surah: Surah) -> Page? {
        lock.lock()
        defer { lock.unlock() }
        if let i = pages.firstIndex(where: { $0.surah == surah }) {
            pages.append(pages.remove(at: i)) // the surah on screen stays in memory while others are being downloaded
            return pages[pages.count - 1].page
        }
        let digits = String(surah.rawValue)
        guard let url = locate(String(repeating: "0", count: 3 - digits.count) + digits),
              let data = try? Data(contentsOf: url),
              let page = try? JSONDecoder().decode(Page.self, from: data),
              page.surah == surah.rawValue, page.verses.count == surah.info.count else { return nil }
        pages.append((surah, page))
        if pages.count > 3 { pages.removeFirst() }
        return page
    }

    func verses(_ surah: Surah) -> [[ReadingWord]] { page(surah)?.verses ?? [] }

    func words(_ surah: Surah, _ ayah: Int) -> [ReadingWord] {
        let verses = self.verses(surah)
        return verses.indices.contains(ayah - 1) ? verses[ayah - 1] : []
    }
}

extension Selection {
    var words: [ReadingWord] { ReadingBook.shared.words(surah, ayah) }
}

/// How long your turn lasts, next to what the reciter took.
enum TurnTime: Int, CaseIterable {
    case asRecited, longer, untilTapped
    var title: String { ["As recited", "Longer", "Until I tap"][rawValue] }
    var note: String { ["As long as the reciter takes.", "About a third longer than the reciter.", "It waits for you at the end."][rawValue] }
    var pace: Double { self == .asRecited ? 1 : 1.35 }
}

/// When everything happens for one ayah, in seconds. The ayah settles before the reciter begins, you gather yourself before
/// your turn, and the words are back before he recites again.
struct Timeline: Equatable {
    static let lead = 0.75, wait = 1.0, back = 0.6
    let mode: Mode
    /// The length of the recording.
    let clip: Double
    var pace = TurnTime.longer.pace
    /// The end of the first recitation, the end of your turn, and the start of the second recitation.
    var first: Double { Self.lead + clip }
    var turn: Double { first + Self.wait + clip * pace }
    var again: Double { turn + Self.back }
    var end: Double { mode == .practice ? again + clip : first }
    /// When the recording starts.
    var voices: [Double] { mode == .practice ? [Self.lead, again] : [Self.lead] }
}

/// Where the recitation is: the part, and the time within the recording, also on your turn, when nothing is heard.
struct ReadingPosition: Equatable {
    enum Phase { case listen, recall, repeatAyah }
    let phase: Phase
    let milliseconds: Double
    /// How far the moment before your turn has gone.
    var ready = 0.0
    /// How much is done of the first recitation, your turn and the second recitation.
    let parts: [Double]

    init(_ timeline: Timeline?, elapsed: TimeInterval) {
        guard let timeline, timeline.clip > 0, elapsed.isFinite, elapsed < timeline.first || timeline.mode == .practice else {
            phase = .listen; milliseconds = (timeline?.clip ?? 0) * 1000; parts = [timeline == nil ? 0 : 1, 0, 0]; return
        }
        let clip = timeline.clip
        if elapsed < timeline.first {
            phase = .listen
            milliseconds = max(0, elapsed - Timeline.lead) * 1000
            parts = [clamp((elapsed - Timeline.lead) / clip), 0, 0]
        } else if elapsed < timeline.turn {
            phase = .recall
            let own = elapsed - timeline.first
            milliseconds = max(0, own - Timeline.wait) / timeline.pace * 1000
            ready = clamp(own / Timeline.wait)
            parts = [1, clamp(own / (timeline.turn - timeline.first)), 0]
        } else {
            phase = .repeatAyah
            milliseconds = max(0, elapsed - timeline.again) * 1000
            parts = [1, 1, clamp((elapsed - timeline.again) / clip)]
        }
    }

    func wordIndex(in words: [ReadingWord]) -> Int? { phase == .recall ? nil : Self.wordIndex(at: Int(milliseconds.rounded()), in: words) }

    static func wordIndex(at milliseconds: Int, in words: [ReadingWord]) -> Int? {
        guard let i = words.lastIndex(where: { ($0.timing?.lowerBound ?? .max) <= milliseconds }),
              let current = words[i].timing else { return nil }
        if milliseconds < current.upperBound { return i }
        // Close the tiny gaps between two words, but never stretch a word over one that has no timing.
        guard i + 1 < words.count, let next = words[i + 1].timing else { return nil }
        return next.lowerBound - current.upperBound <= 10 ? i : nil
    }
}

extension Array where Element == ReadingWord {
    /// Where to start when this word is tapped: at the word, or at the nearest earlier word that has a timing.
    func start(ofWord index: Int) -> Int {
        guard indices.contains(index) else { return 0 }
        return self[...index].last { $0.timing != nil }?.timing?.lowerBound ?? 0
    }

    /// The first word that shows a rule, with the word after it when the rule runs on into that word.
    func example(of rule: TajwidRule) -> [ReadingWord] {
        guard let i = firstIndex(where: { $0.marks.contains { $0.rule == rule } }) else { return [] }
        let runsOn = rule.joinsWords && i + 1 < count
            && self[i].marks.contains { $0.rule == rule && $0.offset + $0.length == self[i].text.utf16.count }
            && self[i + 1].marks.contains { $0.rule == rule && $0.offset == 0 }
        return runsOn ? [self[i], self[i + 1]] : [self[i]]
    }
}
