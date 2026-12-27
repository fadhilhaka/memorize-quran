import SwiftUI
import QuranCore

struct LibraryView: View {
    @EnvironmentObject private var hifz: HifzStore
    @State private var query = ""

    private var surahs: [Surah] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard !q.isEmpty else { return SurahCatalog.all }
        return SurahCatalog.all.filter {
            $0.transliteration.lowercased().contains(q)
                || $0.meaning.lowercased().contains(q)
                || $0.arabicName.contains(q)
                || String($0.id) == q
        }
    }

    var body: some View {
        let known = hifz.progress.memorizedKeys
        List(surahs) { surah in
            NavigationLink(value: surah.id) {
                SurahRow(surah: surah, memorized: known.filter { $0.surah == surah.id }.count)
            }
        }
        .listStyle(.plain)
        .navigationTitle("Quran")
        .searchable(text: $query, prompt: "Surah name or number")
        .navigationDestination(for: Int.self) { number in
            ReaderView(surahNumber: number)
        }
    }
}

struct SurahRow: View {
    let surah: Surah
    let memorized: Int

    var body: some View {
        HStack(spacing: 14) {
            Text("\(surah.id)")
                .font(.callout.monospacedDigit().weight(.semibold))
                .frame(width: 38, height: 38)
                .background(Circle().strokeBorder(Color.secondary.opacity(0.5), lineWidth: 1))
            VStack(alignment: .leading, spacing: 2) {
                Text(surah.transliteration).font(.body.weight(.medium))
                Text("\(surah.meaning) · \(surah.ayahCount) ayahs")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if memorized > 0 {
                    ProgressView(value: Double(memorized), total: Double(surah.ayahCount))
                        .accessibilityLabel("\(memorized) of \(surah.ayahCount) ayahs memorized")
                }
            }
            Spacer()
            Text(surah.arabicName)
                .font(Typography.arabic(size: 22))
                .accessibilityHidden(true)
        }
        .padding(.vertical, 4)
    }
}
