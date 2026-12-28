import SwiftUI
import UIKit

struct PlayerView: View {
    private enum Sheet: String, Identifiable {
        case surahs, ayahs, reading
        var id: String { rawValue }
    }
    @ObservedObject var player: RecitationPlayer
    @ObservedObject var downloads: SurahDownloads
    @StateObject private var conductor: Conductor
    @State private var sheet: Sheet? = Sheet(rawValue: UserDefaults.standard.string(forKey: "sheet") ?? "")
    @State private var bars = CGSize(width: 54, height: 192)
    @AppStorage("showTajwid") private var showsTajwid = true
    @AppStorage("showHints") private var showsHints = true
    @AppStorage("hideOnMyTurn") private var hidesOnMyTurn = true
    @AppStorage("textSize") private var textSize = TextSize.medium
    @ScaledMetric(relativeTo: .title2) private var scale: CGFloat = 1
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reducedMotion

    init(player: RecitationPlayer, downloads: SurahDownloads) {
        self.player = player
        self.downloads = downloads
        _conductor = StateObject(wrappedValue: Conductor(player: player))
    }

    private var theme: Theme { Theme(scheme) }
    private var choice: Selection { player.selection }
    private var isReady: Bool { downloads.ready.contains(choice.surah) }
    private var options: Stage.Options {
        Stage.Options(hints: showsHints, tajwid: showsTajwid, hidesOnMyTurn: hidesOnMyTurn, scale: min(2, max(0.8, scale * textSize.scale)), calm: reducedMotion)
    }

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                theme.paper.color
                ReadingSurface(conductor: conductor)
                VStack(spacing: 0) {
                    header.measured { bars.width = $0 }
                    Spacer(minLength: 0)
                    controls.measured { bars.height = $0 }
                }
                .padding(.top, proxy.safeAreaInsets.top)
                .padding(.bottom, max(8, proxy.safeAreaInsets.bottom))
                .frame(maxWidth: 508)
                .dynamicTypeSize(...DynamicTypeSize.accessibility1)
            }
            .ignoresSafeArea()
            .onChange(of: Frame(size: proxy.size, insets: proxy.safeAreaInsets, bars: bars), initial: true) { _, frame in arrange(frame) }
        }
        .onChange(of: options, initial: true) { old, options in
            conductor.stage.options = options
            if old.scale != options.scale { conductor.refocus() }
            conductor.wake()
        }
        .onChange(of: scheme, initial: true) { _, scheme in
            conductor.stage.theme = Theme(scheme)
            conductor.wake()
        }
        .onChange(of: downloads.ready) { _, _ in player.clearProblem() }
        .tint(theme.you.color)
        .sheet(item: $sheet) { sheet in
            Group {
                switch sheet {
                case .surahs: SurahPicker(player: player, downloads: downloads)
                case .ayahs: AyahPicker(player: player, surah: conductor.visible)
                case .reading: ReadingOptions(player: player)
                }
            }
            .tint(theme.you.color)
            .presentationBackground(theme.sheet.color)
            .presentationCornerRadius(28)
        }
    }

    private struct Frame: Equatable { let size: CGSize, insets: EdgeInsets, bars: CGSize }

    /// Tells the stage how much room the bars leave.
    private func arrange(_ frame: Frame) {
        let stage = conductor.stage, insets = frame.insets
        stage.size = CGSize(width: frame.size.width + insets.leading + insets.trailing, height: frame.size.height + insets.top + insets.bottom)
        stage.top = insets.top + frame.bars.width + 8
        stage.bottom = max(8, insets.bottom) + frame.bars.height + 8
        conductor.advance(0)
        conductor.wake()
    }

    // MARK: Above

    private var header: some View {
        HStack(spacing: 0) {
            Button { sheet = .surahs } label: {
                Image(systemName: "line.3.horizontal").font(.system(size: 19, weight: .medium)).frame(width: 56, height: 52).contentShape(Rectangle())
            }
            .accessibilityLabel("Surahs")
            Spacer(minLength: 0)
            Button { sheet = .ayahs } label: {
                VStack(spacing: 6) {
                    Text(conductor.visible.info.name).font(.title(18, relativeTo: .headline)).lineLimit(1)
                        .id(conductor.visible).transition(.opacity.animation(.easeInOut(duration: 0.2)))
                    Beads(beat: conductor.beat, conductor: conductor, theme: theme).frame(width: 170, height: 8)
                }
                .padding(.horizontal, 10)
                .frame(minHeight: 52)
                .contentShape(Rectangle())
            }
            .animation(.default, value: conductor.visible)
            .accessibilityLabel(conductor.visible == choice.surah ? "\(choice.surah.info.name), ayah \(choice.ayah) of \(choice.surah.info.count)" : conductor.visible.info.name)
            .accessibilityHint("Choose an ayah")
            Spacer(minLength: 0)
            Button { sheet = .reading } label: {
                HStack(alignment: .firstTextBaseline, spacing: 1.5) {
                    Text("A").font(.title(21, relativeTo: .headline))
                    Text("a").font(.title(16, relativeTo: .headline))
                }
                .frame(width: 56, height: 52)
                .contentShape(Rectangle())
            }
            .accessibilityLabel("Reading options")
        }
        .foregroundStyle(theme.ink.color)
        .buttonStyle(Press())
        .padding(.horizontal, 8)
    }

    // MARK: Below

    private var controls: some View {
        VStack(spacing: 0) {
            caption.padding(.bottom, 13)
            transport.padding(.bottom, 12)
            ModeSwitch(mode: Binding(get: { choice.mode }, set: change), theme: theme)
        }
    }

    private func change(_ mode: Mode) {
        guard mode != choice.mode else { return }
        var choice = choice
        choice.mode = mode
        Task { await player.select(choice, play: player.isPlaying) }
    }

    private struct Caption: Equatable { let title: String, note: String; var isProblem = false }

    private var words: Caption {
        let name = choice.surah.info.name, count = "Ayah \(choice.ayah) of \(choice.surah.info.count)", practice = choice.mode == .practice
        switch downloads.state(choice.surah) {
        case .absent: return Caption(title: "Read \(name)", note: "Download it once to hear it too, \(SurahPicker.size(choice.surah.megabytes)).")
        case .waiting: return Caption(title: "Waiting", note: "Another surah is downloading.")
        case .loading: return Caption(title: "Downloading \(name)", note: "Keep Ayah Loop open.")
        case .failed(let problem): return Caption(title: "\(name) isn't here yet", note: problem, isProblem: true)
        case .ready: break
        }
        if let problem = player.problem { return Caption(title: "The recitation stopped", note: problem, isProblem: true) }
        if player.isComplete {
            return Caption(title: "You finished \(name)", note: player.next.map { "Again, or on to \($0.surah.info.name)?" } ?? "That was the last surah.")
        }
        if !player.isPlaying, player.progress == 0 {
            if conductor.visible != choice.surah { return Caption(title: "\(name), ayah \(choice.ayah)", note: "Play starts from here.") }
            return practice ? Caption(title: "Practice from ayah \(choice.ayah)", note: "Hear it, recite it, hear it again.")
                : Caption(title: "Listen from ayah \(choice.ayah)", note: "Each ayah once, one after the other.")
        }
        if player.isResting { return Caption(title: "Take your time", note: "Tap when you want to hear it again.") }
        guard player.isPlaying else { return Caption(title: "Paused", note: count) }
        guard practice else { return Caption(title: count, note: "Tap a word to hear it from there.") }
        let round = player.rounds == 1 ? "" : "Round \(player.round)\(player.rounds == 0 ? "" : " of \(player.rounds)"). "
        switch conductor.phase {
        case .listen: return Caption(title: "Hear it", note: round + "Your turn comes next.")
        case .recall: return Caption(title: "Your turn", note: hidesOnMyTurn ? "Hold to peek. Tap when you are done." : "Recite it aloud. Tap when you are done.")
        case .repeatAyah: return Caption(title: "Hear it again", note: round + "Check yourself word by word.")
        }
    }

    private var caption: some View {
        let words = words
        return ZStack {
            VStack(spacing: 4) {
                Text(words.title).font(.title(20)).foregroundStyle(theme.ink.color)
                Text(words.note).font(.footnote).foregroundStyle(words.isProblem ? theme.red.color : theme.soft.color)
            }
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 28)
            .id(words.title)
            .transition(reducedMotion ? .opacity : .asymmetric(insertion: .opacity.combined(with: .offset(y: 6)).animation(.easeOut(duration: 0.24).delay(0.1)),
                                                               removal: .opacity.combined(with: .offset(y: -6)).animation(.easeIn(duration: 0.14))))
        }
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .bottom)
        .animation(.default, value: words.title)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.updatesFrequently)
    }

    private var transport: some View {
        HStack(spacing: 0) {
            side("arrow.counterclockwise", "Replay ayah", isOn: isReady && player.hasStarted) { await player.select(choice, play: true) }
            side("backward.end.fill", "Previous ayah", isOn: choice.moved(by: -1) != nil) { await player.move(-1) }
            ZStack {
                Ring(beat: conductor.beat, conductor: conductor, theme: theme, isPractice: choice.mode == .practice, download: download)
                mainButton
            }
            .frame(width: 98, height: 84)
            side("forward.end.fill", player.isComplete ? "Next surah" : "Next ayah", isOn: player.next != nil) { await player.move(1) }
            if player.hasStarted { side("book", "Back to the page") { player.close() } }
            else { side("square.grid.2x2", "Choose ayah") { sheet = .ayahs } }
        }
        .buttonStyle(Press())
    }

    private var download: Double? {
        switch downloads.state(choice.surah) {
        case .loading(let part): return part
        case .waiting: return 0
        default: return nil
        }
    }

    private func side(_ symbol: String, _ label: String, isOn: Bool = true, action: @escaping @MainActor () async -> Void) -> some View {
        Button { Task { await action() } } label: {
            Image(systemName: symbol).font(.system(size: 20, weight: .medium)).contentTransition(.symbolEffect(.replace))
                .frame(width: 62, height: 56).contentShape(Rectangle())
        }
        .foregroundStyle(theme.ink.color.opacity(isOn ? 0.92 : 0.25))
        .disabled(!isOn)
        .accessibilityLabel(label)
    }

    @ViewBuilder private var mainButton: some View {
        let surah = choice.surah
        switch downloads.state(surah) {
        case .ready:
            disc(player.isPlaying ? "pause.fill" : "play.fill", player.isPlaying ? "Pause" : "Play") { Task { await player.toggle() } }
        case .absent, .failed:
            disc("arrow.down", "Download \(surah.info.name)") { downloads.download([surah]) }
        case .waiting:
            disc("stop.fill", "Stop downloading \(surah.info.name)") { downloads.cancel(surah) }
        case .loading(let part):
            disc("stop.fill", "Stop downloading \(surah.info.name)") { downloads.cancel(surah) }.accessibilityValue("\(Int(part * 100)) percent")
        }
    }

    private func disc(_ symbol: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 23, weight: .semibold)).contentTransition(.symbolEffect(.replace.downUp.byLayer, options: .speed(1.8)))
                .foregroundStyle(theme.paper.color)
                .offset(x: symbol == "play.fill" ? 1.5 : 0)
                .frame(width: 60, height: 60)
                .background(theme.ink.color, in: Circle())
                .contentShape(Circle().inset(by: -12))
        }
        .accessibilityLabel(label)
    }
}

/// Buttons answer the finger at once: they give a little and grow lighter.
struct Press: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.92 : 1)
            .opacity(configuration.isPressed ? 0.6 : 1)
            .animation(.easeOut(duration: configuration.isPressed ? 0.08 : 0.25), value: configuration.isPressed)
    }
}

private extension View {
    func measured(_ body: @escaping (CGFloat) -> Void) -> some View {
        background(GeometryReader { proxy in Color.clear.onChange(of: proxy.size.height, initial: true) { _, height in body(height) } })
    }
}

/// Where you are in the surah: a bead for each ayah, or one bead on a thread when there are many.
private struct Beads: View {
    @ObservedObject var beat: Beat
    @ObservedObject var conductor: Conductor
    let theme: Theme

    var body: some View {
        Canvas { context, size in
            let now = conductor.moment, count = conductor.visible.info.count, y = size.height / 2
            let part = !now.hasStarted ? 0 : conductor.player.selection.mode == .practice ? now.parts.reduce(0, +) / 3 : now.parts[0]
            let here = conductor.visible == now.surah ? now.ayah - 1 : -1
            func bead(_ x: CGFloat, _ r: CGFloat, _ tone: Tone) {
                context.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r)), with: .color(tone.color))
            }
            guard count <= 20 else {
                let line = CGRect(x: size.width / 2 - 48, y: y - 0.75, width: 96, height: 1.5)
                context.fill(Path(roundedRect: line, cornerRadius: 0.75), with: .color(theme.dots.color))
                guard here >= 0 else { return }
                let x = line.minX + 96 * clamp((Double(here) + part) / Double(count))
                bead(x, 5, theme.paper)
                return bead(x, 3.2, theme.gold)
            }
            let gap = min(11, 150 / CGFloat(count)), left = size.width / 2 - CGFloat(count - 1) * gap / 2
            for i in 0..<count {
                let x = left + CGFloat(i) * gap
                guard i == here else { bead(x, 2.1, i < here || now.isComplete ? theme.leaf : theme.dots); continue }
                bead(x, 3.2, now.isComplete ? theme.leaf : theme.gold)
                guard !now.isComplete, part < 1 else { continue }
                bead(x, 2.1, theme.paper)
                var c = context
                c.clip(to: Path(ellipseIn: CGRect(x: x - 2.1, y: y - 2.1, width: 4.2, height: 4.2)))
                c.fill(Path(CGRect(x: x - 2.1, y: y + 2.1 - 4.2 * part, width: 4.2, height: 4.2 * part)), with: .color(theme.leaf.color))
            }
        }
    }
}

/// The loop: three arcs for hearing, reciting and hearing again. Gold is the reciter's, blue is yours.
private struct Ring: View {
    @ObservedObject var beat: Beat
    let conductor: Conductor
    let theme: Theme
    let isPractice: Bool
    let download: Double?

    var body: some View {
        ZStack {
            arcs(3).opacity(isPractice && download == nil ? 1 : 0)
            arcs(1).opacity(isPractice && download == nil ? 0 : 1)
        }
        .animation(.easeInOut(duration: 0.25), value: isPractice)
        .accessibilityHidden(true)
    }

    private func arcs(_ count: Int) -> some View {
        Canvas { context, size in
            let now = conductor.moment, center = CGPoint(x: size.width / 2, y: size.height / 2)
            for i in 0..<count {
                let gap = count > 1 ? 0.13 : 0, from = Double(i) * 2 * .pi / Double(count) + gap, to = Double(i + 1) * 2 * .pi / Double(count) - gap
                let tone = i == 1 ? theme.you : theme.leaf, part = download ?? (now.hasStarted ? now.parts[i] : 0)
                func arc(_ end: Double, _ color: Color) {
                    let path = Path { $0.addArc(center: center, radius: 39.5, startAngle: .radians(from - .pi / 2), endAngle: .radians(end - .pi / 2), clockwise: false) }
                    context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: 3.4, lineCap: .round))
                }
                arc(to, theme.ink(tone, i == 1 ? 0.34 : 0.45))
                if part > 0 { arc(mix(from, to, part), tone.color) }
            }
        }
    }
}

private struct ModeSwitch: View {
    @Binding var mode: Mode
    let theme: Theme
    @Namespace private var space

    var body: some View {
        HStack(spacing: 0) {
            ForEach(Mode.allCases, id: \.self) { item in
                Button { mode = item } label: {
                    Text(item.rawValue).font(.footnote.weight(.semibold)).lineLimit(1)
                        .foregroundStyle(item == mode ? theme.ink.color : theme.soft.color)
                        .padding(.horizontal, 20)
                        .frame(minWidth: 95, minHeight: 28)
                        .background { if item == mode { thumb } }
                        .contentShape(Rectangle().inset(by: -8))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(theme.isDark ? theme.sheet.color : Tone(0x8A6D3B).color.opacity(0.13), in: Capsule())
        .animation(.spring(duration: 0.3, bounce: 0.12), value: mode)
        .accessibilityRepresentation {
            Picker("Playback mode", selection: $mode) { ForEach(Mode.allCases, id: \.self) { Text($0.rawValue) } }
        }
    }

    private var thumb: some View {
        Capsule().fill(theme.isDark ? Tone(0x33405A).color : theme.sheet.color)
            .shadow(color: Tone(0x281905).color.opacity(theme.isDark ? 0 : 0.18), radius: 2.5, y: 1)
            .matchedGeometryEffect(id: "thumb", in: space)
    }
}
