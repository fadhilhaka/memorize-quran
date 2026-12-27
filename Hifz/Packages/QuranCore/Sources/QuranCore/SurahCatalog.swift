import Foundation

public enum Revelation: String, Codable, Sendable {
    case meccan, medinan
}

/// Static facts about one surah. These are reference facts (names, ayah counts,
/// place of revelation), not Quran text, so they can ship inside the app.
public struct Surah: Hashable, Codable, Identifiable, Sendable {
    public let id: Int
    public let transliteration: String
    public let arabicName: String
    public let meaning: String
    public let ayahCount: Int
    public let revelation: Revelation

    public var number: Int { id }
    public var fullRange: AyahRange { AyahRange(surah: id, start: 1, end: ayahCount) }
}

public enum SurahCatalog {
    public static let totalAyahs = 6236

    private typealias Row = (String, String, String, Int)

    // (transliteration, Arabic name, meaning, ayah count), in mushaf order.
    private static let rows: [Row] = [
        ("Al-Fatihah", "الفاتحة", "The Opening", 7),
        ("Al-Baqarah", "البقرة", "The Cow", 286),
        ("Ali 'Imran", "آل عمران", "Family of Imran", 200),
        ("An-Nisa", "النساء", "The Women", 176),
        ("Al-Ma'idah", "المائدة", "The Table Spread", 120),
        ("Al-An'am", "الأنعام", "The Cattle", 165),
        ("Al-A'raf", "الأعراف", "The Heights", 206),
        ("Al-Anfal", "الأنفال", "The Spoils of War", 75),
        ("At-Tawbah", "التوبة", "The Repentance", 129),
        ("Yunus", "يونس", "Jonah", 109),
        ("Hud", "هود", "Hud", 123),
        ("Yusuf", "يوسف", "Joseph", 111),
        ("Ar-Ra'd", "الرعد", "The Thunder", 43),
        ("Ibrahim", "إبراهيم", "Abraham", 52),
        ("Al-Hijr", "الحجر", "The Rocky Tract", 99),
        ("An-Nahl", "النحل", "The Bee", 128),
        ("Al-Isra", "الإسراء", "The Night Journey", 111),
        ("Al-Kahf", "الكهف", "The Cave", 110),
        ("Maryam", "مريم", "Mary", 98),
        ("Ta-Ha", "طه", "Ta-Ha", 135),
        ("Al-Anbiya", "الأنبياء", "The Prophets", 112),
        ("Al-Hajj", "الحج", "The Pilgrimage", 78),
        ("Al-Mu'minun", "المؤمنون", "The Believers", 118),
        ("An-Nur", "النور", "The Light", 64),
        ("Al-Furqan", "الفرقان", "The Criterion", 77),
        ("Ash-Shu'ara", "الشعراء", "The Poets", 227),
        ("An-Naml", "النمل", "The Ant", 93),
        ("Al-Qasas", "القصص", "The Stories", 88),
        ("Al-'Ankabut", "العنكبوت", "The Spider", 69),
        ("Ar-Rum", "الروم", "The Romans", 60),
        ("Luqman", "لقمان", "Luqman", 34),
        ("As-Sajdah", "السجدة", "The Prostration", 30),
        ("Al-Ahzab", "الأحزاب", "The Combined Forces", 73),
        ("Saba", "سبأ", "Sheba", 54),
        ("Fatir", "فاطر", "Originator", 45),
        ("Ya-Sin", "يس", "Ya-Sin", 83),
        ("As-Saffat", "الصافات", "Those Who Set the Ranks", 182),
        ("Sad", "ص", "Sad", 88),
        ("Az-Zumar", "الزمر", "The Troops", 75),
        ("Ghafir", "غافر", "The Forgiver", 85),
        ("Fussilat", "فصلت", "Explained in Detail", 54),
        ("Ash-Shura", "الشورى", "The Consultation", 53),
        ("Az-Zukhruf", "الزخرف", "The Ornaments of Gold", 89),
        ("Ad-Dukhan", "الدخان", "The Smoke", 59),
        ("Al-Jathiyah", "الجاثية", "The Crouching", 37),
        ("Al-Ahqaf", "الأحقاف", "The Wind-Curved Sandhills", 35),
        ("Muhammad", "محمد", "Muhammad", 38),
        ("Al-Fath", "الفتح", "The Victory", 29),
        ("Al-Hujurat", "الحجرات", "The Rooms", 18),
        ("Qaf", "ق", "Qaf", 45),
        ("Adh-Dhariyat", "الذاريات", "The Winnowing Winds", 60),
        ("At-Tur", "الطور", "The Mount", 49),
        ("An-Najm", "النجم", "The Star", 62),
        ("Al-Qamar", "القمر", "The Moon", 55),
        ("Ar-Rahman", "الرحمن", "The Beneficent", 78),
        ("Al-Waqi'ah", "الواقعة", "The Inevitable", 96),
        ("Al-Hadid", "الحديد", "The Iron", 29),
        ("Al-Mujadilah", "المجادلة", "The Pleading Woman", 22),
        ("Al-Hashr", "الحشر", "The Exile", 24),
        ("Al-Mumtahanah", "الممتحنة", "She That Is to Be Examined", 13),
        ("As-Saff", "الصف", "The Ranks", 14),
        ("Al-Jumu'ah", "الجمعة", "Friday", 11),
        ("Al-Munafiqun", "المنافقون", "The Hypocrites", 11),
        ("At-Taghabun", "التغابن", "Mutual Disillusion", 18),
        ("At-Talaq", "الطلاق", "Divorce", 12),
        ("At-Tahrim", "التحريم", "The Prohibition", 12),
        ("Al-Mulk", "الملك", "The Sovereignty", 30),
        ("Al-Qalam", "القلم", "The Pen", 52),
        ("Al-Haqqah", "الحاقة", "The Reality", 52),
        ("Al-Ma'arij", "المعارج", "The Ascending Stairways", 44),
        ("Nuh", "نوح", "Noah", 28),
        ("Al-Jinn", "الجن", "The Jinn", 28),
        ("Al-Muzzammil", "المزمل", "The Enshrouded One", 20),
        ("Al-Muddaththir", "المدثر", "The Cloaked One", 56),
        ("Al-Qiyamah", "القيامة", "The Resurrection", 40),
        ("Al-Insan", "الإنسان", "Man", 31),
        ("Al-Mursalat", "المرسلات", "The Emissaries", 50),
        ("An-Naba", "النبأ", "The Tidings", 40),
        ("An-Nazi'at", "النازعات", "Those Who Drag Forth", 46),
        ("'Abasa", "عبس", "He Frowned", 42),
        ("At-Takwir", "التكوير", "The Overthrowing", 29),
        ("Al-Infitar", "الانفطار", "The Cleaving", 19),
        ("Al-Mutaffifin", "المطففين", "The Defrauding", 36),
        ("Al-Inshiqaq", "الانشقاق", "The Sundering", 25),
        ("Al-Buruj", "البروج", "The Mansions of the Stars", 22),
        ("At-Tariq", "الطارق", "The Nightcomer", 17),
        ("Al-A'la", "الأعلى", "The Most High", 19),
        ("Al-Ghashiyah", "الغاشية", "The Overwhelming", 26),
        ("Al-Fajr", "الفجر", "The Dawn", 30),
        ("Al-Balad", "البلد", "The City", 20),
        ("Ash-Shams", "الشمس", "The Sun", 15),
        ("Al-Layl", "الليل", "The Night", 21),
        ("Ad-Duha", "الضحى", "The Morning Hours", 11),
        ("Ash-Sharh", "الشرح", "The Relief", 8),
        ("At-Tin", "التين", "The Fig", 8),
        ("Al-'Alaq", "العلق", "The Clot", 19),
        ("Al-Qadr", "القدر", "The Power", 5),
        ("Al-Bayyinah", "البينة", "The Clear Proof", 8),
        ("Az-Zalzalah", "الزلزلة", "The Earthquake", 8),
        ("Al-'Adiyat", "العاديات", "The Courser", 11),
        ("Al-Qari'ah", "القارعة", "The Calamity", 11),
        ("At-Takathur", "التكاثر", "The Rivalry in World Increase", 8),
        ("Al-'Asr", "العصر", "The Declining Day", 3),
        ("Al-Humazah", "الهمزة", "The Traducer", 9),
        ("Al-Fil", "الفيل", "The Elephant", 5),
        ("Quraysh", "قريش", "Quraysh", 4),
        ("Al-Ma'un", "الماعون", "The Small Kindnesses", 7),
        ("Al-Kawthar", "الكوثر", "The Abundance", 3),
        ("Al-Kafirun", "الكافرون", "The Disbelievers", 6),
        ("An-Nasr", "النصر", "The Divine Support", 3),
        ("Al-Masad", "المسد", "The Palm Fiber", 5),
        ("Al-Ikhlas", "الإخلاص", "The Sincerity", 4),
        ("Al-Falaq", "الفلق", "The Daybreak", 5),
        ("An-Nas", "الناس", "Mankind", 6),
    ]

    private static let medinan: Set<Int> = [
        2, 3, 4, 5, 8, 9, 13, 22, 24, 33, 47, 48, 49, 55, 57, 58, 59, 60,
        61, 62, 63, 64, 65, 66, 76, 98, 99, 110,
    ]

    /// First ayah of each juz, in order (juz 1 starts at 1:1).
    public static let juzStarts: [VerseKey] = {
        let pairs: [(Int, Int)] = [
        (1, 1), (2, 142), (2, 253), (3, 93), (4, 24), (4, 148), (5, 82), (6, 111),
        (7, 88), (8, 41), (9, 93), (11, 6), (12, 53), (15, 1), (17, 1), (18, 75),
        (21, 1), (23, 1), (25, 21), (27, 56), (29, 46), (33, 31), (36, 28), (39, 32),
        (41, 47), (46, 1), (51, 31), (58, 1), (67, 1), (78, 1),
        ]
        return pairs.map { VerseKey(surah: $0.0, ayah: $0.1) }
    }()

    public static let all: [Surah] = rows.enumerated().map { index, row in
        let number = index + 1
        return Surah(
            id: number,
            transliteration: row.0,
            arabicName: row.1,
            meaning: row.2,
            ayahCount: row.3,
            revelation: medinan.contains(number) ? .medinan : .meccan
        )
    }

    public static func surah(_ number: Int) -> Surah? {
        guard (1...all.count).contains(number) else { return nil }
        return all[number - 1]
    }

    public static func isValid(_ key: VerseKey) -> Bool {
        guard let s = surah(key.surah) else { return false }
        return (1...s.ayahCount).contains(key.ayah)
    }

    /// Juz number (1...30) that contains the ayah.
    public static func juz(of key: VerseKey) -> Int {
        var result = 1
        for (index, start) in juzStarts.enumerated() where start <= key {
            result = index + 1
        }
        return result
    }

    /// The surahs that have at least one ayah in the juz, in order.
    public static func surahs(inJuz juz: Int) -> [Surah] {
        guard (1...30).contains(juz) else { return [] }
        let start = juzStarts[juz - 1]
        var lastSurah = 114
        if juz < 30 {
            let next = juzStarts[juz]
            lastSurah = next.ayah == 1 ? next.surah - 1 : next.surah
        }
        return (start.surah...lastSurah).compactMap { surah($0) }
    }

    /// Number of ayahs in each juz, index 0 = juz 1.
    public static let ayahsPerJuz: [Int] = {
        var counts = Array(repeating: 0, count: 30)
        for s in all {
            for a in 1...s.ayahCount {
                counts[juz(of: VerseKey(surah: s.id, ayah: a)) - 1] += 1
            }
        }
        return counts
    }()
}
