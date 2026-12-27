import Foundation
import QuranCore

enum ContentError: LocalizedError {
    case notConfigured

    var errorDescription: String? {
        switch self {
        case .notConfigured:
            return "Add your content server address in Settings to load recitations and text."
        }
    }
}

/// Loads verses, recitation timing and reciters, keeping copies in memory and,
/// for up to 7 days, on disk (the limit in Quran Foundation's terms).
@MainActor
final class ContentRepository: ObservableObject {
    @Published private(set) var reciters: [Reciter] = []
    @Published private(set) var reciterError: String?

    private let settings: AppSettings
    private let disk: ExpiringCache
    private var verses: [String: [Verse]] = [:]
    private var audio: [String: ChapterAudio] = [:]

    init(settings: AppSettings) {
        self.settings = settings
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        self.disk = ExpiringCache(directory: caches.appendingPathComponent("QuranContent"))
    }

    private func client() throws -> QuranAPIClient {
        guard let c = settings.apiClient else { throw ContentError.notConfigured }
        return c
    }

    func verses(surah: Int) async throws -> [Verse] {
        let translation = settings.translationID
        let key = "verses-\(surah)-t\(translation)"
        if let hit = verses[key] { return hit }
        if let hit = disk.read([Verse].self, key: key) {
            verses[key] = hit
            return hit
        }
        let fetched = try await client().verses(surah: surah, translationID: translation == 0 ? nil : translation)
        verses[key] = fetched
        try? disk.write(fetched, key: key)
        return fetched
    }

    func chapterAudio(surah: Int) async throws -> ChapterAudio {
        let reciter = settings.reciterID
        let key = "audio-\(reciter)-\(surah)"
        if let hit = audio[key] { return hit }
        if let hit = disk.read(ChapterAudio.self, key: key) {
            audio[key] = hit
            return hit
        }
        let fetched = try await client().chapterAudio(surah: surah, reciterID: reciter)
        audio[key] = fetched
        try? disk.write(fetched, key: key)
        return fetched
    }

    func loadReciters() async {
        if let hit = disk.read([Reciter].self, key: "reciters-en") {
            reciters = hit
            return
        }
        do {
            let list = try await client().reciters()
            reciters = list.sorted { $0.name < $1.name }
            reciterError = nil
            try? disk.write(reciters, key: "reciters-en")
        } catch {
            reciterError = error.localizedDescription
        }
    }

    /// Drops in-memory copies, for example after the reciter or translation changes.
    func clearMemory() {
        verses.removeAll()
        audio.removeAll()
    }
}
