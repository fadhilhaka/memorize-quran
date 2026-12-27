import SwiftUI
import QuranCore

extension PlaybackEngine {
    var displayTitle: String {
        guard let session else { return "" }
        if let ayah = currentAyah ?? currentStep?.segment?.start,
           let name = SurahCatalog.surah(session.range.surah)?.transliteration {
            return "\(name) · Ayah \(ayah)"
        }
        return session.title
    }

    var statusLine: String {
        switch state {
        case .loading: return "Loading recitation…"
        case .reciteBack: return "Your turn to recite"
        case .paused: return "Paused"
        case .finished: return "Session complete"
        case let .failed(message): return message
        case .idle, .playing:
            if let pass = passLabel { return "Repeat \(pass)" }
            return session?.isListening == true ? "Listening" : "Memorizing"
        }
    }
}

struct ProgressRing: View {
    let progress: Double
    var lineWidth: CGFloat = 4
    var tint: Color = .accentColor

    var body: some View {
        ZStack {
            Circle().stroke(Color.secondary.opacity(0.25), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: max(0.001, min(1, progress)))
                .stroke(tint, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .accessibilityElement()
        .accessibilityLabel("Session progress")
        .accessibilityValue("\(Int((progress * 100).rounded())) percent")
    }
}

struct MiniPlayerView: View {
    @EnvironmentObject private var engine: PlaybackEngine
    var onOpen: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            ProgressRing(progress: engine.sessionProgress)
                .frame(width: 34, height: 34)
            VStack(alignment: .leading, spacing: 2) {
                Text(engine.displayTitle)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                Text(engine.statusLine)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            Button {
                engine.togglePlayPause()
            } label: {
                Image(systemName: engine.isActive ? "pause.fill" : "play.fill")
                    .font(.title3)
                    .frame(width: 44, height: 44)
            }
            .accessibilityLabel(engine.isActive ? "Pause" : "Play")
            Button {
                engine.next()
            } label: {
                Image(systemName: "forward.end.fill")
                    .font(.title3)
                    .frame(width: 44, height: 44)
            }
            .accessibilityLabel("Next ayah")
        }
        .padding(.leading, 14)
        .padding(.trailing, 6)
        .padding(.vertical, 6)
        .glassSurface(Capsule())
        .contentShape(Capsule())
        .onTapGesture(perform: onOpen)
        .accessibilityAction(named: "Open player", onOpen)
    }
}

/// The full player: the current ayah large, its repeat count, and a visible
/// countdown when it's the listener's turn to recite.
struct SessionView: View {
    @EnvironmentObject private var engine: PlaybackEngine
    @EnvironmentObject private var repository: ContentRepository
    @EnvironmentObject private var settings: AppSettings
    @Environment(\.dismiss) private var dismiss
    @CurrentSkyTheme private var theme
    @State private var verses: [Verse] = []
    @State private var hideText = false

    private var currentVerse: Verse? {
        guard let ayah = engine.currentAyah ?? engine.currentStep?.segment?.start else { return nil }
        return verses.first { $0.key.ayah == ayah }
    }

    var body: some View {
        ZStack {
            SkyBackground()
            VStack(spacing: 24) {
                HStack {
                    Button { dismiss() } label: {
                        Image(systemName: "chevron.down").font(.title3.weight(.semibold))
                    }
                    .accessibilityLabel("Close player")
                    Spacer()
                    Text(engine.session?.title ?? "")
                        .font(.headline)
                    Spacer()
                    Button {
                        hideText.toggle()
                    } label: {
                        Image(systemName: hideText ? "eye.slash.fill" : "eye")
                            .font(.title3)
                    }
                    .accessibilityLabel(hideText ? "Show ayah text" : "Hide ayah text")
                }

                Spacer()

                ZStack {
                    ProgressRing(progress: engine.sessionProgress, lineWidth: 6, tint: theme.accent)
                        .frame(width: 220, height: 220)
                    VStack(spacing: 6) {
                        Text(engine.displayTitle)
                            .font(.title3.weight(.semibold))
                            .multilineTextAlignment(.center)
                        statusView
                    }
                    .padding(30)
                }

                if let verse = currentVerse {
                    VStack(spacing: 12) {
                        Text(verse.arabic)
                            .font(Typography.arabic(size: 30))
                            .multilineTextAlignment(.center)
                            .lineSpacing(10)
                            .environment(\.layoutDirection, .rightToLeft)
                            .blur(radius: hideText ? 10 : 0)
                        if settings.showTranslation, let t = verse.translation, !hideText {
                            Text(t)
                                .font(.callout)
                                .foregroundStyle(theme.secondaryText)
                                .multilineTextAlignment(.center)
                        }
                    }
                    .glassCard()
                }

                Spacer()
                controls
            }
            .padding(24)
        }
        .foregroundStyle(theme.text)
        .environment(\.colorScheme, theme.colorScheme)
        .task(id: engine.session?.range.surah) {
            guard let surah = engine.session?.range.surah else { return }
            verses = (try? await repository.verses(surah: surah)) ?? []
        }
    }

    @ViewBuilder
    private var statusView: some View {
        if case let .reciteBack(until) = engine.state {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                let left = max(0, Int(until.timeIntervalSince(context.date).rounded(.up)))
                Label("Your turn · \(left)s", systemImage: "mic")
                    .font(.subheadline.weight(.semibold))
            }
        } else {
            Text(engine.statusLine)
                .font(.subheadline)
                .foregroundStyle(theme.secondaryText)
        }
    }

    private var controls: some View {
        HStack(spacing: 28) {
            Menu {
                ForEach(PlaybackEngine.rates, id: \.self) { r in
                    Button("\(r.formatted())×") { engine.setRate(r) }
                }
            } label: {
                Text("\(engine.rate.formatted())×")
                    .font(.callout.monospacedDigit().weight(.semibold))
                    .frame(width: 52, height: 44)
            }
            .accessibilityLabel("Playback speed")

            Button { engine.previous() } label: {
                Image(systemName: "backward.end.fill").font(.title2)
            }
            .accessibilityLabel("Restart ayah")

            Button { engine.togglePlayPause() } label: {
                Image(systemName: engine.isActive ? "pause.fill" : "play.fill")
                    .font(.largeTitle)
                    .frame(width: 76, height: 76)
                    .glassSurface(Circle())
            }
            .accessibilityLabel(engine.isActive ? "Pause" : "Play")

            Button { engine.next() } label: {
                Image(systemName: "forward.end.fill").font(.title2)
            }
            .accessibilityLabel("Next ayah")

            Button {
                engine.stop()
                dismiss()
            } label: {
                Image(systemName: "stop.fill").font(.title3)
                    .frame(width: 52, height: 44)
            }
            .accessibilityLabel("Stop")
        }
    }
}
