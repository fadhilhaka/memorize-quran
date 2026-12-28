import AVFoundation
import Combine
import MediaPlayer
import UIKit

@MainActor
final class RecitationPlayer: ObservableObject {
    static let shared = RecitationPlayer(output: AVPlayer(), defaults: .standard, systemPlayback: true)
    @Published private(set) var selection: Selection
    @Published private(set) var isPlaying = false
    /// Whether the chosen ayah is open. Playing opens it, and it closes at the end of the surah.
    @Published private(set) var hasStarted = false
    /// Whether a surah has just been recited to its end.
    @Published private(set) var isComplete = false
    /// Whether your turn is over and waits for you to go on.
    @Published private(set) var isResting = false
    /// How many times this ayah has been started, counting from 1.
    @Published private(set) var round = 1
    @Published private(set) var problem: String?
    /// How often an ayah is practiced before the next one. 0 is without end.
    @Published var rounds: Int { didSet { defaults.set(rounds, forKey: "rounds") } }
    @Published var turnTime: TurnTime { didSet { if turnTime != oldValue { defaults.set(turnTime.rawValue, forKey: "turnTime"); beginAgain() } } }
    private let output: AVPlayer
    private let defaults: UserDefaults
    private let library: RecordingLibrary
    private let systemPlayback: Bool
    private(set) var timeline: Timeline?
    /// While someone peeks, their turn stands still.
    private var isHeld = false, holds = 0
    private var restMark: Any?
    private var generation = 0
    private var shouldResume = false
    private var ownsSession = false
    private var hasNowPlaying = false
    private var itemTokens = Set<AnyCancellable>()
    private var systemTokens = Set<AnyCancellable>()
    /// Read from the audio itself at the moment of asking, so that what is drawn follows the voice exactly.
    var elapsed: Double {
        guard let timeline else { return 0 }
        let seconds = output.currentTime().seconds
        return seconds.isFinite ? min(isResting ? timeline.turn - 0.001 : timeline.end, max(0, seconds)) : 0
    }
    var progress: Double { timeline.map { elapsed / $0.end } ?? 0 }
    var position: ReadingPosition { ReadingPosition(timeline, elapsed: elapsed) }
    /// The ayah after this one, or once a surah is complete the next surah.
    var next: Selection? {
        guard isComplete else { return selection.moved(by: 1) }
        return Surah(rawValue: selection.surah.rawValue + 1).map { Selection(surah: $0, mode: selection.mode) }
    }

    init(output: AVPlayer, defaults: UserDefaults, library: RecordingLibrary = .shared, systemPlayback: Bool = false) {
        self.output = output
        self.defaults = defaults
        self.library = library
        self.systemPlayback = systemPlayback
        selection = Selection.restore(defaults.data(forKey: "selection"))
        rounds = min(3, max(0, defaults.object(forKey: "rounds") as? Int ?? 1))
        turnTime = TurnTime(rawValue: defaults.object(forKey: "turnTime") as? Int ?? 1) ?? .longer
        if systemPlayback { connectSystem() }
    }

    @discardableResult
    func select(_ choice: Selection, play autoplay: Bool) async -> Bool {
        guard choice.valid else { return false }
        clearItem()
        round = 1
        isComplete = false
        if choice.surah != selection.surah, !autoplay { hasStarted = false }
        selection = choice
        defaults.set(try? JSONEncoder().encode(choice), forKey: "selection")
        problem = nil
        if autoplay { return await play() }
        publish()
        return true
    }

    @discardableResult
    func play() async -> Bool {
        await start(at: nil)
    }

    @discardableResult
    func play(fromWord index: Int, in verse: Selection) async -> Bool {
        guard selection == verse, verse.words.indices.contains(index) else { return false }
        let start = Timeline.lead + Double(verse.words.start(ofWord: index)) / 1000
        clearItem()
        return await self.start(at: start)
    }

    private func start(at seconds: Double?) async -> Bool {
        shouldResume = false
        if isPlaying { return true }
        isResting = false
        isHeld = false
        isComplete = false
        generation += 1
        let ticket = generation
        hasStarted = true
        isPlaying = true
        problem = nil
        do {
            if output.currentItem == nil {
                let clip = try await Recitation.make(selection, pace: turnTime.pace, from: library)
                guard generation == ticket else { return false }
                timeline = clip.timeline
                let item = AVPlayerItem(asset: clip.asset)
                observe(item)
                output.replaceCurrentItem(with: item)
                if turnTime == .untilTapped, selection.mode == .practice { rest(at: clip.timeline.turn, in: item) }
            }
            if let seconds {
                let time = CMTime(seconds: seconds, preferredTimescale: 44_100)
                let landed = await output.seek(to: time, toleranceBefore: .zero, toleranceAfter: .zero)
                guard generation == ticket else { return false }
                guard landed else { fail(); return false }
            }
            if systemPlayback && !ownsSession {
                let session = AVAudioSession.sharedInstance()
                try session.setCategory(.playback, mode: .spokenAudio)
                try session.setActive(true)
                ownsSession = true
            }
            output.play()
            hasNowPlaying = true
            publish()
            return true
        } catch {
            guard generation == ticket else { return false }
            if case Recitation.Failure.notDownloaded = error {
                fail("\(selection.surah.info.name) isn't fully on your iPhone. Download it to play it.")
            } else {
                fail()
            }
            return false
        }
    }

    func pause() {
        shouldResume = false
        generation += 1
        output.pause()
        isPlaying = false
        isHeld = false
        publish()
    }

    /// Holds your turn while you look at the words, and lets it go on a moment after.
    func hold(_ isOn: Bool) {
        guard isPlaying else { return }
        holds += 1
        if isOn {
            guard position.phase == .recall else { return }
            isHeld = true
            output.pause()
        } else if isHeld {
            let ticket = generation, hold = holds
            Task {
                try? await Task.sleep(for: .milliseconds(350))
                guard generation == ticket, holds == hold, isPlaying, isHeld else { return }
                isHeld = false
                output.play()
            }
        }
    }

    /// Ends your turn and goes on to hear the ayah again.
    func finishTurn() async {
        guard hasStarted, position.phase == .recall, let turn = timeline?.turn else { return }
        generation += 1
        output.pause()
        isPlaying = false
        _ = await start(at: turn + 0.01) // just past it, whatever the player rounds to
    }

    /// Stops at the end of your turn, until you go on.
    private func rest(at turn: Double, in item: AVPlayerItem) {
        restMark = output.addBoundaryTimeObserver(forTimes: [NSValue(time: CMTime(seconds: turn - 0.03, preferredTimescale: 44_100))], queue: .main) { [weak self, weak item] in
            MainActor.assumeIsolated {
                guard let self, let item, self.output.currentItem === item, self.isPlaying else { return }
                self.pause()
                self.isResting = true
            }
        }
    }

    /// A new pace begins with the next time through. What is under way starts over, so that the voice stays where it belongs.
    private func beginAgain() {
        guard timeline != nil else { return }
        let wasPlaying = isPlaying
        clearItem()
        if wasPlaying { Task { await play() } }
    }

    /// Opens the chosen ayah to read it, without playing it.
    func open() {
        hasStarted = true
    }

    /// Stops the ayah and goes back to the page.
    func close() {
        clearItem()
        round = 1
        hasStarted = false
        releaseSession()
        publish()
    }

    func toggle() async {
        if isPlaying { pause() } else { await play() }
    }

    func move(_ step: Int) async {
        guard let target = step == 1 ? next : selection.moved(by: step) else { return }
        await select(target, play: isPlaying)
    }

    private func clearItem() {
        generation += 1
        shouldResume = false
        itemTokens.removeAll()
        output.pause()
        if let restMark { output.removeTimeObserver(restMark) }
        restMark = nil
        output.replaceCurrentItem(with: nil)
        timeline = nil
        isPlaying = false
        isResting = false
        isHeld = false
    }

    private func finished(_ item: AVPlayerItem) async {
        guard output.currentItem === item else { return }
        if selection.mode == .practice, rounds == 0 || round < rounds {
            let count = round + 1
            clearItem()
            round = count
            await play()
        } else if let next = selection.moved(by: 1) {
            await select(next, play: isPlaying)
        } else {
            let first = Selection(surah: selection.surah, mode: selection.mode)
            hasStarted = false
            await select(first, play: false)
            isComplete = true
            releaseSession()
        }
    }

    private func fail(_ message: String = "Audio unavailable. Press Play to retry.") {
        clearItem()
        releaseSession()
        problem = message
        publish()
    }

    /// A surah that was missing may be here now.
    func clearProblem() {
        if problem != nil { problem = nil }
    }

    private func observe(_ item: AVPlayerItem) {
        NotificationCenter.default.publisher(for: AVPlayerItem.didPlayToEndTimeNotification, object: item)
            .receive(on: DispatchQueue.main)
            .sink { [weak self, weak item] _ in
                Task { @MainActor in
                    guard let item else { return }
                    await self?.finished(item)
                }
            }.store(in: &itemTokens)
        NotificationCenter.default.publisher(for: AVPlayerItem.failedToPlayToEndTimeNotification, object: item)
            .receive(on: DispatchQueue.main)
            .sink { [weak self, weak item] _ in
                Task { @MainActor in
                    guard let self, let item, self.output.currentItem === item else { return }
                    self.fail()
                }
            }.store(in: &itemTokens)
        item.publisher(for: \.status).filter { $0 == .failed }
            .receive(on: DispatchQueue.main)
            .sink { [weak self, weak item] _ in
                Task { @MainActor in
                    guard let self, let item, self.output.currentItem === item else { return }
                    self.fail()
                }
            }.store(in: &itemTokens)
    }

    private func releaseSession() {
        guard systemPlayback else { return }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        hasNowPlaying = false
        if ownsSession {
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
        ownsSession = false
        shouldResume = false
    }

    private func publish() {
        guard systemPlayback else { return }
        let commands = MPRemoteCommandCenter.shared()
        commands.nextTrackCommand.isEnabled = selection.moved(by: 1) != nil
        commands.previousTrackCommand.isEnabled = selection.moved(by: -1) != nil
        guard hasNowPlaying else { return }
        let seconds = output.currentTime().seconds
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: selection.title,
            MPMediaItemPropertyArtist: Selection.reciter,
            MPMediaItemPropertyAlbumTitle: selection.mode.rawValue,
            MPNowPlayingInfoPropertyPlaybackQueueIndex: selection.ayah - 1,
            MPNowPlayingInfoPropertyPlaybackQueueCount: selection.surah.info.count,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: max(0, seconds.isFinite ? seconds : 0),
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0
        ]
        if let timeline { info[MPMediaItemPropertyPlaybackDuration] = timeline.end }
        if let image = CoverArt.image(for: selection.surah) { info[MPMediaItemPropertyArtwork] = MPMediaItemArtwork(boundsSize: image.size) { _ in image } }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    private func connectSystem() {
        let commands = MPRemoteCommandCenter.shared()
        func bind(_ command: MPRemoteCommand, _ action: @escaping @MainActor (RecitationPlayer) async -> Void) {
            command.isEnabled = true
            command.addTarget { [weak self] _ in
                Task { @MainActor in
                    if let self { await action(self) }
                }
                return .success
            }
        }
        bind(commands.playCommand) { _ = await $0.play() }
        bind(commands.pauseCommand) { $0.pause() }
        bind(commands.togglePlayPauseCommand) { await $0.toggle() }
        bind(commands.nextTrackCommand) { await $0.move(1) }
        bind(commands.previousTrackCommand) { await $0.move(-1) }
        publish()

        NotificationCenter.default.publisher(for: AVAudioSession.interruptionNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] notification in
                Task { @MainActor in
                    guard let self,
                          let raw = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                          let type = AVAudioSession.InterruptionType(rawValue: raw) else { return }
                    if type == .began {
                        let wasPlaying = self.isPlaying
                        self.pause()
                        self.ownsSession = false
                        self.shouldResume = wasPlaying
                    } else if type == .ended {
                        let options = AVAudioSession.InterruptionOptions(rawValue: notification.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0)
                        let resume = self.shouldResume && options.contains(.shouldResume)
                        self.shouldResume = false
                        if resume { await self.play() }
                    }
                }
            }.store(in: &systemTokens)
        NotificationCenter.default.publisher(for: AVAudioSession.routeChangeNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] notification in
                Task { @MainActor in
                    guard let self,
                          let raw = notification.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt,
                          AVAudioSession.RouteChangeReason(rawValue: raw) == .oldDeviceUnavailable else { return }
                    self.pause()
                }
            }.store(in: &systemTokens)
    }
}
