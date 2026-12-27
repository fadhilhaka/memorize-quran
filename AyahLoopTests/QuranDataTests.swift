import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import AyahLoop

/// Checks of the data and of the parts that need no player. They also run without Apple's frameworks.
final class QuranDataTests: XCTestCase {
    private let book = ReadingBook { name in
        Bundle.main.url(forResource: name, withExtension: "json", subdirectory: "Readings")
            ?? URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
                .appendingPathComponent("AyahLoop/Readings/\(name).json")
    }

    func testCatalogCoversTheWholeQuran() {
        XCTAssertEqual(Surah.allCases.map(\.rawValue), Array(1...114))
        var next = 1
        for surah in Surah.allCases {
            XCTAssertEqual(surah.info.first, next, surah.info.name)
            XCTAssertFalse(surah.info.name.isEmpty)
            XCTAssertFalse(surah.info.arabic.isEmpty)
            XCTAssertGreaterThan(surah.megabytes, 0)
            next += surah.info.count
        }
        XCTAssertEqual(next, 6237)
        XCTAssertNil(Surah(rawValue: 0))
        XCTAssertNil(Surah(rawValue: 115))
        XCTAssertEqual(Selection(surah: .nas, ayah: 6).recording, 6236)
        XCTAssertEqual(Set(Surah.allCases.map(\.info.name)).count, 114)
    }

    func testEveryAyahHasItsWords() throws {
        var words = 0, withoutHint: [String] = [], withoutTiming = 0, silentAyahs: [String] = []
        for surah in Surah.allCases {
            let verses = book.verses(surah)
            XCTAssertEqual(verses.count, surah.info.count, surah.info.name)
            for (index, verse) in verses.enumerated() {
                let place = "\(surah.rawValue):\(index + 1)"
                XCTAssertFalse(verse.isEmpty, place)
                var end = 0
                for word in verse {
                    words += 1
                    XCTAssertFalse(word.text.isEmpty || word.text.contains(" "), place)
                    if (word.latin ?? "").isEmpty { withoutHint.append(place) }
                    if let timing = word.timing {
                        XCTAssertGreaterThanOrEqual(timing.lowerBound, end, place)
                        end = timing.upperBound
                    } else {
                        withoutTiming += 1
                    }
                    for mark in word.marks {
                        XCTAssertGreaterThanOrEqual(mark.offset, 0, place)
                        XCTAssertGreaterThan(mark.length, 0, place)
                        XCTAssertLessThanOrEqual(mark.offset + mark.length, word.text.utf16.count, place)
                    }
                }
                if end == 0 { silentAyahs.append(place) }
            }
        }
        XCTAssertEqual(words, 77_430)
        XCTAssertEqual(withoutHint, ["11:41", "12:11", "41:44"])
        XCTAssertEqual(withoutTiming, 105)
        XCTAssertEqual(silentAyahs, ["10:1", "13:1"])
    }

    func testBasmalahIsAnAyahOnlyInAlFatihah() throws {
        let basmalah = book.words(.fatihah, 1).map(\.text)
        XCTAssertEqual(basmalah.count, 4)
        for surah in Surah.allCases where surah != .fatihah {
            XCTAssertNotEqual(Array(book.words(surah, 1).map(\.text).prefix(4)), basmalah, surah.info.name)
            // It stands above the first ayah instead, except for At-Tawbah. In two surahs the text writes its first letter with a shaddah.
            let line = try XCTUnwrap(book.page(surah)).basmalah?.components(separatedBy: " ")
            if surah.rawValue == 9 { XCTAssertNil(line) } else {
                XCTAssertEqual(line?.dropFirst().map { $0 }, Array(basmalah.dropFirst()), surah.info.name)
                XCTAssertEqual(line?.first?.unicodeScalars.filter { $0 != "\u{651}" }.map(\.value), basmalah[0].unicodeScalars.map(\.value), surah.info.name)
            }
        }
        XCTAssertNil(book.page(.fatihah)?.basmalah)
        let naml = try XCTUnwrap(Surah(rawValue: 27))
        XCTAssertEqual(book.words(naml, 30).suffix(4).map(\.text), basmalah) // the letter of Sulayman keeps its own
    }

    func testMissingOrForeignDataIsNotShown() {
        XCTAssertTrue(ReadingBook { _ in nil }.words(.ikhlas, 1).isEmpty)
        XCTAssertTrue(book.words(.ikhlas, 5).isEmpty)
        let wrong = ReadingBook { _ in
            URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("AyahLoop/Readings/113.json")
        }
        XCTAssertTrue(wrong.words(.ikhlas, 1).isEmpty)
    }

    func testBookmarksFromTheFirstVersionStillOpen() throws {
        let old = Data(#"{"surah":112,"ayah":3,"mode":"Listen"}"#.utf8)
        XCTAssertEqual(Selection.restore(old), Selection(surah: .ikhlas, ayah: 3, mode: .listen))
        let new = Selection(surah: try XCTUnwrap(Surah(rawValue: 2)), ayah: 286, mode: .practice)
        XCTAssertEqual(Selection.restore(try JSONEncoder().encode(new)), new)
        XCTAssertNil(new.moved(by: 1))
        XCTAssertEqual(Selection.restore(Data(#"{"surah":115,"ayah":1,"mode":"Listen"}"#.utf8)), Selection())
        XCTAssertEqual(Selection.restore(Data(#"{"surah":2,"ayah":287,"mode":"Listen"}"#.utf8)), Selection())
    }

    func testSearch() {
        func first(_ query: String) -> Int? { SurahSearch(query).surahs.first?.rawValue }
        XCTAssertEqual(SurahSearch("").surahs.count, 114)
        XCTAssertEqual(SurahSearch("  ").surahs.count, 114)
        for (query, number) in [("baqarah", 2), ("Al-Baqarah", 2), ("albaqarah", 2), ("al baqoroh", 2), ("yasin", 36), ("Ya Sin", 36),
                                ("nas", 114), ("annas", 114), ("imran", 3), ("ali imron", 3), ("toha", 20), ("asy syams", 91), ("kautsar", 108),
                                ("adz dzariyat", 51), ("lail", 92), ("surah mulk", 67), ("الكهف", 18), ("كهف", 18), ("yusuf", 12), ("sad", 38), ("qaf", 50)] {
            XCTAssertEqual(first(query), number, query)
        }
        for (query, number, ayah) in [("2:255", 2, 255), ("2 255", 2, 255), ("baqarah 255", 2, 255), ("٢:٢٥٥", 2, 255), ("al kahf 10", 18, 10)] {
            XCTAssertEqual(first(query), number, query)
            XCTAssertEqual(SurahSearch(query).ayah, ayah, query)
        }
        XCTAssertNil(SurahSearch("2:287").ayah)
        XCTAssertNil(SurahSearch("2").ayah)
        XCTAssertEqual(SurahSearch("11").surahs.map(\.rawValue), [11, 110, 111, 112, 113, 114])
        XCTAssertTrue(SurahSearch("115:1").surahs.isEmpty)
        XCTAssertTrue(SurahSearch("xyz").surahs.isEmpty)
        for surah in Surah.allCases {
            XCTAssertEqual(first(surah.info.name), surah.rawValue, surah.info.name)
            XCTAssertEqual(first(surah.info.arabic), surah.rawValue, surah.info.name)
        }
    }

    func testCarLists() {
        XCTAssertEqual(CarList.groups(count: 4, limit: 12), [0..<1, 1..<2, 2..<3, 3..<4])
        for limit in [1, 12, 24, 114, 500] {
            let groups = CarList.groups(count: 114, limit: limit)
            XCTAssertLessThanOrEqual(groups.count, limit)
            XCTAssertEqual(groups.flatMap { Array($0) }, Array(0..<114))
        }
        XCTAssertTrue(CarList.groups(count: 0, limit: 12).isEmpty)
        XCTAssertEqual(CarList.window(around: 3, count: 7, limit: 12), 1...7)
        XCTAssertEqual(CarList.window(around: 1, count: 286, limit: 12), 1...12)
        XCTAssertEqual(CarList.window(around: 100, count: 286, limit: 12), 97...108)
        XCTAssertEqual(CarList.window(around: 286, count: 286, limit: 12), 275...286)
        XCTAssertEqual(CarList.window(around: 200, count: 286, limit: 500), 1...286)
    }

    func testUntimedWords() throws {
        let hud = book.words(try XCTUnwrap(Surah(rawValue: 11)), 21)
        let gap = try XCTUnwrap(hud.firstIndex { $0.timing == nil })
        let before = try XCTUnwrap(hud[gap - 1].timing)
        XCTAssertEqual(hud.start(ofWord: gap), before.lowerBound)
        XCTAssertEqual(hud.start(ofWord: 99), 0)
        func active(_ milliseconds: Int) -> Int? {
            ReadingPosition.wordIndex(at: milliseconds, in: hud)
        }
        XCTAssertEqual(active(before.lowerBound), gap - 1)
        XCTAssertNil(active(before.upperBound + 5))
        let yunus = book.words(try XCTUnwrap(Surah(rawValue: 10)), 1)
        XCTAssertNil(ReadingPosition.wordIndex(at: 1000, in: yunus))
        XCTAssertEqual(yunus.start(ofWord: 2), 0)
    }

    func testTajwidExamples() {
        for rule in TajwidRule.allCases {
            XCTAssertFalse(rule.guide.title.isEmpty)
            let found = Surah.allCases.lazy.flatMap { self.book.verses($0) }.map { $0.example(of: rule) }.first { !$0.isEmpty }
            XCTAssertNotNil(found, "\(rule) is marked nowhere")
        }
        XCTAssertEqual(book.words(.ikhlas, 4).example(of: .merge).count, 2)
        XCTAssertEqual(book.words(.ikhlas, 1).example(of: .qalqalah).count, 1)
        XCTAssertTrue(book.words(.ikhlas, 1).example(of: .iqlab).isEmpty)
    }

    // MARK: Recordings

    private func library(_ folder: URL) -> RecordingLibrary {
        RecordingLibrary(folder: folder, origin: URL(string: "https://recordings.test/")!, bundled: { _ in nil })
    }

    private func temporaryFolder() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("AyahLoopTests-\(UUID().uuidString)", isDirectory: true)
    }

    func testOnlyWholeRecordingsAreKept() throws {
        let folder = temporaryFolder(), library = library(folder)
        defer { try? FileManager.default.removeItem(at: folder) }
        func offer(_ bytes: [UInt8], _ size: Int, minimum: Int) throws {
            let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            try Data(bytes + [UInt8](repeating: 0, count: size)).write(to: file)
            defer { try? FileManager.default.removeItem(at: file) }
            try library.keep(file, as: 6222, minimumBytes: minimum)
        }
        XCTAssertThrowsError(try offer(Array("<html>".utf8), 9000, minimum: 10)) { XCTAssertEqual($0 as? RecordingLibrary.Failure, .damaged) }
        XCTAssertThrowsError(try offer([0xFF, 0xFB, 0xB0], 10, minimum: 100)) { XCTAssertEqual($0 as? RecordingLibrary.Failure, .damaged) }
        XCTAssertThrowsError(try offer([], 0, minimum: 0))
        XCTAssertNil(library.file(6222))
        try offer([0xFF, 0xFB, 0xB0], 200, minimum: 100)
        try offer(Array("ID3".utf8), 300, minimum: 100)
        XCTAssertNotNil(library.file(6222))
        XCTAssertFalse(library.isComplete(.ikhlas))
        XCTAssertEqual(library.missing(from: .ikhlas), [6223, 6224, 6225])
        XCTAssertTrue(library.completeSurahs().isEmpty)
        for recording in 6223...6225 {
            let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            try Data(Array("ID3 ".utf8)).write(to: file)
            try library.keep(file, as: recording, minimumBytes: 1)
        }
        XCTAssertTrue(library.isComplete(.ikhlas))
        XCTAssertEqual(library.completeSurahs(), [.ikhlas])
        library.remove(.ikhlas)
        XCTAssertFalse(library.isComplete(.ikhlas))
    }

    @MainActor
    func testDownloadStopsAndCarriesOn() async throws {
        let folder = temporaryFolder(), library = library(folder)
        defer { try? FileManager.default.removeItem(at: folder) }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubRecordings.self]
        // Al-Falaq's last ayah is asked for once one of the first four is saved, so there is always something to keep.
        StubRecordings.reset(refusing: [6230])
        let downloads = SurahDownloads(library: library, book: book, configuration: configuration)
        XCTAssertEqual(downloads.state(.falaq), .absent)
        downloads.download([.falaq, .ikhlas])
        try await wait { downloads.queue.isEmpty }
        guard case .failed = downloads.state(.falaq) else { return XCTFail("The missing ayah went unnoticed") }
        XCTAssertFalse(downloads.ready.contains(.falaq))
        XCTAssertNil(library.file(6230))
        XCTAssertEqual(downloads.state(.ikhlas), .ready, "One surah's missing ayah held up the next surah")

        let kept = Set((6226...6230).filter { library.file($0) != nil })
        XCTAssertFalse(kept.isEmpty, "Ayahs that had arrived were thrown away")
        StubRecordings.reset(refusing: [])
        downloads.download([.falaq])
        try await wait { downloads.queue.isEmpty }
        XCTAssertEqual(downloads.state(.falaq), .ready)
        XCTAssertTrue(library.isComplete(.falaq))
        XCTAssertTrue(StubRecordings.served.isDisjoint(with: kept), "Ayahs that had arrived were downloaded again")

        downloads.remove(.falaq)
        XCTAssertEqual(downloads.state(.falaq), .absent)
        downloads.download([.falaq])
        downloads.cancel(.falaq)
        XCTAssertEqual(downloads.state(.falaq), .absent)
        downloads.download([.nas])
        try await wait { downloads.queue.isEmpty }
        XCTAssertEqual(downloads.state(.nas), .ready)
        XCTAssertFalse(downloads.ready.contains(.falaq))
    }

    @MainActor
    private func wait(_ done: @MainActor () -> Bool) async throws {
        for _ in 0..<200 {
            if done() { return }
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        XCTFail("Took too long")
    }
}

/// Answers for the recordings' site, so that no test needs the internet.
final class StubRecordings: URLProtocol {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var refused: Set<Int> = []
    nonisolated(unsafe) private static var given: Set<Int> = []
    static var served: Set<Int> { lock.lock(); defer { lock.unlock() }; return given }

    @discardableResult
    static func reset(refusing: Set<Int>) -> Set<Int> {
        lock.lock()
        defer { lock.unlock() }
        let before = given
        refused = refusing
        given = []
        return before
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        guard let url = request.url, let recording = Int(url.deletingPathExtension().lastPathComponent) else { return }
        Self.lock.lock()
        let refuses = Self.refused.contains(recording)
        if !refuses { Self.given.insert(recording) }
        Self.lock.unlock()
        let response = HTTPURLResponse(url: url, statusCode: refuses ? 404 : 200, httpVersion: "HTTP/1.1", headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data([0xFF, 0xFB, 0xB0] + [UInt8](repeating: 0, count: 400_000)))
        client?.urlProtocolDidFinishLoading(self)
    }
}
