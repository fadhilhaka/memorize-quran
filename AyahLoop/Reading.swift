import Foundation

enum TajwidRule: String, Decodable, CaseIterable {
    case wasl = "hamzat_wasl", sunLam = "lam_shamsiyyah"
    case natural = "madd_2", stopping = "madd_246", necessary = "madd_6"
    case qalqalah, ghunnah, ikhfa, merge = "idghaam_no_ghunnah"

    var guide: (title: String, explanation: String) {
        switch self {
        case .wasl: return ("Hamzat al-wasl", "When joining from the previous word, skip the opening sound. Pronounce it when starting here.")
        case .sunLam: return ("Lam shamsiyyah", "Blend the lam into the doubled sun letter that follows it.")
        case .natural: return ("Natural madd", "Stretch this vowel for two counts.")
        case .stopping: return ("Madd when stopping", "When stopping here, hold the vowel for two, four or six counts.")
        case .necessary: return ("Madd lazim", "Hold the vowel for six counts.")
        case .qalqalah: return ("Qalqalah", "Let the consonant echo lightly when it has no vowel, including when you stop on it. Do not add a vowel.")
        case .ghunnah: return ("Ghunnah", "Hold the nasal sound of the doubled nun for two counts.")
        case .ikhfa: return ("Ikhfa", "Soften the n sound before the next letter, keeping a nasal sound for two counts.")
        case .merge: return ("Idgham without ghunnah", "Here, merge the n into the following lam without a nasal hold.")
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
    let latin: String
    let startMS: Int
    let endMS: Int
    let marks: [Mark]
}

extension Selection {
    private struct Readings: Decodable { let verses: [String: [ReadingWord]] }
    private static let readings: [String: [ReadingWord]] = {
        guard let url = Bundle.main.url(forResource: "Readings", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let book = try? JSONDecoder().decode(Readings.self, from: data) else { return [:] }
        return book.verses
    }()
    var words: [ReadingWord] { Self.readings["\(surah.rawValue):\(ayah)"] ?? [] }
}

struct ReadingPosition {
    enum Phase { case listen, recall, repeatAyah }
    let phase: Phase
    let milliseconds: Int?

    init(mode: Mode, elapsed: TimeInterval, duration: TimeInterval) {
        guard duration > 0, duration.isFinite, elapsed.isFinite, elapsed >= 0, elapsed < duration else {
            phase = .listen; milliseconds = nil; return
        }
        let clip = mode == .practice ? duration / 3 : duration
        if elapsed < clip {
            phase = .listen
            milliseconds = Int((elapsed * 1000).rounded())
        } else if elapsed < 2 * clip {
            phase = .recall
            milliseconds = nil
        } else {
            phase = .repeatAyah
            milliseconds = Int(((elapsed - 2 * clip) * 1000).rounded())
        }
    }

    func wordIndex(in words: [ReadingWord]) -> Int? {
        guard let milliseconds, let i = words.lastIndex(where: { $0.startMS <= milliseconds }) else { return nil }
        if milliseconds < words[i].endMS { return i }
        return i + 1 < words.count && words[i + 1].startMS - words[i].endMS <= 10 ? i : nil
    }
}
