import Foundation

struct Surah: RawRepresentable, CaseIterable, Codable, Hashable, Identifiable {
    static let allCases = catalog.indices.map { Surah(number: $0 + 1) }
    static let fatihah = Surah(number: 1), ikhlas = Surah(number: 112), falaq = Surah(number: 113), nas = Surah(number: 114)
    let rawValue: Int
    var id: Int { rawValue }

    init?(rawValue: Int) {
        guard Self.catalog.indices.contains(rawValue - 1) else { return nil }
        self.rawValue = rawValue
    }

    private init(number: Int) { rawValue = number }

    // One plain number, as in the bookmarks saved before all 114 surahs were here.
    init(from decoder: Decoder) throws {
        let values = try decoder.singleValueContainer()
        guard let surah = Surah(rawValue: try values.decode(Int.self)) else {
            throw DecodingError.dataCorruptedError(in: values, debugDescription: "There is no such surah")
        }
        self = surah
    }

    func encode(to encoder: Encoder) throws {
        var values = encoder.singleValueContainer()
        try values.encode(rawValue)
    }

    var info: (name: String, arabic: String, first: Int, count: Int) {
        let row = Self.catalog[rawValue - 1]
        return (Self.names[rawValue - 1], row.arabic, row.first, row.count)
    }

    /// The names with curved apostrophes: \u{2018} at the start of a word, \u{2019} inside it.
    private static let names = catalog.map { row in
        row.name.split(separator: " ").map { $0.hasPrefix("'") ? "\u{2018}" + $0.dropFirst() : String($0) }.joined(separator: " ")
            .replacingOccurrences(of: "-'", with: "-\u{2018}").replacingOccurrences(of: "'", with: "\u{2019}")
    }

    /// The numbers of its ayahs in the whole Quran, 1 to 6236. The recordings are named by them.
    var recordings: Range<Int> { info.first..<(info.first + info.count) }

    /// About how much room its recordings take at 128 kilobits per second, with the short silence after each ayah.
    var megabytes: Int {
        let seconds = Double(Self.catalog[rawValue - 1].seconds) + 0.6 * Double(info.count)
        return max(1, Int((seconds * 16_000 / 1_000_000).rounded()))
    }
}

enum Mode: String, CaseIterable, Codable {
    case practice = "Practice", listen = "Listen"
    var detail: String { self == .practice ? "Hear each ayah, recite it, hear it again" : "Play each ayah once" }
}

struct Selection: Codable, Equatable {
    static let reciter = "Mishary Rashid Alafasy"
    var surah: Surah = .ikhlas
    var ayah = 1
    var mode: Mode = .practice
    var valid: Bool { (1...surah.info.count).contains(ayah) }
    var title: String { "\(surah.info.name) \u{00B7} Ayah \(ayah)" }
    var recording: Int { surah.info.first + ayah - 1 }

    func moved(by step: Int) -> Selection? {
        var target = self
        target.ayah += step
        return target.valid ? target : nil
    }

    static func restore(_ data: Data?) -> Selection {
        guard let data, let result = try? JSONDecoder().decode(Selection.self, from: data), result.valid else { return Selection() }
        return result
    }
}

/// Finds a surah by name or number, and an ayah by "2:255", "2 255" or "baqarah 255".
struct SurahSearch {
    let surahs: [Surah]
    let ayah: Int?

    init(_ query: String) {
        // Arabic-Indic digits count as digits too.
        let typed = query.map { $0.wholeNumberValue.map(String.init) ?? String($0) }.joined()
        let numbers = typed.split { !$0.isNumber }.compactMap { Int($0) }
        let wanted = Self.keys(typed.filter { !$0.isNumber })
        if let name = wanted.last {
            let ranked = zip(Surah.allCases, Self.names).compactMap { surah, names -> (surah: Surah, rank: Int)? in
                // Exact names come first, then names that begin with what was typed: "nas" is An-Nas before An-Nasr.
                if names.contains(name) { return (surah, 0) }
                if names.contains(where: { name in wanted.contains { name.hasPrefix($0) } }) { return (surah, 1) }
                return names.contains { $0.contains(name) } ? (surah, 2) : nil
            }
            surahs = ranked.sorted { ($0.rank, $0.surah.rawValue) < ($1.rank, $1.surah.rawValue) }.map(\.surah)
            ayah = Self.ayah(numbers.first, in: surahs.first)
        } else if numbers.count > 1 {
            surahs = [Surah(rawValue: numbers[0])].compactMap { $0 }
            ayah = Self.ayah(numbers[1], in: surahs.first)
        } else if let number = numbers.first {
            surahs = Surah.allCases.filter { String($0.rawValue).hasPrefix(String(number)) }
            ayah = nil
        } else {
            surahs = Surah.allCases
            ayah = nil
        }
    }

    private static let names = Surah.allCases.map { keys($0.info.name) + keys($0.info.arabic) }

    private static func ayah(_ number: Int?, in surah: Surah?) -> Int? {
        guard let number, let surah, (1...surah.info.count).contains(number) else { return nil }
        return number
    }

    /// The name as typed and then without its article: letters only, no accents or doubled letters. Common Indonesian
    /// spellings are read as the English ones, so "Al Baqoroh", "albaqarah" and "baqarah" all meet.
    private static func keys(_ text: String) -> [String] {
        var plain = text.folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive], locale: Locale(identifier: "en"))
        for (from, to) in [("sy", "sh"), ("ts", "th"), ("dz", "dh"), ("o", "a"), ("ai", "ay"), ("au", "aw")] {
            plain = plain.replacingOccurrences(of: from, with: to)
        }
        var words = plain.replacingOccurrences(of: "-", with: " ").split(separator: " ")
        words.removeAll { ["surah", "surat", "\u{0633}\u{0648}\u{0631}\u{0629}"].contains($0) }
        func joined(_ parts: ArraySlice<Substring>) -> String {
            var result = ""
            for character in parts.joined() where character.isLetter && character != result.last { result.append(character) }
            return result
        }
        let whole = joined(words[...])
        guard !whole.isEmpty else { return [] }
        let articles: Set<Substring> = ["al", "an", "ar", "as", "ash", "at", "ath", "ad", "adh", "az"]
        if words.count > 1, let first = words.first, articles.contains(first) { return [whole, joined(words.dropFirst())] }
        let arabicArticle = "\u{0627}\u{0644}"
        return whole.hasPrefix(arabicArticle) && whole.count > 4 ? [whole, String(whole.dropFirst(2))] : [whole]
    }
}
