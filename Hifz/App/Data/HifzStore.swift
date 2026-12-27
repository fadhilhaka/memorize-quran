import Foundation
import QuranCore

/// The listener's memorization progress, shared by the phone and CarPlay.
@MainActor
final class HifzStore: ObservableObject {
    @Published private(set) var progress: HifzProgress
    @Published private(set) var saveError: String?

    let scheduler = ReviewScheduler()
    private let store: ProgressStore

    init() {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        store = ProgressStore(fileURL: support.appendingPathComponent("hifz-progress.json"))
        progress = (try? store.load()) ?? HifzProgress()
    }

    func todayPlan(now: Date = Date()) -> DailyPlan {
        scheduler.plan(for: progress, on: now)
    }

    var streak: Int { scheduler.streak(in: progress, on: Date()) }

    func passage(id: UUID) -> MemorizedPassage? {
        progress.passages.first { $0.id == id }
    }

    func setPath(_ path: MemorizationPath) { mutate { $0.path = path } }
    func setDailyNewAyahs(_ n: Int) { mutate { $0.dailyNewAyahs = max(1, n) } }

    func markActive(_ date: Date = Date()) {
        let key = scheduler.dayKey(date)
        guard !progress.activeDays.contains(key) else { return }
        mutate { $0.activeDays.insert(key) }
    }

    /// Called when a session ends. The phone asks for the rating afterwards.
    func recordCompletion(_ completion: PendingCompletion) {
        mutate { $0.pending.append(completion) }
        markActive(completion.finishedAt)
    }

    /// The listener says they now hold the new lesson.
    func confirmNewLesson(_ completion: PendingCompletion, memorized: Bool) {
        mutate { p in
            p.pending.removeAll { $0.id == completion.id }
            if memorized {
                p.passages.append(self.scheduler.newPassage(completion.range, on: completion.finishedAt))
            }
        }
    }

    func rateReview(_ completion: PendingCompletion, rating: ReviewRating) {
        mutate { p in
            p.pending.removeAll { $0.id == completion.id }
            if let id = completion.passageID, let i = p.passages.firstIndex(where: { $0.id == id }) {
                p.passages[i] = self.scheduler.review(p.passages[i], rating: rating, on: completion.finishedAt)
            }
        }
    }

    func dismissPending(_ completion: PendingCompletion) {
        mutate { $0.pending.removeAll { $0.id == completion.id } }
    }

    func removePassage(_ id: UUID) {
        mutate { $0.passages.removeAll { $0.id == id } }
    }

    func resetAll() { mutate { $0 = HifzProgress(path: $0.path, dailyNewAyahs: $0.dailyNewAyahs) } }

    private func mutate(_ change: (inout HifzProgress) -> Void) {
        var copy = progress
        change(&copy)
        progress = copy
        do {
            try store.save(copy)
            saveError = nil
        } catch {
            saveError = error.localizedDescription
        }
    }
}
