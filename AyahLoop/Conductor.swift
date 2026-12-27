import Combine
import SwiftUI
import UIKit

/// Keeps the screen on while there is something to read along with, or a download that would stop.
@MainActor
enum ScreenLock {
    enum Reason { case reading, download }
    private static var reasons: Set<Reason> = [] { didSet { UIApplication.shared.isIdleTimerDisabled = !reasons.isEmpty } }
    static func hold(_ reason: Reason) { reasons.insert(reason) }
    static func release(_ reason: Reason) { reasons.remove(reason) }
}

/// Counts the frames. Views that are drawn anew for each of them watch this and nothing else.
@MainActor
final class Beat: ObservableObject {
    @Published fileprivate(set) var frame = 0
}

/// Keeps the stage in time with the voice: for every frame it asks the player where the recitation is, moves the stage
/// on and has it drawn. When nothing moves it rests.
@MainActor
final class Conductor: NSObject, ObservableObject {
    @Published private(set) var phase = ReadingPosition.Phase.listen
    /// The surah that is being looked at.
    @Published private(set) var visible: Surah
    let beat = Beat(), stage = Stage(), player: RecitationPlayer
    /// Brings the page to an ayah that is out of view. Set by the view that scrolls.
    var scrollTo: (_ offset: CGFloat, _ animated: Bool) -> Void = { _, _ in }
    private var link: CADisplayLink?
    private var last: CFTimeInterval = 0
    private var loading: Set<Surah> = []
    private var place: Selection?
    private var tokens = Set<AnyCancellable>()
    private let nudge = UIImpactFeedbackGenerator(style: .soft)

    init(player: RecitationPlayer) {
        self.player = player
        visible = player.selection.surah
        super.init()
        stage.fetch = { [weak self] in self?.load($0) }
        player.objectWillChange.receive(on: DispatchQueue.main).sink { [weak self] _ in self?.wake() }.store(in: &tokens)
        player.$isPlaying.removeDuplicates().sink { $0 ? ScreenLock.hold(.reading) : ScreenLock.release(.reading) }.store(in: &tokens)
        // The surah of the last visit is there with the first frame.
        if let text = SurahText(player.selection.surah) { stage.add(text) }
        stage.advance(0, to: moment)
        wake()
    }

    func wake() {
        if link == nil {
            let link = CADisplayLink(target: self, selector: #selector(tick))
            link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
            link.add(to: .main, forMode: .common)
            self.link = link
        }
        guard link?.isPaused != false || last == 0 else { return }
        last = 0
        link?.isPaused = false
    }

    private func load(_ surah: Surah) {
        guard loading.insert(surah).inserted else { return }
        Task.detached(priority: .userInitiated) {
            let text = SurahText(surah)
            await MainActor.run {
                if let text { self.stage.add(text); self.loading.remove(surah) }
                self.wake()
            }
        }
    }

    var moment: Moment {
        let choice = player.selection, position = player.position
        return Moment(surah: choice.surah, ayah: choice.ayah, phase: position.phase, milliseconds: position.milliseconds, length: (player.timeline?.clip ?? 0) * 1000,
                      ready: position.ready, parts: position.parts, isPlaying: player.isPlaying, hasStarted: player.hasStarted, isComplete: player.isComplete)
    }

    @objc private func tick(_ link: CADisplayLink) {
        // The picture is seen when the frame ends, so it is drawn for that moment.
        let time = last == 0 ? link.targetTimestamp - link.timestamp : link.targetTimestamp - last
        last = link.targetTimestamp
        advance(min(0.1, max(0, time)))
        if !player.isPlaying, stage.isStill, loading.isEmpty { link.isPaused = true }
    }

    func advance(_ time: Double) {
        let now = moment
        stage.advance(time, to: now)
        if now.phase != phase {
            phase = now.phase
            if phase == .recall, now.isPlaying, UIApplication.shared.applicationState == .active { nudge.impactOccurred() }
        }
        follow()
        if stage.visible != visible { visible = stage.visible }
        beat.frame &+= 1
    }

    /// The text has another size, so the chosen ayah stands somewhere else.
    func refocus() { place = nil }

    /// The page goes to an ayah chosen elsewhere, and stays put for one that was touched on it.
    private func follow() {
        let now = stage.moment
        guard place?.surah != now.surah || place?.ayah != now.ayah else { return }
        let isNew = place == nil
        place = Selection(surah: now.surah, ayah: now.ayah)
        if !stage.isInView, let offset = stage.scrollTarget(for: now.ayah) { scrollTo(offset, !isNew && !stage.isOpen && !stage.options.calm) }
    }
}
