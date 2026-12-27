import Charts
import SwiftUI
import QuranCore

/// One clear next step at the top (grug's single idea per screen), the day's
/// reviews under it, and the whole hifz as a full-width chart (Tide Guide).
struct TodayView: View {
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var hifz: HifzStore
    @EnvironmentObject private var engine: PlaybackEngine
    @CurrentSkyTheme private var theme
    @State private var setup: SetupRequest?

    private static let hijri: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .islamicUmmAlQura)
        f.dateStyle = .long
        return f
    }()

    var body: some View {
        let plan = hifz.todayPlan()
        ZStack {
            SkyBackground()
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    header
                    if settings.apiClient == nil { connectCard }
                    if let lesson = plan.newLesson { lessonCard(lesson) }
                    reviewCard(title: "Recent review", caption: "Sabqi · passages from the last few days", passages: plan.recentReview)
                    reviewCard(title: "Older review", caption: "Manzil · passages you hold well", passages: plan.oldReview)
                    HifzMapView(progress: hifz.progress, theme: theme)
                    carCard
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
            }
        }
        .foregroundStyle(theme.text)
        .environment(\.colorScheme, theme.colorScheme)
        .toolbar(.hidden, for: .navigationBar)
        .sheet(item: $setup) { request in
            MemorizeSetupView(range: request.range, purpose: .newLesson, defaults: settings.memorization)
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("\(theme.phase.displayName) · \(Self.hijri.string(from: Date()))")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(theme.secondaryText)
            Text("Today")
                .font(.largeTitle.bold())
            if hifz.streak > 0 {
                Label("\(hifz.streak)-day streak", systemImage: "flame")
                    .font(.subheadline)
                    .foregroundStyle(theme.secondaryText)
            }
        }
        .padding(.top, 8)
        .accessibilityElement(children: .combine)
    }

    private var connectCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Connect a content source", systemImage: "antenna.radiowaves.left.and.right")
                .font(.headline)
            Text("Recitations and ayah text come from Quran Foundation through your own small server. Add its address in Settings.")
                .font(.subheadline)
                .foregroundStyle(theme.secondaryText)
        }
        .glassCard()
    }

    private func lessonCard(_ lesson: AyahRange) -> some View {
        let surah = SurahCatalog.surah(lesson.surah)
        return VStack(alignment: .leading, spacing: 12) {
            Text("New lesson")
                .font(.caption.weight(.semibold))
                .textCase(.uppercase)
                .foregroundStyle(theme.secondaryText)
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(surah?.transliteration ?? "")
                        .font(.title.bold())
                    Text("Ayahs \(lesson.start)–\(lesson.end) · \(lesson.count) ayahs")
                        .font(.subheadline)
                        .foregroundStyle(theme.secondaryText)
                }
                Spacer()
                Text(surah?.arabicName ?? "")
                    .font(Typography.arabic(size: 34))
                    .accessibilityHidden(true)
            }
            HStack(spacing: 12) {
                Button {
                    AppServices.shared.startNewLesson(lesson)
                } label: {
                    Label("Start", systemImage: "play.fill")
                        .font(.headline)
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.borderedProminent)
                .tint(theme.accent)
                Button {
                    setup = SetupRequest(range: lesson)
                } label: {
                    Label("Adjust", systemImage: "slider.horizontal.3")
                        .frame(minHeight: 44)
                }
                .buttonStyle(.bordered)
            }
        }
        .glassCard()
    }

    @ViewBuilder
    private func reviewCard(title: String, caption: String, passages: [MemorizedPassage]) -> some View {
        if !passages.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text(title).font(.headline)
                Text(caption)
                    .font(.caption)
                    .foregroundStyle(theme.secondaryText)
                ForEach(passages) { passage in
                    HStack {
                        VStack(alignment: .leading) {
                            Text(label(passage.range)).font(.body.weight(.medium))
                            Text("\(passage.range.count) ayahs · every \(passage.intervalDays) days")
                                .font(.caption)
                                .foregroundStyle(theme.secondaryText)
                        }
                        Spacer()
                        Button {
                            AppServices.shared.startReview(passage)
                        } label: {
                            Image(systemName: "play.circle.fill")
                                .font(.title)
                        }
                        .accessibilityLabel("Review \(label(passage.range))")
                    }
                }
            }
            .glassCard()
        }
    }

    private var carCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("In the car", systemImage: "car")
                .font(.headline)
            Text("Today's lesson and reviews appear in CarPlay under Today. Spoken cues say which ayah comes next, and your rating waits here until you've stopped.")
                .font(.subheadline)
                .foregroundStyle(theme.secondaryText)
        }
        .glassCard()
    }

    private func label(_ range: AyahRange) -> String {
        let name = SurahCatalog.surah(range.surah)?.transliteration ?? ""
        return range.isSingleAyah ? "\(name) \(range.start)" : "\(name) \(range.start)–\(range.end)"
    }
}

struct SetupRequest: Identifiable {
    let id = UUID()
    let range: AyahRange
}

/// Thirty bars, one per juz. Each bar also carries its percentage for
/// VoiceOver, and the summary line states the total in words.
struct HifzMapView: View {
    let progress: HifzProgress
    let theme: SkyTheme

    var body: some View {
        let perJuz = progress.memorizedPerJuz
        let fractions = (0..<30).map { Double(perJuz[$0]) / Double(max(1, SurahCatalog.ayahsPerJuz[$0])) }
        VStack(alignment: .leading, spacing: 10) {
            Text("Your hifz").font(.headline)
            Text("\(progress.memorizedAyahCount.formatted()) of \(SurahCatalog.totalAyahs.formatted()) ayahs")
                .font(.subheadline)
                .foregroundStyle(theme.secondaryText)
            Chart(0..<30, id: \.self) { i in
                BarMark(
                    x: .value("Juz", i + 1),
                    y: .value("Memorized", fractions[i]))
                    .foregroundStyle(theme.accent)
                    .accessibilityLabel("Juz \(i + 1)")
                    .accessibilityValue("\(Int((fractions[i] * 100).rounded())) percent")
            }
            .chartYScale(domain: 0...1)
            .chartYAxis {
                AxisMarks(values: [0.0, 0.5, 1.0]) { value in
                    AxisGridLine()
                    AxisValueLabel {
                        if let v = value.as(Double.self) { Text("\(Int(v * 100))%") }
                    }
                }
            }
            .chartXAxis {
                AxisMarks(values: [1, 10, 20, 30])
            }
            .frame(height: 150)
        }
        .glassCard()
    }
}
