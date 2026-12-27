import XCTest
@testable import QuranCore

final class Clock: @unchecked Sendable {
    var date = Date(timeIntervalSince1970: 1_800_000_000)
}

final class StorageTests: XCTestCase {
    var dir: URL!

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: dir)
    }

    func testProgressRoundTrip() throws {
        let store = ProgressStore(fileURL: dir.appendingPathComponent("progress.json"))
        XCTAssertEqual(try store.load(), HifzProgress(), "no file yet gives fresh progress")

        var progress = HifzProgress(path: .fromStart, dailyNewAyahs: 3)
        progress.passages = [MemorizedPassage(range: AyahRange(surah: 1, start: 1, end: 7),
                                              addedOn: Date(timeIntervalSince1970: 1_800_000_000),
                                              dueOn: Date(timeIntervalSince1970: 1_800_086_400))]
        progress.activeDays = ["2026-12-15"]
        progress.pending = [PendingCompletion(kind: .newLesson, range: AyahRange(surah: 1, start: 1, end: 7),
                                              passageID: nil, finishedAt: Date(timeIntervalSince1970: 1_800_000_000))]
        try store.save(progress)
        XCTAssertEqual(try store.load(), progress)
    }

    func testCacheExpiresAfterAWeek() throws {
        let clock = Clock()
        let cache = ExpiringCache(directory: dir, now: { clock.date })
        try cache.write([Reciter(id: 7, name: "Reciter")], key: "reciters/en")
        clock.date += 6 * 24 * 3600
        XCTAssertEqual(cache.read([Reciter].self, key: "reciters/en"), [Reciter(id: 7, name: "Reciter")])
        clock.date += 2 * 24 * 3600
        XCTAssertNil(cache.read([Reciter].self, key: "reciters/en"))
    }

    func testCacheKeysAreSafeFileNames() {
        let cache = ExpiringCache(directory: dir)
        XCTAssertEqual(cache.url(for: "audio/7/../67").lastPathComponent, "audio_7____67.json")
    }
}

final class LayoutAndPaletteTests: XCTestCase {
    func testBucketsRespectTheCarListLimit() {
        let juz = CarPlayLayout.buckets(count: 30, maxItems: 12)
        XCTAssertEqual(juz.count, 10)
        XCTAssertEqual(juz.first, 1...3)
        XCTAssertEqual(juz.last, 28...30)

        let surahs = CarPlayLayout.buckets(count: 114, maxItems: 12)
        XCTAssertLessThanOrEqual(surahs.count, 12)
        XCTAssertEqual(surahs.last, 111...114)
        XCTAssertEqual(surahs.map(\.count).reduce(0, +), 114)

        XCTAssertEqual(CarPlayLayout.buckets(count: 5, maxItems: 12), [1...1, 2...2, 3...3, 4...4, 5...5])
        XCTAssertTrue(CarPlayLayout.buckets(count: 0, maxItems: 12).isEmpty)
    }

    func testSkyPhases() {
        XCTAssertEqual(SkyPhase.phase(forHour: 5), .fajr)
        XCTAssertEqual(SkyPhase.phase(forHour: 7), .day)
        XCTAssertEqual(SkyPhase.phase(forHour: 16), .asr)
        XCTAssertEqual(SkyPhase.phase(forHour: 18), .maghrib)
        XCTAssertEqual(SkyPhase.phase(forHour: 21), .night)
        XCTAssertEqual(SkyPhase.phase(forHour: 2), .night)
        XCTAssertEqual(SkyPhase.phase(forHour: 24), .night)
        XCTAssertEqual(SkyPhase.phase(forHour: -1), .night)
    }

    func testTextIsReadableOnEverySky() {
        for phase in SkyPhase.allCases {
            let c = SkyPalette.colors(for: phase)
            XCTAssertGreaterThanOrEqual(RGB.contrast(c.text, c.top), 4.5, "\(phase) top")
            XCTAssertGreaterThanOrEqual(RGB.contrast(c.text, c.bottom), 4.5, "\(phase) bottom")
        }
    }
}
