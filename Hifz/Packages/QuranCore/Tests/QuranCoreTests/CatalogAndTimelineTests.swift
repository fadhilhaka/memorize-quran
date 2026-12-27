import XCTest
@testable import QuranCore

final class CatalogTests: XCTestCase {
    func testCatalogHas114SurahsAnd6236Ayahs() {
        XCTAssertEqual(SurahCatalog.all.count, 114)
        XCTAssertEqual(SurahCatalog.all.map(\.ayahCount).reduce(0, +), SurahCatalog.totalAyahs)
        XCTAssertEqual(SurahCatalog.all.map(\.id), Array(1...114))
    }

    func testRevelationPlaces() {
        XCTAssertEqual(SurahCatalog.surah(1)?.revelation, .meccan)
        XCTAssertEqual(SurahCatalog.surah(2)?.revelation, .medinan)
        XCTAssertEqual(SurahCatalog.all.filter { $0.revelation == .medinan }.count, 28)
    }

    func testJuzLookup() {
        XCTAssertEqual(SurahCatalog.juz(of: VerseKey(surah: 1, ayah: 1)), 1)
        XCTAssertEqual(SurahCatalog.juz(of: VerseKey(surah: 2, ayah: 141)), 1)
        XCTAssertEqual(SurahCatalog.juz(of: VerseKey(surah: 2, ayah: 142)), 2)
        XCTAssertEqual(SurahCatalog.juz(of: VerseKey(surah: 2, ayah: 255)), 3)
        XCTAssertEqual(SurahCatalog.juz(of: VerseKey(surah: 18, ayah: 75)), 16)
        XCTAssertEqual(SurahCatalog.juz(of: VerseKey(surah: 114, ayah: 6)), 30)
    }

    func testAyahsPerJuzCoverEveryAyah() {
        XCTAssertEqual(SurahCatalog.ayahsPerJuz.count, 30)
        XCTAssertEqual(SurahCatalog.ayahsPerJuz.reduce(0, +), 6236)
        XCTAssertTrue(SurahCatalog.ayahsPerJuz.allSatisfy { $0 > 0 })
    }

    func testSurahsInJuz() {
        XCTAssertEqual(SurahCatalog.surahs(inJuz: 1).map(\.id), [1, 2])
        XCTAssertEqual(SurahCatalog.surahs(inJuz: 2).map(\.id), [2])
        XCTAssertEqual(SurahCatalog.surahs(inJuz: 29).map(\.id), Array(67...77))
        XCTAssertEqual(SurahCatalog.surahs(inJuz: 30).map(\.id), Array(78...114))
        XCTAssertTrue(SurahCatalog.surahs(inJuz: 31).isEmpty)
    }

    func testValidity() {
        XCTAssertTrue(SurahCatalog.isValid(VerseKey(surah: 2, ayah: 286)))
        XCTAssertFalse(SurahCatalog.isValid(VerseKey(surah: 2, ayah: 287)))
        XCTAssertFalse(SurahCatalog.isValid(VerseKey(surah: 115, ayah: 1)))
    }
}

final class VerseKeyTests: XCTestCase {
    func testParsing() {
        XCTAssertEqual(VerseKey("2:255"), VerseKey(surah: 2, ayah: 255))
        XCTAssertNil(VerseKey("2-255"))
        XCTAssertNil(VerseKey("0:1"))
        XCTAssertNil(VerseKey("abc"))
        XCTAssertEqual(VerseKey(surah: 67, ayah: 3).description, "67:3")
    }

    func testOrdering() {
        XCTAssertLessThan(VerseKey(surah: 1, ayah: 7), VerseKey(surah: 2, ayah: 1))
        XCTAssertLessThan(VerseKey(surah: 2, ayah: 1), VerseKey(surah: 2, ayah: 2))
    }

    func testRangeNormalizesAndContains() {
        let r = AyahRange(surah: 1, start: 5, end: 2)
        XCTAssertEqual(r.start, 2)
        XCTAssertEqual(r.end, 5)
        XCTAssertEqual(r.count, 4)
        XCTAssertEqual(r.description, "1:2-5")
        XCTAssertTrue(r.contains(VerseKey(surah: 1, ayah: 3)))
        XCTAssertFalse(r.contains(VerseKey(surah: 2, ayah: 3)))
        XCTAssertEqual(AyahRange(surah: 67, start: 3, end: 3).description, "67:3")
    }
}

final class TimelineTests: XCTestCase {
    let timeline = AyahTimeline(surah: 1, timings: [
        AyahTiming(ayah: 3, startMs: 3000, endMs: 5000),
        AyahTiming(ayah: 1, startMs: 0, endMs: 1000),
        AyahTiming(ayah: 2, startMs: 1200, endMs: 3000),
    ])

    func testSortsTimings() {
        XCTAssertEqual(timeline.timings.map(\.ayah), [1, 2, 3])
    }

    func testAyahAtTime() {
        XCTAssertEqual(timeline.ayah(atMilliseconds: 500), 1)
        XCTAssertEqual(timeline.ayah(atMilliseconds: 1100), 1, "a pause belongs to the ayah that just ended")
        XCTAssertEqual(timeline.ayah(atMilliseconds: 1200), 2)
        XCTAssertEqual(timeline.ayah(atMilliseconds: 2999), 2)
        XCTAssertEqual(timeline.ayah(atMilliseconds: 3000), 3)
        XCTAssertEqual(timeline.ayah(atMilliseconds: 4999), 3)
        XCTAssertNil(timeline.ayah(atMilliseconds: 5000))
        XCTAssertNil(timeline.ayah(atMilliseconds: -1))
    }

    func testBeforeFirstAyahIsNil() {
        let t = AyahTimeline(surah: 1, timings: [AyahTiming(ayah: 1, startMs: 800, endMs: 1500)])
        XCTAssertNil(t.ayah(atMilliseconds: 100))
        XCTAssertEqual(t.ayah(atMilliseconds: 800), 1)
    }

    func testBounds() {
        let b = timeline.bounds(for: AyahRange(surah: 1, start: 1, end: 2))
        XCTAssertEqual(b?.startMs, 0)
        XCTAssertEqual(b?.endMs, 3000)
        XCTAssertEqual(timeline.durationMs(of: AyahRange(surah: 1, start: 2, end: 3)), 3800)
        XCTAssertNil(timeline.bounds(for: AyahRange(surah: 2, start: 1, end: 2)))
        XCTAssertNil(timeline.bounds(for: AyahRange(surah: 1, start: 1, end: 9)))
    }
}
