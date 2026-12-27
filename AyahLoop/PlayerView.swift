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
        case surahs, ayahs
        case tajwid(Selection)
        var id: String {
            switch self {
            case .surahs: return "surahs"
            case .ayahs: return "ayahs"
            case .tajwid(let verse): return verse.title
            }
        }
    }
    @ObservedObject var player: RecitationPlayer
    @ObservedObject var downloads: SurahDownloads
    @State private var sheet: Sheet?
    @Environment(\.dynamicTypeSize) private var dynamicType
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reducedMotion
    private var s: Selection { player.selection }
    private var isReady: Bool { downloads.ready.contains(s.surah) }
    /// The four surahs inside the app open on the cover. The others open on their text, which can be read before the download.
    private var reading: Bool { !s.words.isEmpty && (player.hasStarted || downloads.library.bundled(s.recording) == nil) }
    /// Beside a long ayah the controls stay in view and the text scrolls along with the recitation.
    private var pinned: Bool { reading && s.words.count > 12 && !dynamicType.isAccessibilitySize }
    private var accent: Color { scheme == .dark ? Color(red: 0.58, green: 0.86, blue: 0.75) : Color(red: 0.05, green: 0.34, blue: 0.29) }
    private var phase: String {
        guard isReady else { return "Not downloaded" }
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
            let current = player.readingPosition.wordIndex(in: s.words)
            ScrollViewReader { scroll in
                ScrollView {
                    VStack(spacing: 0) {
                        Color.clear.frame(height: 0).id("top")
                        if reading {
                            readerPage(width: width, tight: tight, current: current)
                        } else {
                            coverPage(width: width, height: proxy.size.height, tight: tight)
                        }
                        if !pinned { controls(tight) }
                    }
                    .frame(width: width)
                    .padding(.vertical, tight ? 10 : 16)
                    .frame(maxWidth: .infinity, minHeight: pinned ? 0 : proxy.size.height)
                    .animation(reducedMotion ? nil : .easeOut(duration: 0.16), value: reading)
                }
                .scrollBounceBehavior(.basedOnSize)
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    if pinned {
                        controls(true)
                            .frame(width: width)
                            .padding(.vertical, 10)
                            .frame(maxWidth: .infinity)
                            .background(.bar)
                    }
                }
                .onChange(of: current) { _, word in
                    guard pinned, let word else { return }
                    withAnimation(reducedMotion ? nil : .easeInOut(duration: 0.3)) {
                        scroll.scrollTo(AyahReader.anchor(word), anchor: .center)
                    }
                }
                .onChange(of: s) { _, _ in scroll.scrollTo("top", anchor: .top) }
            }
        }
        .onChange(of: downloads.ready) { _, _ in player.clearProblem() }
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
            case .surahs: SurahPicker(player: player, downloads: downloads).tint(accent)
            case .ayahs: AyahPicker(player: player).tint(accent)
            case .tajwid(let verse): TajwidGuide(verse: verse).tint(accent)
            }
        }
    }

    private func readerPage(width: CGFloat, tight: Bool, current: Int?) -> some View {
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
            AyahReader(selection: s, current: current, width: width, compact: tight, player: player) {
                sheet = .tajwid($0)
            }.equatable()
            Spacer(minLength: 16)
        }
        .transition(.opacity)
    }

    private func coverPage(width: CGFloat, height: CGFloat, tight: Bool) -> some View {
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
                    .frame(maxWidth: min(width, 352, max(170, height * (tight ? 0.40 : 0.44))))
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

    private func controls(_ tight: Bool) -> some View {
        VStack(spacing: tight ? 13 : 20) {
            progress
            transport
            modeControls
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
            Text(note)
                .font(.footnote)
                .foregroundStyle(Color.playerSecondary)
                .fixedSize(horizontal: false, vertical: true)
            if let problem {
                Text(problem).font(.footnote).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var note: String {
        switch downloads.state(s.surah) {
        case .ready: return s.mode == .practice ? "Recite during the pause, then listen again." : "Each ayah plays once, without a pause."
        case .absent, .failed: return "Download \(s.surah.info.name) once (\(SurahPicker.size(s.surah.megabytes))) to play it, also without internet."
        case .waiting: return "Waiting for another surah to finish downloading."
        case .loading(let part): return "Downloading \(s.surah.info.name): \(Int(part * 100))%. Keep Ayah Loop open."
        }
    }

    private var problem: String? {
        if case .failed(let message) = downloads.state(s.surah) { return message }
        return player.problem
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
            if s.surah.info.count <= 20 {
                HStack(spacing: 4) {
                    ForEach(1...s.surah.info.count, id: \.self) { number in
                        bar(number < s.ayah ? 1 : number == s.ayah ? player.progress : 0)
                    }
                }
            } else {
                bar((Double(s.ayah - 1) + player.progress) / Double(s.surah.info.count))
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Ayah \(s.ayah) of \(s.surah.info.count), \(phase)")
    }

    private func bar(_ part: Double) -> some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(accent.opacity(0.16))
                Capsule().fill(accent).frame(width: proxy.size.width * part)
            }
        }
        .frame(height: 5)
    }

    @ViewBuilder private var mainButton: some View {
        switch downloads.state(s.surah) {
        case .ready:
            Button { Task { await player.toggle() } } label: { disc(player.isPlaying ? "pause.fill" : "play.fill") }
                .accessibilityLabel(player.isPlaying ? "Pause" : "Play")
        case .absent, .failed:
            Button { downloads.download([s.surah]) } label: { disc("arrow.down") }
                .accessibilityLabel("Download \(s.surah.info.name)")
        case .waiting:
            stopButton(0)
        case .loading(let part):
            stopButton(part)
        }
    }

    private func disc(_ symbol: String) -> some View {
        Image(systemName: symbol)
            .font(.title2.weight(.semibold))
            .foregroundStyle(scheme == .dark ? Color.black : Color.white)
            .frame(width: 68, height: 68)
            .background(accent, in: Circle())
            .contentShape(Circle())
    }

    private func stopButton(_ part: Double) -> some View {
        Button { downloads.cancel(s.surah) } label: {
            ZStack {
                Circle().stroke(accent.opacity(0.2), lineWidth: 5)
                Circle().trim(from: 0, to: part).stroke(accent, style: StrokeStyle(lineWidth: 5, lineCap: .round)).rotationEffect(.degrees(-90))
                Image(systemName: "stop.fill").font(.title3)
            }
            .frame(width: 63, height: 63)
            .padding(2.5)
            .contentShape(Circle())
        }
        .accessibilityLabel("Stop downloading \(s.surah.info.name)")
        .accessibilityValue("\(Int(part * 100)) percent")
    }

    private var transport: some View {
        HStack {
            Button {
                Task { await player.select(s, play: true) }
            } label: {
                Image(systemName: "arrow.counterclockwise").frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .disabled(!isReady)
            .opacity(isReady ? 1 : 0.35)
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
            mainButton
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
            Button { sheet = .ayahs } label: {
                Image(systemName: "square.grid.3x3").frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .accessibilityLabel("Choose ayah")
        }
        .foregroundStyle(accent)
    }
}
