import SwiftUI
import UIKit

enum CoverArt {
    static let image: UIImage? = Bundle.main.url(forResource: "Cover", withExtension: "png")
        .flatMap { UIImage(contentsOfFile: $0.path) }
}

extension Color {
    static let playerSecondary = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.74, green: 0.81, blue: 0.78, alpha: 1)
            : UIColor(red: 0.30, green: 0.38, blue: 0.35, alpha: 1)
    })
}

struct PlayerView: View {
    private enum Sheet: Identifiable {
        case surahs
        case tajwid(Selection)
        var id: String {
            switch self {
            case .surahs: return "surahs"
            case .tajwid(let verse): return verse.title
            }
        }
    }
    @ObservedObject var player: RecitationPlayer
    @State private var sheet: Sheet?
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reducedMotion
    private var s: Selection { player.selection }
    private var reading: Bool { player.hasStarted && !s.words.isEmpty }
    private var accent: Color { scheme == .dark ? Color(red: 0.58, green: 0.86, blue: 0.75) : Color(red: 0.05, green: 0.34, blue: 0.29) }
    private var phase: String {
        guard player.isPlaying else { return player.progress > 0 ? "Paused" : "Ready" }
        switch player.readingPosition.phase {
        case .listen: return "Listening"
        case .recall: return "Your turn"
        case .repeatAyah: return "Listen again"
        }
    }
    private var modeBinding: Binding<Mode> {
        Binding(get: { s.mode }, set: { mode in
            var choice = s
            choice.mode = mode
            Task { await player.select(choice, play: player.isPlaying) }
        })
    }

    var body: some View {
        GeometryReader { proxy in
            let gutter: CGFloat = proxy.size.width < 380 ? 17 : 22
            let width = min(460, max(1, proxy.size.width - 2 * gutter))
            let tight = proxy.size.height < 690
            ScrollView {
                VStack(spacing: 0) {
                    if reading {
                        Group {
                            HStack(spacing: 10) {
                                if let cover = CoverArt.image {
                                    Image(uiImage: cover).resizable().scaledToFill()
                                        .frame(width: 46, height: 46)
                                        .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                                        .accessibilityHidden(true)
                                }
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(s.surah.info.name).font(.system(.title2, design: .serif, weight: .semibold))
                                    Text(Selection.reciter).font(.footnote).foregroundStyle(Color.playerSecondary)
                                }
                                Spacer(minLength: 0)
                                surahButton
                            }
                            Spacer(minLength: 12)
                            AyahReader(selection: s, current: player.readingPosition.wordIndex(in: s.words), width: width, compact: tight, player: player) {
                                sheet = .tajwid($0)
                            }.equatable()
                            Spacer(minLength: 16)
                        }
                        .transition(.opacity)
                    } else {
                        Group {
                            HStack {
                                Text("Ayah Loop").font(.system(.title, design: .serif, weight: .bold))
                                Spacer()
                                surahButton
                            }
                            Spacer(minLength: 12)
                            if let cover = CoverArt.image {
                                Image(uiImage: cover)
                                    .resizable()
                                    .scaledToFit()
                                    .frame(maxWidth: min(width, 352, max(170, proxy.size.height * (tight ? 0.40 : 0.44))))
                                    .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                                    .shadow(color: .black.opacity(0.16), radius: 14, y: 9)
                                    .accessibilityHidden(true)
                            }
                            Spacer(minLength: 16)
                            identity
                            Spacer(minLength: 18)
                        }
                        .transition(.opacity)
                    }
                    VStack(spacing: tight ? 13 : 20) {
                        progress
                        transport
                        modeControls
                    }
                }
                .frame(width: width)
                .padding(.vertical, tight ? 10 : 16)
                .frame(maxWidth: .infinity, minHeight: proxy.size.height)
                .animation(reducedMotion ? nil : .easeOut(duration: 0.16), value: reading)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .background(
            LinearGradient(
                colors: scheme == .dark
                    ? [Color(red: 0.07, green: 0.15, blue: 0.14), Color(red: 0.04, green: 0.10, blue: 0.09)]
                    : [Color(red: 0.98, green: 0.98, blue: 0.95), Color(red: 0.91, green: 0.94, blue: 0.90)],
                startPoint: .topLeading, endPoint: .bottomTrailing
            ).ignoresSafeArea()
        )
        .tint(accent)
        .sheet(item: $sheet) { item in
            switch item {
            case .surahs: surahSheet
            case .tajwid(let verse): TajwidGuide(verse: verse).tint(accent)
            }
        }
    }

    private var surahButton: some View {
        Button { sheet = .surahs } label: {
            Label("Surahs", systemImage: "list.bullet")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(accent)
                .padding(.horizontal, 15)
                .frame(minHeight: 44)
                .background(accent.opacity(0.12), in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private var modeControls: some View {
        VStack(alignment: .leading, spacing: 9) {
            Picker("Playback mode", selection: modeBinding) {
                ForEach(Mode.allCases, id: \.self) { mode in
                    Text(mode.rawValue).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            Text(s.mode == .practice ? "Recite during the pause, then listen again." : "Each ayah plays once, without a pause.")
                .font(.footnote)
                .foregroundStyle(Color.playerSecondary)
                .fixedSize(horizontal: false, vertical: true)
            if let problem = player.problem {
                Text(problem).font(.footnote).foregroundStyle(.red)
            }
        }
    }

    private var identity: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(s.surah.info.name)
                    .font(.system(.title2, design: .serif, weight: .semibold))
                Spacer(minLength: 12)
                Text(s.surah.info.arabic)
                    .font(.title2)
                    .foregroundStyle(accent)
                    .accessibilityLabel(s.surah.info.name)
            }
            Text(Selection.reciter)
                .font(.subheadline)
                .foregroundStyle(Color.playerSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var progress: some View {
        VStack(spacing: 9) {
            HStack {
                Text("Ayah \(s.ayah) of \(s.surah.info.count)")
                Spacer()
                Text(phase).foregroundStyle(accent)
            }
            .font(.subheadline.weight(.medium))
            HStack(spacing: 4) {
                ForEach(1...s.surah.info.count, id: \.self) { number in
                    GeometryReader { proxy in
                        ZStack(alignment: .leading) {
                            Capsule().fill(accent.opacity(0.16))
                            Capsule().fill(accent)
                                .frame(width: proxy.size.width * (number < s.ayah ? 1 : number == s.ayah ? player.progress : 0))
                        }
                    }
                    .frame(height: 5)
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Ayah \(s.ayah) of \(s.surah.info.count), \(phase)")
    }

    private var transport: some View {
        HStack {
            Button {
                Task { await player.select(s, play: true) }
            } label: {
                Image(systemName: "arrow.counterclockwise").frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .accessibilityLabel("Replay ayah")
            Spacer(minLength: 0)
            Button {
                Task { await player.move(-1) }
            } label: {
                Image(systemName: "backward.end.fill").font(.title3).frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .disabled(s.moved(by: -1) == nil)
            .opacity(s.moved(by: -1) == nil ? 0.35 : 1)
            .accessibilityLabel("Previous ayah")
            Spacer(minLength: 0)
            Button {
                Task { await player.toggle() }
            } label: {
                Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(scheme == .dark ? Color.black : Color.white)
                    .frame(width: 68, height: 68)
                    .background(accent, in: Circle())
                    .contentShape(Circle())
            }
            .accessibilityLabel(player.isPlaying ? "Pause" : "Play")
            Spacer(minLength: 0)
            Button {
                Task { await player.move(1) }
            } label: {
                Image(systemName: "forward.end.fill").font(.title3).frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .disabled(s.moved(by: 1) == nil)
            .opacity(s.moved(by: 1) == nil ? 0.35 : 1)
            .accessibilityLabel("Next ayah")
            Spacer(minLength: 0)
            Menu {
                ForEach(1...s.surah.info.count, id: \.self) { number in
                    Button {
                        let choice = Selection(surah: s.surah, ayah: number, mode: s.mode)
                        Task { await player.select(choice, play: player.isPlaying) }
                    } label: {
                        if number == s.ayah {
                            Label("Ayah \(number)", systemImage: "checkmark")
                        } else {
                            Text("Ayah \(number)")
                        }
                    }
                }
            } label: {
                Image(systemName: "list.bullet").frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .accessibilityLabel("Choose ayah")
        }
        .foregroundStyle(accent)
    }

    private var surahSheet: some View {
        NavigationStack {
            List(Surah.allCases) { surah in
                Button {
                    let choice = Selection(surah: surah, mode: s.mode)
                    Task { await player.select(choice, play: player.isPlaying) }
                    sheet = nil
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(surah.info.name).font(.headline)
                            Text("\(surah.info.count) ayahs").font(.subheadline).foregroundStyle(Color.playerSecondary)
                        }
                        Spacer()
                        Text(surah.info.arabic).foregroundStyle(Color.playerSecondary)
                        if surah == s.surah { Image(systemName: "checkmark") }
                    }
                }
            }
            .navigationTitle("Surahs")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { sheet = nil }
                }
            }
        }
        .tint(accent)
        .presentationDetents([.medium, .large])
    }
}
