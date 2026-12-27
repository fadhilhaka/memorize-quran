import Combine
import Foundation
import QuranCore

/// One set of objects shared by the iPhone scene and the CarPlay scene, so the
/// car and the phone always show the same session and progress.
@MainActor
final class AppServices {
    static let shared = AppServices()

    let settings: AppSettings
    let repository: ContentRepository
    let hifz: HifzStore
    let engine: PlaybackEngine
    private var cancellables = Set<AnyCancellable>()

    private init() {
        settings = AppSettings()
        repository = ContentRepository(settings: settings)
        hifz = HifzStore()
        engine = PlaybackEngine(repository: repository, settings: settings)

        engine.onSessionFinished = { [weak hifz] session in
            switch session.purpose {
            case .listening:
                break
            case .newLesson:
                hifz?.recordCompletion(PendingCompletion(
                    kind: .newLesson, range: session.range, passageID: nil, finishedAt: Date()))
            case let .review(id):
                hifz?.recordCompletion(PendingCompletion(
                    kind: .review, range: session.range, passageID: id, finishedAt: Date()))
            }
        }

        // Any listening counts toward the streak.
        engine.$state
            .filter { $0 == .playing }
            .sink { [weak hifz] _ in hifz?.markActive() }
            .store(in: &cancellables)
    }

    /// Review uses the whole passage once, keeping the listener's cue and gap choices.
    var reviewSettings: MemorizationSettings {
        var s = MemorizationSettings.review
        s.spokenCues = settings.memorization.spokenCues
        s.recitationGap = settings.memorization.recitationGap
        return s
    }

    func startNewLesson(_ range: AyahRange) {
        engine.memorize(range, purpose: .newLesson, settings: settings.memorization)
    }

    func startReview(_ passage: MemorizedPassage) {
        engine.memorize(passage.range, purpose: .review(passage.id), settings: reviewSettings)
    }
}
