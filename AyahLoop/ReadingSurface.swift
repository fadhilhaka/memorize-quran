import SwiftUI
import UIKit

/// The page and the open ayah: a canvas, and above it an empty scroll view that lends it the scrolling, the touches and
/// VoiceOver of iOS.
struct ReadingSurface: View {
    let conductor: Conductor

    var body: some View {
        ZStack {
            Page(beat: conductor.beat, stage: conductor.stage).accessibilityHidden(true)
            Touches(conductor: conductor)
        }
    }

    private struct Page: View {
        @ObservedObject var beat: Beat
        let stage: Stage
        var body: some View {
            Canvas { context, _ in stage.draw(context) }
        }
    }
}

private struct Touches: UIViewRepresentable {
    let conductor: Conductor
    func makeUIView(context: Context) -> TouchView { TouchView(conductor) }
    func updateUIView(_ view: TouchView, context: Context) { view.fit() }
}

private final class TouchView: UIScrollView, UIScrollViewDelegate, UIGestureRecognizerDelegate {
    private let conductor: Conductor
    private var stage: Stage { conductor.stage }
    private var player: RecitationPlayer { conductor.player }
    private lazy var turning = UIPanGestureRecognizer(target: self, action: #selector(turn))
    private lazy var peeking = UILongPressGestureRecognizer(target: self, action: #selector(peek))
    private var pulled: CGFloat = 0

    init(_ conductor: Conductor) {
        self.conductor = conductor
        super.init(frame: .zero)
        delegate = self
        backgroundColor = .clear
        contentInsetAdjustmentBehavior = .never
        showsVerticalScrollIndicator = false
        alwaysBounceVertical = true
        delaysContentTouches = false
        addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tap)))
        peeking.minimumPressDuration = 0.12
        peeking.allowableMovement = 24
        for gesture in [turning, peeking] { gesture.delegate = self; addGestureRecognizer(gesture) }
        conductor.scrollTo = { [weak self] offset, animated in
            guard let self else { return }
            self.fit()
            self.setContentOffset(CGPoint(x: 0, y: min(offset, max(0, self.contentSize.height - self.bounds.height))), animated: animated)
        }
    }

    required init?(coder: NSCoder) { nil }

    override func layoutSubviews() {
        super.layoutSubviews()
        fit()
    }

    func fit() {
        let height = max(bounds.height, stage.pageHeight + stage.top + stage.bottom + 10)
        if abs(contentSize.height - height) > 0.5 || contentSize.width != bounds.width { contentSize = CGSize(width: bounds.width, height: height) }
        isScrollEnabled = !stage.isOpen
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        fit()
        stage.scroll = contentOffset.y
        conductor.wake()
    }

    override func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool {
        if gesture === turning { return stage.isOpen }
        if gesture === peeking { return stage.isOpen && stage.moment.phase == .recall }
        return super.gestureRecognizerShouldBegin(gesture)
    }

    @objc private func tap(_ gesture: UITapGestureRecognizer) {
        // On your turn a tap says that you are done.
        if stage.isOpen, stage.moment.phase == .recall { Task { await player.finishTurn() }; return }
        guard let place = stage.hit(gesture.location(in: superview)) else { return }
        let isOwn = place.surah == player.selection.surah && place.ayah == player.selection.ayah
        if stage.isOpen, isOwn {
            say(place.word)
        } else if isOwn, !player.isComplete {
            player.open()
        } else {
            choose(place.surah, place.ayah)
        }
    }

    private func say(_ word: Int) {
        let verse = player.selection
        Task { await player.play(fromWord: word, in: verse) }
    }

    private func choose(_ surah: Surah, _ ayah: Int) {
        UISelectionFeedbackGenerator().selectionChanged()
        Task { await player.select(Selection(surah: surah, ayah: ayah, mode: player.selection.mode), play: player.isPlaying) }
    }

    @objc private func peek(_ gesture: UILongPressGestureRecognizer) {
        switch gesture.state {
        case .began: stage.isPeeking = true; player.hold(true)
        case .ended, .cancelled, .failed: stage.isPeeking = false; player.hold(false)
        default: return
        }
        conductor.wake()
    }

    /// A drag moves a long ayah, and beyond its end, or for any other, turns to the ayah before or after it.
    @objc private func turn(_ gesture: UIPanGestureRecognizer) {
        let choice = player.selection
        switch gesture.state {
        case .began:
            pulled = 0
        case .changed:
            let step = -gesture.translation(in: self).y
            gesture.setTranslation(.zero, in: self)
            pulled += pulled == 0 ? stage.shift(by: step) : step
            stage.drag = pulled == 0 ? nil : clamp(pulled / 230, choice.moved(by: -1) == nil ? -0.12 : -0.6, choice.moved(by: 1) == nil ? 0.12 : 0.6)
        case .ended:
            let speed = -gesture.velocity(in: self).y
            stage.drag = nil
            if pulled > 56 || pulled > 20 && speed > 500 { move(1) }
            if pulled < -56 || pulled < -20 && speed < -500 { move(-1) }
        default:
            stage.drag = nil
        }
        conductor.wake()
    }

    private func move(_ step: Int) { Task { await player.move(step) } }

    // MARK: VoiceOver

    private final class Element: UIAccessibilityElement {
        var act: () -> Void = {}
        override func accessibilityActivate() -> Bool { act(); return true }
    }

    override var isAccessibilityElement: Bool { get { false } set {} }
    override var accessibilityElements: [Any]? {
        get {
            stage.spoken().map { item in
                let element = Element(accessibilityContainer: self)
                element.accessibilityLabel = item.label
                element.accessibilityValue = item.value
                element.accessibilityHint = item.hint
                element.accessibilityTraits = item.isCurrent ? [.button, .selected] : .button
                element.accessibilityFrame = UIAccessibility.convertToScreenCoordinates(item.frame, in: superview ?? self)
                element.act = { [weak self] in
                    if self?.stage.isOpen == true, self?.stage.moment.phase == .recall { Task { await self?.player.finishTurn() } }
                    else if let word = item.word { self?.say(word) } else if item.isCurrent { self?.player.open() } else { self?.choose(item.surah, item.ayah) }
                }
                return element
            }
        }
        set {}
    }
}
