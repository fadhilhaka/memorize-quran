import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

// MARK: - App models

public struct Verse: Hashable, Codable, Identifiable, Sendable {
    public let key: VerseKey
    public let arabic: String
    public let translation: String?

    public var id: Int { key.ayah }

    public init(key: VerseKey, arabic: String, translation: String?) {
        self.key = key
        self.arabic = arabic
        self.translation = translation
    }
}

public struct Reciter: Hashable, Codable, Identifiable, Sendable {
    public let id: Int
    public let name: String

    public init(id: Int, name: String) {
        self.id = id
        self.name = name
    }
}

public struct ChapterAudio: Hashable, Codable, Sendable {
    public let surah: Int
    public let reciterID: Int
    public let url: URL
    public let timeline: AyahTimeline
}

// MARK: - Transport

public protocol HTTPTransport: Sendable {
    /// Returns the body and the HTTP status code.
    func get(_ url: URL) async throws -> (Data, Int)
}

public struct URLSessionTransport: HTTPTransport {
    public init() {}

    public func get(_ url: URL) async throws -> (Data, Int) {
        try await withCheckedThrowingContinuation { continuation in
            let task = URLSession.shared.dataTask(with: url) { data, response, error in
                if let error = error {
                    continuation.resume(throwing: error)
                    return
                }
                let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                continuation.resume(returning: (data ?? Data(), status))
            }
            task.resume()
        }
    }
}

public enum QuranAPIError: Error, Equatable, Sendable {
    case http(status: Int)
    case noTiming(surah: Int)
    case badURL
}

// MARK: - Client

/// Reads the Quran Foundation Content API (v4) through your own proxy. The proxy
/// holds the client secret and adds the `x-auth-token` and `x-client-id`
/// headers, because the app must not ship the secret. See `backend/`.
public struct QuranAPIClient: Sendable {
    public let baseURL: URL
    public let transport: HTTPTransport

    public init(baseURL: URL, transport: HTTPTransport = URLSessionTransport()) {
        self.baseURL = baseURL
        self.transport = transport
    }

    func url(_ path: String, _ query: [(String, String)] = []) throws -> URL {
        let trimmedBase = baseURL.absoluteString.hasSuffix("/")
            ? String(baseURL.absoluteString.dropLast())
            : baseURL.absoluteString
        guard var components = URLComponents(string: trimmedBase + "/content/api/v4" + path) else {
            throw QuranAPIError.badURL
        }
        if !query.isEmpty {
            components.queryItems = query.map { URLQueryItem(name: $0.0, value: $0.1) }
        }
        guard let url = components.url else { throw QuranAPIError.badURL }
        return url
    }

    private func fetch<T: Decodable>(_ type: T.Type, _ url: URL) async throws -> T {
        let (data, status) = try await transport.get(url)
        guard (200..<300).contains(status) else { throw QuranAPIError.http(status: status) }
        return try JSONDecoder().decode(T.self, from: data)
    }

    public func reciters(language: String = "en") async throws -> [Reciter] {
        let dto = try await fetch(RecitersDTO.self, url("/resources/chapter_reciters", [("language", language)]))
        return dto.reciters.map { Reciter(id: $0.id, name: $0.translatedName?.name ?? $0.name) }
    }

    /// All verses of a surah, following the API's pages (50 verses per page).
    public func verses(surah: Int, translationID: Int?) async throws -> [Verse] {
        var page = 1
        var result: [Verse] = []
        while true {
            var query: [(String, String)] = [
                ("fields", "text_uthmani"),
                ("per_page", "50"),
                ("page", String(page)),
            ]
            if let t = translationID { query.append(("translations", String(t))) }
            let dto = try await fetch(VersesPageDTO.self, url("/verses/by_chapter/\(surah)", query))
            for v in dto.verses {
                let key = VerseKey(v.verseKey) ?? VerseKey(surah: surah, ayah: v.verseNumber)
                let translation = v.translations?.first.map { TextCleaner.stripTags($0.text) }
                result.append(Verse(key: key, arabic: v.textUthmani ?? "", translation: translation))
            }
            guard let next = dto.pagination?.nextPage, next > page else { break }
            page = next
        }
        return result
    }

    /// The full-surah recording and its ayah timing.
    public func chapterAudio(surah: Int, reciterID: Int) async throws -> ChapterAudio {
        let dto = try await fetch(
            ChapterAudioDTO.self,
            url("/chapter_recitations/\(reciterID)/\(surah)", [("segments", "false")]))
        guard let audioURL = URL(string: dto.audioFile.audioURL) else { throw QuranAPIError.badURL }
        let timings = (dto.audioFile.timestamps ?? []).compactMap { t -> AyahTiming? in
            guard let key = VerseKey(t.verseKey), key.surah == surah else { return nil }
            return AyahTiming(ayah: key.ayah, startMs: t.timestampFrom, endMs: t.timestampTo)
        }
        guard !timings.isEmpty else { throw QuranAPIError.noTiming(surah: surah) }
        return ChapterAudio(
            surah: surah, reciterID: reciterID, url: audioURL,
            timeline: AyahTimeline(surah: surah, timings: timings))
    }
}

// MARK: - Wire format (Quran Foundation v4)

struct RecitersDTO: Decodable {
    struct Item: Decodable {
        struct TranslatedName: Decodable { let name: String }
        let id: Int
        let name: String
        let translatedName: TranslatedName?

        enum CodingKeys: String, CodingKey {
            case id, name
            case translatedName = "translated_name"
        }
    }
    let reciters: [Item]
}

struct VersesPageDTO: Decodable {
    struct Item: Decodable {
        struct Translation: Decodable { let text: String }
        let verseNumber: Int
        let verseKey: String
        let textUthmani: String?
        let translations: [Translation]?

        enum CodingKeys: String, CodingKey {
            case verseNumber = "verse_number"
            case verseKey = "verse_key"
            case textUthmani = "text_uthmani"
            case translations
        }
    }
    struct Pagination: Decodable {
        let nextPage: Int?
        enum CodingKeys: String, CodingKey { case nextPage = "next_page" }
    }
    let verses: [Item]
    let pagination: Pagination?
}

struct ChapterAudioDTO: Decodable {
    struct AudioFile: Decodable {
        struct Timestamp: Decodable {
            let verseKey: String
            let timestampFrom: Int
            let timestampTo: Int

            enum CodingKeys: String, CodingKey {
                case verseKey = "verse_key"
                case timestampFrom = "timestamp_from"
                case timestampTo = "timestamp_to"
            }
        }
        let audioURL: String
        let timestamps: [Timestamp]?

        enum CodingKeys: String, CodingKey {
            case audioURL = "audio_url"
            case timestamps
        }
    }
    let audioFile: AudioFile

    enum CodingKeys: String, CodingKey { case audioFile = "audio_file" }
}

public enum TextCleaner {
    /// Translations arrive with footnote markers such as `<sup foot_note=1>1</sup>`.
    /// Removes those markers with their numbers, then any other tags.
    public static func stripTags(_ html: String) -> String {
        var s = html
        while let open = s.range(of: "<sup"),
              let close = s.range(of: "</sup>", range: open.upperBound..<s.endIndex) {
            s.removeSubrange(open.lowerBound..<close.upperBound)
        }
        while let open = s.range(of: "<"),
              let close = s.range(of: ">", range: open.upperBound..<s.endIndex) {
            s.removeSubrange(open.lowerBound..<close.upperBound)
        }
        return s.replacingOccurrences(of: "  ", with: " ").trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
