import SwiftUI
import QuranCore

struct RootView: View {
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var hifz: HifzStore
    @EnvironmentObject private var engine: PlaybackEngine
    @State private var showSession = false
    @State private var snoozed: Set<UUID> = []

    var body: some View {
        Group {
            if settings.onboardingDone {
                tabs
            } else {
                OnboardingView()
            }
        }
        .sheet(item: pendingBinding) { pending in
            CompletionSheet(pending: pending)
                .presentationDetents([.medium])
        }
    }

    private var tabs: some View {
        TabView {
            NavigationStack { TodayView() }
                .modifier(MiniPlayerInset(showSession: $showSession))
                .tabItem { Label("Today", systemImage: "sun.horizon") }
            NavigationStack { LibraryView() }
                .modifier(MiniPlayerInset(showSession: $showSession))
                .tabItem { Label("Quran", systemImage: "book.closed") }
            NavigationStack { SettingsView() }
                .tabItem { Label("Settings", systemImage: "gearshape") }
        }
        .sheet(isPresented: $showSession) {
            SessionView()
        }
    }

    /// Ratings wait until nothing is playing and the session screen is closed,
    /// so a rating never pops up mid-recitation (or while driving).
    private var pendingBinding: Binding<PendingCompletion?> {
        Binding(
            get: {
                guard settings.onboardingDone, !showSession, !engine.isActive else { return nil }
                return hifz.progress.pending.first { !snoozed.contains($0.id) }
            },
            set: { newValue in
                if newValue == nil, let current = hifz.progress.pending.first(where: { !snoozed.contains($0.id) }) {
                    snoozed.insert(current.id)
                }
            })
    }
}

/// Keeps the mini player above the tab bar on every tab that plays audio.
struct MiniPlayerInset: ViewModifier {
    @EnvironmentObject private var engine: PlaybackEngine
    @Binding var showSession: Bool

    func body(content: Content) -> some View {
        content.safeAreaInset(edge: .bottom) {
            if engine.session != nil {
                MiniPlayerView { showSession = true }
                    .padding(.horizontal, 12)
                    .padding(.bottom, 6)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
    }
}

/// Asks how a finished session went. Shown on the phone only, after driving.
struct CompletionSheet: View {
    let pending: PendingCompletion
    @EnvironmentObject private var hifz: HifzStore

    private var label: String {
        let name = SurahCatalog.surah(pending.range.surah)?.transliteration ?? ""
        return "\(name) \(pending.range.start)–\(pending.range.end)"
    }

    var body: some View {
        VStack(spacing: 20) {
            Text(pending.kind == .newLesson ? "New lesson finished" : "Review finished")
                .font(.headline)
                .foregroundStyle(.secondary)
            Text(label)
                .font(.title2.bold())
                .multilineTextAlignment(.center)

            if pending.kind == .newLesson {
                Text("Can you recite it from memory now?")
                Button {
                    hifz.confirmNewLesson(pending, memorized: true)
                } label: {
                    Label("Yes, add it to my review", systemImage: "checkmark.circle.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                Button("Not yet, I'll repeat it") {
                    hifz.confirmNewLesson(pending, memorized: false)
                }
            } else {
                Text("How well did you recite it?")
                HStack {
                    ForEach(ReviewRating.allCases, id: \.self) { rating in
                        Button {
                            hifz.rateReview(pending, rating: rating)
                        } label: {
                            VStack(spacing: 6) {
                                Image(systemName: rating.symbol)
                                    .font(.title2)
                                Text(rating.title)
                                    .font(.caption.bold())
                            }
                            .frame(maxWidth: .infinity, minHeight: 64)
                        }
                        .buttonStyle(.bordered)
                    }
                }
            }
        }
        .padding(24)
    }
}

extension ReviewRating {
    var title: String {
        switch self {
        case .again: return "Forgot"
        case .hard: return "Hard"
        case .good: return "Good"
        case .easy: return "Easy"
        }
    }

    /// A distinct shape for each rating, so the choice never depends on color.
    var symbol: String {
        switch self {
        case .again: return "arrow.uturn.backward.circle"
        case .hard: return "tortoise"
        case .good: return "checkmark.circle"
        case .easy: return "hare"
        }
    }
}
