import SwiftUI
import QuranCore

/// The surah's text with the reciting ayah highlighted (Speechify's follow-along
/// reading). "Test myself" hides the Arabic so each ayah can be recited from
/// memory and revealed with a tap.
struct ReaderView: View {
    let surahNumber: Int

    @EnvironmentObject private var repository: ContentRepository
    @EnvironmentObject private var engine: PlaybackEngine
    @EnvironmentObject private var settings: AppSettings
    @CurrentSkyTheme private var theme
    @State private var verses: [Verse] = []
    @State private var errorText: String?
    @State private var loading = true
    @State private var testMode = false
    @State private var revealed: Set<Int> = []
    @State private var setup: SetupRequest?

    private var surah: Surah? { SurahCatalog.surah(surahNumber) }

    private var playingAyahHere: Int? {
        guard engine.session?.range.surah == surahNumber else { return nil }
        return engine.currentAyah
    }

    var body: some View {
        ScrollViewReader { proxy in
            List {
                headerSection
                if loading {
                    ProgressView().frame(maxWidth: .infinity)
                } else if let errorText {
                    Label(errorText, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(verses) { verse in
                        ayahRow(verse)
                            .id(verse.key.ayah)
                    }
                }
            }
            .listStyle(.plain)
            .onChange(of: engine.currentAyah) { _, _ in
                guard let ayah = playingAyahHere else { return }
                withAnimation(.easeInOut) { proxy.scrollTo(ayah, anchor: .center) }
            }
        }
        .navigationTitle(surah?.transliteration ?? "")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button {
                    testMode.toggle()
                    revealed = []
                } label: {
                    Image(systemName: testMode ? "eye.slash.fill" : "eye.slash")
                }
                .accessibilityLabel(testMode ? "Show all ayahs" : "Test myself")

                Menu {
                    Button {
                        engine.listen(surah: surahNumber)
                    } label: {
                        Label("Listen from the start", systemImage: "play")
                    }
                    if let s = surah {
                        Button {
                            setup = SetupRequest(range: AyahRange(surah: s.id, start: 1, end: min(5, s.ayahCount)))
                        } label: {
                            Label("Memorize ayahs…", systemImage: "repeat")
                        }
                    }
                } label: {
                    Image(systemName: "play.circle")
                }
                .accessibilityLabel("Play options")
            }
        }
        .task(id: settings.translationID) { await load() }
        .sheet(item: $setup) { request in
            MemorizeSetupView(range: request.range, purpose: .newLesson, defaults: settings.memorization)
        }
    }

    private var headerSection: some View {
        VStack(spacing: 6) {
            Text(surah?.arabicName ?? "")
                .font(Typography.arabic(size: 40))
            Text("\(surah?.meaning ?? "") · \(surah?.revelation == .medinan ? "Medinan" : "Meccan") · \(surah?.ayahCount ?? 0) ayahs")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .listRowSeparator(.hidden)
    }

    private func ayahRow(_ verse: Verse) -> some View {
        let isPlaying = playingAyahHere == verse.key.ayah
        let hidden = testMode && !revealed.contains(verse.key.ayah)
        return VStack(alignment: .trailing, spacing: 10) {
            HStack {
                Text("\(verse.key.ayah)")
                    .font(.caption.monospacedDigit().weight(.semibold))
                    .padding(6)
                    .background(Circle().strokeBorder(Color.secondary.opacity(0.5)))
                if isPlaying {
                    Image(systemName: "speaker.wave.2.fill")
                        .foregroundStyle(theme.accent)
                        .accessibilityLabel("Now reciting")
                }
                Spacer()
            }
            Text(verse.arabic)
                .font(Typography.arabic(size: 30))
                .lineSpacing(12)
                .multilineTextAlignment(.trailing)
                .frame(maxWidth: .infinity, alignment: .trailing)
                .environment(\.layoutDirection, .rightToLeft)
                .blur(radius: hidden ? 9 : 0)
                .accessibilityLabel(hidden ? "Hidden ayah \(verse.key.ayah). Double tap to reveal." : verse.arabic)
            if settings.showTranslation, let t = verse.translation, !hidden {
                Text(t)
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(.vertical, 8)
        .contentShape(Rectangle())
        .onTapGesture {
            if testMode { revealed.insert(verse.key.ayah) }
        }
        .listRowBackground(isPlaying ? theme.accent.opacity(0.12) : Color.clear)
        .contextMenu {
            Button {
                engine.listen(surah: surahNumber, from: verse.key.ayah)
            } label: {
                Label("Play from here", systemImage: "play")
            }
            Button {
                let end = min(verse.key.ayah + 4, surah?.ayahCount ?? verse.key.ayah)
                setup = SetupRequest(range: AyahRange(surah: surahNumber, start: verse.key.ayah, end: end))
            } label: {
                Label("Memorize from here", systemImage: "repeat")
            }
        }
    }

    private func load() async {
        loading = true
        defer { loading = false }
        do {
            verses = try await repository.verses(surah: surahNumber)
            errorText = nil
        } catch {
            errorText = error.localizedDescription
        }
    }
}
