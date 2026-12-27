import AVFoundation
import Combine
import QuranCore

enum PlaybackPurpose: Equatable {
    /// Plain listening. Plays to the end of the surah, then carries on to the next one.
    case listening
    /// Today's new lesson (sabaq).
    case newLesson
    /// Review of a memorized passage (sabqi or manzil).
    case review(UUID)
}

struct PlaybackSession: Equatable, Identifiable {
    let id = UUID()
    var title: String
    var range: AyahRange
    var steps: [PlaybackStep]
    var purpose: PlaybackPurpose

    var isListening: Bool { purpose == .listening }
}

/// Runs a session's steps against one chapter recording: plays each segment
/// between its ayah timestamps, leaves silence for reciting back, and speaks
/// short cues so nothing needs a screen while driving.
@MainActor
final class PlaybackEngine: ObservableObject {
    enum State: Equatable {
        case idle
        case loading
        case playing
        case paused
        /// Silence for the listener to recite what they just heard.
        case reciteBack(until: Date)
        case finished
        case failed(String)
    }

    @Published private(set) var state: State = .idle
    @Published private(set) var session: PlaybackSession?
    @Published private(set) var stepIndex = 0
    @Published private(set) var currentAyah: Int?
    @Published private(set) var audio: ChapterAudio?
    @Published private(set) var rate: Float = 1.0

    /// Set by AppServices to record finished lessons and reviews.
    var onSessionFinished: ((PlaybackSession) -> Void)?

    static let rates: [Float] = [0.75, 1.0, 1.25]

    private let repository: ContentRepository
    private let settings: AppSettings
    private let player = AVPlayer()
    private let speech = AVSpeechSynthesizer()
    private let speechDelegate = SpeechDelegate()
    private let nowPlaying = NowPlayingController()
    private var timeObserver: Any?
    private var notificationTokens: [NSObjectProtocol] = []
    private var loadTask: Task<Void, Never>?
    private var gapTask: Task<Void, Never>?
    private var segmentEndMs: Int?
    private var seekGeneration = 0

    init(repository: ContentRepository, settings: AppSettings) {
        self.repository = repository
        self.settings = settings
        speech.delegate = speechDelegate
        speechDelegate.onFinish = { [weak self] in self?.speechFinished() }

        timeObserver = player.addPeriodicTimeObserver(
            forInterval: CMTime(value: 1, timescale: 20), queue: .main
        ) { [weak self] time in
            MainActor.assumeIsolated { self?.tick(time) }
        }
        observeAudioSession()
        nowPlaying.configureCommands(for: self)
    }

    // MARK: Current position

    var currentStep: PlaybackStep? {
        guard let session, session.steps.indices.contains(stepIndex) else { return nil }
        return session.steps[stepIndex]
    }

    /// "2 of 3" while an ayah or link repeats.
    var passLabel: String? {
        guard case let .play(_, pass, of)? = currentStep, of > 1 else { return nil }
        return "\(pass) of \(of)"
    }

    /// Share of the session's steps already done, for progress rings.
    var sessionProgress: Double {
        guard let session, !session.steps.isEmpty else { return 0 }
        return Double(stepIndex) / Double(session.steps.count)
    }

    var isActive: Bool {
        switch state {
        case .playing, .reciteBack, .loading: return true
        default: return false
        }
    }

    // MARK: Starting

    func listen(surah: Int, from ayah: Int = 1) {
        guard let s = SurahCatalog.surah(surah) else { return }
        let range = AyahRange(surah: surah, start: min(max(1, ayah), s.ayahCount), end: s.ayahCount)
        start(PlaybackSession(
            title: s.transliteration,
            range: range,
            steps: [.play(segment: range, pass: 1, of: 1)],
            purpose: .listening))
    }

    func memorize(_ range: AyahRange, purpose: PlaybackPurpose, settings memo: MemorizationSettings) {
        let name = SurahCatalog.surah(range.surah)?.transliteration ?? "Surah \(range.surah)"
        let title = range.isSingleAyah ? "\(name) \(range.start)" : "\(name) \(range.start)–\(range.end)"
        start(PlaybackSession(
            title: title,
            range: range,
            steps: RepeatPlanner.steps(for: range, settings: memo),
            purpose: purpose))
    }

    private func start(_ newSession: PlaybackSession) {
        haltOutput()
        loadTask?.cancel()
        session = newSession
        stepIndex = 0
        currentAyah = nil
        state = .loading
        activateAudioSession()
        updateNowPlaying()

        loadTask = Task { [weak self] in
            guard let self else { return }
            do {
                let chapter = try await self.repository.chapterAudio(surah: newSession.range.surah)
                guard !Task.isCancelled, self.session?.id == newSession.id else { return }
                self.load(chapter)
                self.runStep()
            } catch {
                guard self.session?.id == newSession.id else { return }
                self.state = .failed(error.localizedDescription)
            }
        }
    }

    private func load(_ chapter: ChapterAudio) {
        if audio?.url != chapter.url || player.currentItem == nil {
            player.replaceCurrentItem(with: AVPlayerItem(url: chapter.url))
        }
        audio = chapter
    }

    // MARK: Steps

    private func runStep() {
        guard let session else { return }
        guard stepIndex < session.steps.count else {
            finishSession()
            return
        }
        gapTask?.cancel()
        segmentEndMs = nil

        switch session.steps[stepIndex] {
        case let .cue(cue):
            player.pause()
            state = .playing
            if settings.memorization.spokenCues {
                speak(CueText.text(for: cue, language: cueLanguage))
            } else {
                advance()
                return
            }

        case let .play(segment, _, _):
            guard let audio, let bounds = audio.timeline.bounds(for: segment) else {
                state = .failed("This recitation has no ayah timing for \(segment).")
                return
            }
            segmentEndMs = bounds.endMs
            state = .playing
            seekAndPlay(toMs: bounds.startMs)

        case let .gap(segment, multiplier):
            player.pause()
            let ms = Double(audio?.timeline.durationMs(of: segment) ?? 0) * multiplier
            state = .reciteBack(until: Date().addingTimeInterval(ms / 1000))
            gapTask = Task { [weak self] in
                try? await Task.sleep(nanoseconds: UInt64(max(0, ms)) * 1_000_000)
                guard !Task.isCancelled else { return }
                self?.advance()
            }
        }
        updateNowPlaying()
    }

    private func advance() {
        stepIndex += 1
        runStep()
    }

    private func seekAndPlay(toMs ms: Int) {
        seekGeneration += 1
        let generation = seekGeneration
        let target = CMTime(value: CMTimeValue(ms), timescale: 1000)
        player.seek(to: target, toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] finished in
            guard finished else { return }
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self?.beginPlayback(generation: generation) }
            }
        }
    }

    private func beginPlayback(generation: Int) {
        guard generation == seekGeneration, state == .playing else { return }
        player.playImmediately(atRate: rate)
        updateNowPlaying()
    }

    private func tick(_ time: CMTime) {
        let seconds = time.seconds
        guard seconds.isFinite, let audio else { return }
        let ms = Int(seconds * 1000)
        let ayah = audio.timeline.ayah(atMilliseconds: ms)
        if ayah != currentAyah, ayah != nil {
            currentAyah = ayah
            updateNowPlaying()
        }
        if state == .playing, let end = segmentEndMs, player.rate > 0, ms >= end - 40 {
            segmentEndMs = nil
            player.pause()
            advance()
        }
    }

    private func speechFinished() {
        guard case .cue? = currentStep, state == .playing else { return }
        advance()
    }

    private func finishSession() {
        guard let finished = session else { return }
        player.pause()
        if finished.isListening, finished.range.surah < 114 {
            listen(surah: finished.range.surah + 1)
            return
        }
        state = .finished
        updateNowPlaying()
        onSessionFinished?(finished)
    }

    // MARK: Controls (phone, lock screen, CarPlay, steering wheel)

    func play() {
        switch state {
        case .paused:
            if case .play? = currentStep, segmentEndMs != nil {
                state = .playing
                player.playImmediately(atRate: rate)
                updateNowPlaying()
            } else {
                runStep()
            }
        case .finished:
            guard let session else { return }
            if session.isListening {
                listen(surah: session.range.surah, from: session.range.start)
            } else {
                stepIndex = 0
                activateAudioSession()
                runStep()
            }
        default:
            break
        }
    }

    func pause() {
        switch state {
        case .playing, .reciteBack:
            player.pause()
            speech.stopSpeaking(at: .immediate)
            gapTask?.cancel()
            if case .reciteBack = state { segmentEndMs = nil }
            state = .paused
            updateNowPlaying()
        default:
            break
        }
    }

    func togglePlayPause() {
        if isActive { pause() } else { play() }
    }

    /// Next ayah. In a memorization session this skips the remaining repeats.
    func next() {
        guard let session else { return }
        if session.isListening {
            seekWithinListening(by: 1)
            return
        }
        haltOutput()
        if let j = RepeatPlanner.nextBlockIndex(in: session.steps, after: stepIndex) {
            stepIndex = j
            runStep()
        } else {
            stepIndex = session.steps.count
            finishSession()
        }
    }

    /// Restarts the current ayah, or goes to the previous one when near its start.
    func previous() {
        guard let session else { return }
        if session.isListening {
            seekWithinListening(by: -1)
            return
        }
        haltOutput()
        stepIndex = RepeatPlanner.blockStartIndex(in: session.steps, containing: stepIndex)
        runStep()
    }

    /// Plays the current segment once more, for "say it again" in the car.
    func replayCurrent() {
        guard let session, !session.isListening else {
            seekWithinListening(by: 0)
            return
        }
        var j = min(stepIndex, session.steps.count - 1)
        while j > 0, !session.steps[j].isPlay { j -= 1 }
        guard session.steps.indices.contains(j), session.steps[j].isPlay else { return }
        haltOutput()
        stepIndex = j
        runStep()
    }

    func stop() {
        loadTask?.cancel()
        haltOutput()
        session = nil
        state = .idle
        currentAyah = nil
        updateNowPlaying()
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    func setRate(_ newRate: Float) {
        rate = newRate
        if player.rate > 0 { player.rate = newRate }
        updateNowPlaying()
    }

    func cycleRate() {
        let i = PlaybackEngine.rates.firstIndex(of: rate) ?? 1
        setRate(PlaybackEngine.rates[(i + 1) % PlaybackEngine.rates.count])
    }

    private func seekWithinListening(by delta: Int) {
        guard let session, let audio else { return }
        let here = currentAyah ?? session.range.start
        var target = here + delta
        if delta < 0, let t = audio.timeline.timing(for: here) {
            // Within the first 2 seconds of an ayah, go back one; otherwise restart it.
            let ms = Int(player.currentTime().seconds * 1000)
            if ms - t.startMs > 2000 { target = here }
        }
        target = min(max(target, session.range.start), session.range.end)
        guard let timing = audio.timeline.timing(for: target) else { return }
        state = .playing
        segmentEndMs = audio.timeline.bounds(for: session.range)?.endMs
        seekAndPlay(toMs: timing.startMs)
    }

    /// Stops sound and timers without changing the session.
    private func haltOutput() {
        seekGeneration += 1
        gapTask?.cancel()
        player.pause()
        if speech.isSpeaking { speech.stopSpeaking(at: .immediate) }
        segmentEndMs = nil
    }

    // MARK: Speech

    private var cueLanguage: CueText.Language {
        settings.translationID == AppSettings.indonesianTranslationID ? .indonesian : .english
    }

    private func speak(_ text: String) {
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = AVSpeechSynthesisVoice(language: cueLanguage.voiceCode)
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate
        speech.speak(utterance)
    }

    // MARK: Audio session

    /// Activated only when playback starts, never at launch, because activating
    /// it stops other audio in the car.
    private func activateAudioSession() {
        let s = AVAudioSession.sharedInstance()
        try? s.setCategory(.playback, mode: .spokenAudio)
        try? s.setActive(true)
    }

    private func observeAudioSession() {
        let center = NotificationCenter.default
        notificationTokens.append(center.addObserver(
            forName: AVAudioSession.interruptionNotification, object: nil, queue: .main
        ) { [weak self] note in
            let typeRaw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            let optionsRaw = note.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
            MainActor.assumeIsolated {
                guard let self, let raw = typeRaw, let type = AVAudioSession.InterruptionType(rawValue: raw) else { return }
                switch type {
                case .began:
                    self.pause()
                case .ended:
                    if AVAudioSession.InterruptionOptions(rawValue: optionsRaw).contains(.shouldResume) { self.play() }
                @unknown default:
                    break
                }
            }
        })
        notificationTokens.append(center.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime, object: nil, queue: .main
        ) { [weak self] note in
            let item = note.object as AnyObject?
            MainActor.assumeIsolated {
                // The file ended before the last ayah's timestamp: treat it as the segment's end.
                guard let self, item === self.player.currentItem, self.state == .playing else { return }
                self.segmentEndMs = nil
                self.advance()
            }
        })
        notificationTokens.append(center.addObserver(
            forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main
        ) { [weak self] note in
            let reasonRaw = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
            MainActor.assumeIsolated {
                if let raw = reasonRaw, AVAudioSession.RouteChangeReason(rawValue: raw) == .oldDeviceUnavailable {
                    self?.pause()
                }
            }
        })
    }

    // MARK: Now playing

    private func updateNowPlaying() {
        guard let session else {
            nowPlaying.clear()
            return
        }
        let surah = SurahCatalog.surah(session.range.surah)
        var title = session.title
        if let ayah = currentAyah ?? currentStep?.segment?.start {
            title = "\(surah?.transliteration ?? session.title) · Ayah \(ayah)"
        }
        var subtitle = session.isListening ? "Listening" : "Memorizing \(session.title)"
        if let pass = passLabel { subtitle += " · \(pass)" }
        if case .reciteBack = state { subtitle = "Your turn to recite" }

        var elapsed = player.currentTime().seconds
        var duration = Double(audio?.timeline.timings.last?.endMs ?? 0) / 1000
        if !session.isListening, let segment = currentStep?.segment,
           let b = audio?.timeline.bounds(for: segment) {
            elapsed = max(0, elapsed - Double(b.startMs) / 1000)
            duration = Double(b.endMs - b.startMs) / 1000
        }
        nowPlaying.update(
            title: title,
            artist: settings.reciterName,
            album: subtitle,
            elapsed: elapsed.isFinite ? elapsed : 0,
            duration: duration,
            rate: state == .playing ? Double(rate) : 0,
            surah: session.range.surah)
    }
}

/// AVSpeechSynthesizer's delegate is called off the main actor, so a plain
/// NSObject relays "finished" back to the engine on the main queue.
final class SpeechDelegate: NSObject, AVSpeechSynthesizerDelegate {
    var onFinish: (() -> Void)?

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        let callback = onFinish
        DispatchQueue.main.async { callback?() }
    }
}
