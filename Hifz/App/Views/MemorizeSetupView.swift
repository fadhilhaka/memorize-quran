import SwiftUI
import QuranCore

/// Everything a session needs is chosen here, on the phone, before driving.
struct MemorizeSetupView: View {
    let surah: Surah
    let purpose: PlaybackPurpose

    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var engine: PlaybackEngine
    @EnvironmentObject private var repository: ContentRepository
    @Environment(\.dismiss) private var dismiss

    @State private var start: Int
    @State private var end: Int
    @State private var memo: MemorizationSettings
    @State private var estimate: String?

    init(range: AyahRange, purpose: PlaybackPurpose, defaults: MemorizationSettings) {
        self.surah = SurahCatalog.surah(range.surah) ?? SurahCatalog.all[0]
        self.purpose = purpose
        _start = State(initialValue: range.start)
        _end = State(initialValue: range.end)
        _memo = State(initialValue: defaults)
    }

    private var range: AyahRange { AyahRange(surah: surah.id, start: start, end: end) }

    private struct EstimateKey: Hashable {
        let range: AyahRange
        let memo: MemorizationSettings
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Passage") {
                    Stepper("From ayah \(start)", value: $start, in: 1...end)
                    Stepper("To ayah \(end)", value: $end, in: start...surah.ayahCount)
                }

                Section {
                    Picker("Method", selection: $memo.method) {
                        Text("Ayah by ayah").tag(MemorizationMethod.ayahByAyah)
                        Text("Chain").tag(MemorizationMethod.chain)
                        Text("Whole").tag(MemorizationMethod.wholeRange)
                    }
                    .pickerStyle(.segmented)
                } header: {
                    Text("Method")
                } footer: {
                    Text(methodHelp)
                }

                Section("Repeats") {
                    if memo.method != .wholeRange {
                        Stepper("Each ayah: \(memo.repeatsPerAyah) times", value: $memo.repeatsPerAyah, in: 1...20)
                    }
                    if memo.method != .chain {
                        Stepper(
                            memo.method == .wholeRange
                                ? "Whole passage: \(max(1, memo.rangeRepeats)) times"
                                : "Whole passage at the end: \(memo.rangeRepeats) times",
                            value: $memo.rangeRepeats,
                            in: (memo.method == .wholeRange ? 1 : 0)...10)
                    }
                }

                Section {
                    Picker("Pause to recite back", selection: $memo.recitationGap) {
                        Text("Off").tag(0.0)
                        Text("Same length").tag(1.0)
                        Text("1.5 times as long").tag(1.5)
                    }
                    Toggle("Spoken cues", isOn: $memo.spokenCues)
                } header: {
                    Text("Hands-free")
                } footer: {
                    Text("A pause gives you time to recite the ayah aloud after the reciter. Cues say which ayah is next, so you never need to look at a screen.")
                }

                if let estimate {
                    Section {
                        Label(estimate, systemImage: "clock")
                    }
                }
            }
            .navigationTitle(surah.transliteration)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Start") {
                        settings.memorization = memo
                        engine.memorize(range, purpose: purpose, settings: memo)
                        dismiss()
                    }
                    .bold()
                }
            }
            .task(id: EstimateKey(range: range, memo: memo)) {
                await updateEstimate()
            }
        }
    }

    private var methodHelp: String {
        switch memo.method {
        case .ayahByAyah: return "Each ayah on its own, then the passage joined together."
        case .chain: return "Ayah 1, ayah 2, then 1 and 2 together, ayah 3, then 1 to 3, and so on."
        case .wholeRange: return "The passage straight through, for review."
        }
    }

    private func updateEstimate() async {
        guard let audio = try? await repository.chapterAudio(surah: surah.id) else {
            estimate = nil
            return
        }
        let steps = RepeatPlanner.steps(for: range, settings: memo)
        let minutes = Double(RepeatPlanner.estimatedDurationMs(of: steps, timeline: audio.timeline)) / 60_000
        estimate = minutes < 1 ? "Under a minute" : "About \(Int(minutes.rounded())) minutes"
    }
}
