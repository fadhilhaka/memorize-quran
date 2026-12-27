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
    @Published private(set) var problem: String?
    private let output: AVPlayer
    private let defaults: UserDefaults
    private let library: RecordingLibrary
    private let systemPlayback: Bool
    private(set) var duration = 0.0
    private var generation = 0
    private var shouldResume = false
    private var ownsSession = false
    private var hasNowPlaying = false
    private var itemTokens = Set<AnyCancellable>()
    private var systemTokens = Set<AnyCancellable>()
    /// Read from the audio itself at the moment of asking, so that what is drawn follows the voice exactly.
    var elapsed: Double {
        let seconds = duration > 0 ? output.currentTime().seconds : 0
        return seconds.isFinite ? min(duration, max(0, seconds)) : 0
    }
    var progress: Double { duration > 0 ? elapsed / duration : 0 }
    var readingPosition: ReadingPosition {
        ReadingPosition(mode: selection.mode, elapsed: elapsed, duration: duration)
    }

    init(output: AVPlayer, defaults: UserDefaults, library: RecordingLibrary = .shared, systemPlayback: Bool = false) {
        self.output = output
        self.defaults = defaults
        self.library = library
        self.systemPlayback = systemPlayback
        selection = Selection.restore(defaults.data(forKey: "selection"))
        if systemPlayback { connectSystem() }
    }

    @discardableResult
    func select(_ choice: Selection, play autoplay: Bool) async -> Bool {
        guard choice.valid else { return false }
        clearItem()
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
        await start(offsetMS: nil)
    }

    @discardableResult
    func play(fromWord index: Int, in verse: Selection) async -> Bool {
        guard selection == verse, verse.words.indices.contains(index) else { return false }
        let startMS = verse.words.start(ofWord: index)
        clearItem()
        return await start(offsetMS: startMS)
    }

    private func start(offsetMS: Int?) async -> Bool {
        shouldResume = false
        if isPlaying { return true }
        generation += 1
        let ticket = generation
        hasStarted = true
        isPlaying = true
        problem = nil
        do {
            if output.currentItem == nil {
                let clip = try await Recitation.make(selection, from: library)
                guard generation == ticket else { return false }
                duration = clip.duration
                let item = AVPlayerItem(asset: clip.asset)
                observe(item)
                output.replaceCurrentItem(with: item)
            }
            if let offsetMS {
                let time = CMTime(value: Int64(offsetMS), timescale: 1000)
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
        publish()
    }

    /// Opens the chosen ayah to read it, without playing it.
    func open() {
        hasStarted = true
    }

    /// Stops the ayah and goes back to the page.
    func close() {
        clearItem()
        hasStarted = false
        releaseSession()
        publish()
    }

    func toggle() async {
        if isPlaying { pause() } else { await play() }
    }

    func move(_ step: Int) async {
        guard let target = selection.moved(by: step) else { return }
        await select(target, play: isPlaying)
    }

    private func clearItem() {
        generation += 1
        shouldResume = false
        itemTokens.removeAll()
        output.pause()
        output.replaceCurrentItem(with: nil)
        duration = 0
        isPlaying = false
    }

    private func finished(_ item: AVPlayerItem) async {
        guard output.currentItem === item else { return }
        if let next = selection.moved(by: 1) {
            await select(next, play: isPlaying)
        } else {
            let first = Selection(surah: selection.surah, mode: selection.mode)
            hasStarted = false
            await select(first, play: false)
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
        if duration > 0 { info[MPMediaItemPropertyPlaybackDuration] = duration }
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
