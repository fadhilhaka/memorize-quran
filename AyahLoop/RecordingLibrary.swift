import Foundation

/// Where the recordings are. Four short surahs come inside the app; every other one is downloaded once and then stays
/// on the phone, so that it plays without a connection.
struct RecordingLibrary: Sendable {
    enum Failure: Error, Equatable {
        case refused(Int), damaged
        /// The site is busy or down, rather than without this one recording.
        var isOutage: Bool {
            if case .refused(let status) = self { return status == 429 || status >= 500 }
            return false
        }
    }
    static let shared = RecordingLibrary(
        folder: FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Recitations/ar.alafasy-128", isDirectory: true),
        origin: URL(string: "https://cdn.islamic.network/quran/audio/128/ar.alafasy/")!,
        bundled: { Bundle.main.url(forResource: String($0), withExtension: "mp3") }
    )
    let folder: URL
    let origin: URL
    let bundled: @Sendable (Int) -> URL?

    private func stored(_ recording: Int) -> URL {
        folder.appendingPathComponent("\(recording).mp3", isDirectory: false)
    }

    func file(_ recording: Int) -> URL? {
        if let url = bundled(recording) { return url }
        let url = stored(recording)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    func missing(from surah: Surah) -> [Int] { surah.recordings.filter { file($0) == nil } }
    func isComplete(_ surah: Surah) -> Bool { surah.recordings.allSatisfy { file($0) != nil } }

    /// Every complete surah, found with one look at the folder.
    func completeSurahs() -> Set<Surah> {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        let present = Set(names.compactMap { $0.hasSuffix(".mp3") ? Int($0.dropLast(4)) : nil })
        return Set(Surah.allCases.filter { surah in surah.recordings.allSatisfy { present.contains($0) || bundled($0) != nil } })
    }

    func download(_ recording: Int, minimumBytes: Int, with session: URLSession) async throws {
        if file(recording) != nil { return }
        let (temporary, response) = try await session.download(from: origin.appendingPathComponent("\(recording).mp3"))
        defer { try? FileManager.default.removeItem(at: temporary) }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else { throw Failure.refused(status) }
        try keep(temporary, as: recording, minimumBytes: minimumBytes)
    }

    /// Puts a finished download in place, unless it is not an MP3 or is shorter than its ayah.
    func keep(_ temporary: URL, as recording: Int, minimumBytes: Int) throws {
        let reader = try FileHandle(forReadingFrom: temporary)
        defer { try? reader.close() }
        let head = [UInt8](try reader.read(upToCount: 3) ?? Data())
        let isMP3 = head == [0x49, 0x44, 0x33] || (head.count == 3 && head[0] == 0xFF && head[1] & 0xE0 == 0xE0)
        guard isMP3, try reader.seekToEnd() >= UInt64(max(1, minimumBytes)) else { throw Failure.damaged }
        var folder = folder
        if !FileManager.default.fileExists(atPath: folder.path) {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            var values = URLResourceValues()
            values.isExcludedFromBackup = true // it can always be downloaded again
            try? folder.setResourceValues(values)
        }
        let target = stored(recording)
        if FileManager.default.fileExists(atPath: target.path) { try FileManager.default.removeItem(at: target) }
        try FileManager.default.moveItem(at: temporary, to: target)
    }

    func remove(_ surah: Surah) {
        for recording in surah.recordings { try? FileManager.default.removeItem(at: stored(recording)) }
    }
}
