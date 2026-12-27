import Foundation

enum FileWriting {
    /// CarPlay often runs while the iPhone is locked. Files with complete
    /// protection can't be read then, so everything here uses
    /// "complete until first user authentication".
    static func write(_ data: Data, to url: URL) throws {
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        #if os(iOS)
        try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        #else
        try data.write(to: url, options: [.atomic])
        #endif
    }
}

/// Saves hifz progress as one JSON file.
public final class ProgressStore: @unchecked Sendable {
    public let fileURL: URL
    private let lock = NSLock()

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    /// Returns a fresh `HifzProgress` when no file exists yet.
    public func load() throws -> HifzProgress {
        lock.lock(); defer { lock.unlock() }
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return HifzProgress() }
        let data = try Data(contentsOf: fileURL)
        return try JSONCoding.decoder.decode(HifzProgress.self, from: data)
    }

    public func save(_ progress: HifzProgress) throws {
        lock.lock(); defer { lock.unlock() }
        try FileWriting.write(try JSONCoding.encoder.encode(progress), to: fileURL)
    }
}

/// A disk cache whose entries expire. Quran Foundation's terms limit cached API
/// content to one week unless the user asked for a download, so `maxAge`
/// defaults to 7 days.
public struct ExpiringCache: Sendable {
    public let directory: URL
    public let maxAge: TimeInterval
    public let now: @Sendable () -> Date

    public init(directory: URL, maxAge: TimeInterval = 7 * 24 * 3600, now: @escaping @Sendable () -> Date = { Date() }) {
        self.directory = directory
        self.maxAge = maxAge
        self.now = now
    }

    private struct Entry<Value: Codable>: Codable {
        let savedAt: Date
        let value: Value
    }

    func url(for key: String) -> URL {
        let safe = key.map { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" ? $0 : "_" }
        return directory.appendingPathComponent(String(safe) + ".json")
    }

    public func read<Value: Codable>(_ type: Value.Type, key: String) -> Value? {
        guard let data = try? Data(contentsOf: url(for: key)),
              let entry = try? JSONCoding.decoder.decode(Entry<Value>.self, from: data) else { return nil }
        guard now().timeIntervalSince(entry.savedAt) < maxAge else {
            try? FileManager.default.removeItem(at: url(for: key))
            return nil
        }
        return entry.value
    }

    public func write<Value: Codable>(_ value: Value, key: String) throws {
        let data = try JSONCoding.encoder.encode(Entry(savedAt: now(), value: value))
        try FileWriting.write(data, to: url(for: key))
    }
}

enum JSONCoding {
    static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.sortedKeys]
        return e
    }()

    static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }()
}
