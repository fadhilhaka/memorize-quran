import SwiftUI
import QuranCore

/// Three short pages, then straight to Today (Moonlitt's quick onboarding).
struct OnboardingView: View {
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var hifz: HifzStore
    @State private var page = 0
    @CurrentSkyTheme private var theme

    var body: some View {
        ZStack {
            SkyBackground()
            TabView(selection: $page) {
                welcome.tag(0)
                planPage.tag(1)
                car.tag(2)
            }
            .tabViewStyle(.page(indexDisplayMode: .always))
        }
        .foregroundStyle(theme.text)
        .environment(\.colorScheme, theme.colorScheme)
    }

    private var welcome: some View {
        infoPage(
            symbol: "moon.stars",
            title: "Memorize the Quran, a few ayahs a day",
            lines: [
                ("ear", "Listen to a reciter, ayah by ayah."),
                ("repeat", "Repeat each ayah until it stays."),
                ("calendar", "Review on a schedule so it never fades."),
            ],
            button: "Next") { page = 1 }
    }

    private var planPage: some View {
        VStack(alignment: .leading, spacing: 24) {
            Spacer()
            Text("Where do you want to start?")
                .font(.largeTitle.bold())
            Picker("Path", selection: Binding(get: { hifz.progress.path }, set: { hifz.setPath($0) })) {
                Text("Juz 'Amma first").tag(MemorizationPath.fromEnd)
                Text("From Al-Fatihah").tag(MemorizationPath.fromStart)
            }
            .pickerStyle(.segmented)
            Stepper(
                "New ayahs a day: \(hifz.progress.dailyNewAyahs)",
                value: Binding(get: { hifz.progress.dailyNewAyahs }, set: { hifz.setDailyNewAyahs($0) }),
                in: 1...20)
                .padding()
                .glassSurface(RoundedRectangle(cornerRadius: 16, style: .continuous))
            Text("You can change both later in Settings.")
                .font(.footnote)
                .opacity(0.8)
            Spacer()
            primaryButton("Next") { page = 2 }
        }
        .padding(28)
    }

    private var car: some View {
        infoPage(
            symbol: "car",
            title: "Set up on your phone. Listen in the car.",
            lines: [
                ("iphone", "Choose ayahs and repeats here before you drive."),
                ("speaker.wave.2", "In CarPlay, spoken cues tell you which ayah is next."),
                ("hand.raised", "Ratings wait on your phone until you've stopped."),
            ],
            button: "Begin") { settings.onboardingDone = true }
    }

    private func infoPage(symbol: String, title: String, lines: [(String, String)], button: String, action: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: 22) {
            Spacer()
            Image(systemName: symbol)
                .font(.system(size: 56, weight: .light))
                .accessibilityHidden(true)
            Text(title)
                .font(.largeTitle.bold())
            ForEach(lines.indices, id: \.self) { i in
                Label(lines[i].1, systemImage: lines[i].0)
                    .font(.title3)
            }
            Spacer()
            primaryButton(button, action: action)
        }
        .padding(28)
    }

    private func primaryButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.headline)
                .frame(maxWidth: .infinity, minHeight: 52)
        }
        .glassSurface(Capsule())
        .padding(.bottom, 36)
    }
}
