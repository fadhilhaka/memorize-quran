import XCTest
@testable import QuranCore

/// Answers requests from a table keyed by the full URL string. The verse texts
/// below are placeholders, not Quran text.
final class StubTransport: HTTPTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var responses: [String: (Data, Int)] = [:]
    private(set) var requested: [String] = []

    func respond(_ url: String, status: Int = 200, json: String) {
        lock.lock(); defer { lock.unlock() }
        responses[url] = (Data(json.utf8), status)
    }

    func get(_ url: URL) async throws -> (Data, Int) {
        lock.lock(); defer { lock.unlock() }
        requested.append(url.absoluteString)
        return responses[url.absoluteString] ?? (Data(), 404)
    }
}

final class APIClientTests: XCTestCase {
    let base = "https://proxy.example/content/api/v4"

    func testVersesFollowPagesAndCleanTranslations() async throws {
        let stub = StubTransport()
        stub.respond(base + "/verses/by_chapter/1?fields=text_uthmani&per_page=50&page=1&translations=33", json: """
        {"verses":[
          {"id":1,"verse_number":1,"verse_key":"1:1","text_uthmani":"placeholder-1",
           "translations":[{"id":9,"resource_id":33,"text":"First<sup foot_note=\\"77\\">1</sup> line"}]}
        ],"pagination":{"per_page":50,"current_page":1,"next_page":2,"total_pages":2}}
        """)
        stub.respond(base + "/verses/by_chapter/1?fields=text_uthmani&per_page=50&page=2&translations=33", json: """
        {"verses":[{"id":2,"verse_number":2,"verse_key":"1:2","text_uthmani":"placeholder-2","translations":[]}],
         "pagination":{"per_page":50,"current_page":2,"next_page":null,"total_pages":2}}
        """)
        let client = QuranAPIClient(baseURL: URL(string: "https://proxy.example/")!, transport: stub)
        let verses = try await client.verses(surah: 1, translationID: 33)
        XCTAssertEqual(verses.map(\.key), [VerseKey(surah: 1, ayah: 1), VerseKey(surah: 1, ayah: 2)])
        XCTAssertEqual(verses[0].translation, "First line")
        XCTAssertNil(verses[1].translation)
        XCTAssertEqual(stub.requested.count, 2)
    }

    func testVersesWithoutTranslation() async throws {
        let stub = StubTransport()
        stub.respond(base + "/verses/by_chapter/108?fields=text_uthmani&per_page=50&page=1", json: """
        {"verses":[{"verse_number":1,"verse_key":"108:1","text_uthmani":"placeholder"}],"pagination":{"next_page":null}}
        """)
        let client = QuranAPIClient(baseURL: URL(string: "https://proxy.example")!, transport: stub)
        let verses = try await client.verses(surah: 108, translationID: nil)
        XCTAssertEqual(verses.count, 1)
        XCTAssertNil(verses[0].translation)
    }

    func testChapterAudioBuildsATimeline() async throws {
        let stub = StubTransport()
        stub.respond(base + "/chapter_recitations/7/1?segments=false", json: """
        {"audio_file":{"id":1,"chapter_id":1,"file_size":1.0,"format":"mp3",
          "audio_url":"https://cdn.example/7/001.mp3","duration":null,
          "timestamps":[
            {"verse_key":"1:2","timestamp_from":6000,"timestamp_to":11000,"duration":5000},
            {"verse_key":"1:1","timestamp_from":0,"timestamp_to":6000,"duration":6000},
            {"verse_key":"2:1","timestamp_from":1,"timestamp_to":2,"duration":1}
          ]}}
        """)
        let client = QuranAPIClient(baseURL: URL(string: "https://proxy.example")!, transport: stub)
        let audio = try await client.chapterAudio(surah: 1, reciterID: 7)
        XCTAssertEqual(audio.url.absoluteString, "https://cdn.example/7/001.mp3")
        XCTAssertEqual(audio.timeline.timings.map(\.ayah), [1, 2], "sorted, and keys from other surahs dropped")
        XCTAssertEqual(audio.timeline.ayah(atMilliseconds: 7000), 2)
    }

    func testMissingTimingIsAnError() async {
        let stub = StubTransport()
        stub.respond(base + "/chapter_recitations/7/1?segments=false", json: """
        {"audio_file":{"audio_url":"https://cdn.example/7/001.mp3"}}
        """)
        let client = QuranAPIClient(baseURL: URL(string: "https://proxy.example")!, transport: stub)
        do {
            _ = try await client.chapterAudio(surah: 1, reciterID: 7)
            XCTFail("expected an error")
        } catch {
            XCTAssertEqual(error as? QuranAPIError, .noTiming(surah: 1))
        }
    }

    func testHTTPErrorsSurface() async {
        let stub = StubTransport()
        stub.respond(base + "/resources/chapter_reciters?language=en", status: 401, json: "{}")
        let client = QuranAPIClient(baseURL: URL(string: "https://proxy.example")!, transport: stub)
        do {
            _ = try await client.reciters()
            XCTFail("expected an error")
        } catch {
            XCTAssertEqual(error as? QuranAPIError, .http(status: 401))
        }
    }

    func testRecitersPreferTranslatedNames() async throws {
        let stub = StubTransport()
        stub.respond(base + "/resources/chapter_reciters?language=en", json: """
        {"reciters":[{"id":7,"name":"Original","translated_name":{"name":"Translated","language_name":"english"}},
                     {"id":3,"name":"Only Name"}]}
        """)
        let client = QuranAPIClient(baseURL: URL(string: "https://proxy.example")!, transport: stub)
        let reciters = try await client.reciters()
        XCTAssertEqual(reciters, [Reciter(id: 7, name: "Translated"), Reciter(id: 3, name: "Only Name")])
    }

    func testTextCleaner() {
        XCTAssertEqual(TextCleaner.stripTags("In the name<sup foot_note=\"1\">1</sup> of God"), "In the name of God")
        XCTAssertEqual(TextCleaner.stripTags("<i>Plain</i> text "), "Plain text")
        XCTAssertEqual(TextCleaner.stripTags("no tags"), "no tags")
    }
}
