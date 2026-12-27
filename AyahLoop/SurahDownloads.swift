import Combine
import UIKit

/// Downloads whole surahs, one after the other. Ayahs that arrived stay, so a stopped download carries on where it was.
@MainActor
final class SurahDownloads: ObservableObject {
    enum State: Equatable { case absent, waiting, loading(Double), ready, failed(String) }
    static let shared = SurahDownloads(library: .shared, book: .shared)
    @Published private(set) var ready: Set<Surah>
    @Published private(set) var queue: [Surah] = []
    @Published private(set) var progress = 0.0
    @Published private(set) var problems: [Surah: String] = [:]
    let library: RecordingLibrary
    private let book: ReadingBook
    private let session: URLSession
    private var work: Task<Void, Never>?

    init(library: RecordingLibrary, book: ReadingBook, configuration: URLSessionConfiguration = .default) {
        self.library = library
        self.book = book
        configuration.urlCache = nil
        configuration.httpMaximumConnectionsPerHost = 4
        session = URLSession(configuration: configuration)
        ready = library.completeSurahs()
    }

    func state(_ surah: Surah) -> State {
        if ready.contains(surah) { return .ready }
        if queue.first == surah { return .loading(progress) }
        if queue.contains(surah) { return .waiting }
        return problems[surah].map(State.failed) ?? .absent
    }

    func download(_ surahs: [Surah]) {
        let new = surahs.filter { !ready.contains($0) && !queue.contains($0) }
        guard !new.isEmpty else { return }
        for surah in new { problems[surah] = nil }
        queue += new
        if work == nil { work = Task { await run() } }
    }

    /// Stops this surah, or every one of them.
    func cancel(_ surah: Surah? = nil) {
        guard let surah, queue.first != surah else {
            work?.cancel()
            work = nil
            if let surah { queue.removeAll { $0 == surah } } else { queue = [] }
            progress = 0
            if !queue.isEmpty { work = Task { await run() } } else { UIApplication.shared.isIdleTimerDisabled = false }
            return
        }
        queue.removeAll { $0 == surah }
    }

    func remove(_ surah: Surah) {
        library.remove(surah)
        ready = library.completeSurahs()
    }

    private func run() async {
        // The phone would otherwise lock and pause the download.
        UIApplication.shared.isIdleTimerDisabled = true
        while let surah = queue.first {
            do {
                try await load(surah)
                guard !Task.isCancelled else { return }
                ready.insert(surah)
                queue.removeFirst()
            } catch {
                guard !Task.isCancelled else { return }
                let message = Self.message(for: error)
                if let failure = error as? RecordingLibrary.Failure, !failure.isOutage {
                    problems[surah] = message
                    queue.removeFirst()
                } else {
                    // Without a connection or room, the surahs after this one would fail in the same way.
                    for waiting in queue { problems[waiting] = message }
                    queue = []
                }
            }
            progress = 0
        }
        UIApplication.shared.isIdleTimerDisabled = false
        work = nil
    }

    private func load(_ surah: Surah) async throws {
        let verses = book.verses(surah), first = surah.info.first, total = Double(surah.info.count)
        var left = library.missing(from: surah)[...]
        var arrived = surah.info.count - left.count
        progress = Double(arrived) / total
        try await withThrowingTaskGroup(of: Void.self) { group in
            func next() {
                guard let recording = left.popFirst() else { return }
                // At 128 kilobits per second a second takes 16,000 bytes. A file with room for less than nine tenths of
                // the recited words is the wrong one, or was cut off.
                let end = verses.isEmpty ? 0 : verses[recording - first].compactMap(\.timing?.upperBound).max() ?? 0
                let library = library, session = session
                group.addTask { try await Self.fetch(recording, minimumBytes: end * 16 * 9 / 10, library, session) }
            }
            for _ in 0..<4 { next() }
            while try await group.next() != nil {
                try Task.checkCancellation()
                arrived += 1
                progress = Double(arrived) / total
                next()
            }
        }
        guard library.isComplete(surah) else { throw RecordingLibrary.Failure.damaged }
    }

    private nonisolated static func fetch(_ recording: Int, minimumBytes: Int, _ library: RecordingLibrary, _ session: URLSession) async throws {
        for attempt in 1... {
            do {
                return try await library.download(recording, minimumBytes: minimumBytes, with: session)
            } catch {
                guard attempt < 3, !Task.isCancelled, isWorthRetrying(error) else { throw error }
                try await Task.sleep(for: .seconds(attempt * 2))
            }
        }
    }

    private nonisolated static func isWorthRetrying(_ error: Error) -> Bool {
        if let failure = error as? RecordingLibrary.Failure { return failure.isOutage || failure == .damaged }
        let code = (error as? URLError)?.code
        return code == .timedOut || code == .networkConnectionLost || code == .cannotConnectToHost
    }

    static func message(for error: Error) -> String {
        if let failure = error as? RecordingLibrary.Failure {
            return failure == .damaged ? "A recording arrived incomplete. Try again."
                : failure.isOutage ? "The recordings can't be reached now. Try again later." : "A recording is missing at the source."
        }
        if let error = error as? URLError {
            switch error.code {
            case .notConnectedToInternet, .dataNotAllowed: return "No internet connection. Connect and try again."
            case .cannotWriteToFile, .cannotCreateFile: return "There isn't enough room on this iPhone."
            default: return "The download stopped. Try again to continue."
            }
        }
        if (error as? CocoaError)?.code == .fileWriteOutOfSpace { return "There isn't enough room on this iPhone." }
        return "The download stopped. Try again to continue."
    }
}
