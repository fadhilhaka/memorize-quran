import SwiftUI

struct SurahPicker: View {
    @ObservedObject var player: RecitationPlayer
    @ObservedObject var downloads: SurahDownloads
    @State private var query = ""
    @State private var asksForAll = false
    @ScaledMetric(relativeTo: .body) private var nameSize: CGFloat = 25
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme
    private var theme: Theme { Theme(scheme) }
    private var left: [Surah] { Surah.allCases.filter { !downloads.ready.contains($0) } }

    var body: some View {
        let search = SurahSearch(query)
        NavigationStack {
            ScrollViewReader { scroll in
                List {
                    if let surah = search.surahs.first, let ayah = search.ayah {
                        Button { open(surah, ayah) } label: {
                            Label("Go to \(surah.info.name), ayah \(ayah)", systemImage: "arrow.right").font(.title(17, relativeTo: .headline)).frame(minHeight: 44)
                        }
                        .listRowBackground(Color.clear)
                    }
                    Section {
                        ForEach(search.surahs) { surah in row(surah) }
                        // A row and not a footer, which the system would set on its own gray.
                        if !search.surahs.isEmpty {
                            Text("Surahs play offline once they're on your iPhone. Swipe a surah to remove its recordings.")
                                .font(.footnote).foregroundStyle(theme.soft.color).padding(.vertical, 8)
                                .listRowInsets(EdgeInsets(top: 5, leading: 22, bottom: 5, trailing: 22))
                                .listRowBackground(Color.clear)
                                .listRowSeparator(.hidden)
                        }
                    }
                    .listSectionSeparator(.hidden)
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .overlay {
                    if search.surahs.isEmpty { ContentUnavailableView.search(text: query) }
                }
                .onAppear { scroll.scrollTo(player.selection.surah.id, anchor: .center) }
            }
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Name, number or 2:255")
            .autocorrectionDisabled()
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) { Text("Surahs").font(.title(19, relativeTo: .headline)).foregroundStyle(theme.ink.color).accessibilityAddTraits(.isHeader) }
                ToolbarItem(placement: .topBarLeading) {
                    if !downloads.queue.isEmpty {
                        Button("Stop") { downloads.cancel() }.accessibilityLabel("Stop all downloads")
                    } else if !left.isEmpty {
                        Button("Download all") { asksForAll = true }
                    }
                }
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .confirmationDialog("Download \(left.count) surahs?", isPresented: $asksForAll, titleVisibility: .visible) {
                Button("Download \(Self.size(left.reduce(0) { $0 + $1.megabytes }))") { downloads.download(left) }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Use Wi-Fi, and keep Ayah Loop open until it finishes. If it stops, it carries on from the same place.")
            }
        }
    }

    static func size(_ megabytes: Int) -> String {
        megabytes < 1000 ? "about \(megabytes) MB" : String(format: "about %.1f GB", Double(megabytes) / 1000)
    }

    private func open(_ surah: Surah, _ ayah: Int = 1) {
        let choice = Selection(surah: surah, ayah: ayah, mode: player.selection.mode)
        let play = player.isPlaying && downloads.ready.contains(surah)
        Task { await player.select(choice, play: play) }
        dismiss()
    }

    private func row(_ surah: Surah) -> some View {
        let state = downloads.state(surah)
        let isCurrent = surah == player.selection.surah
        return HStack(spacing: 6) {
            Button { open(surah) } label: {
                HStack(spacing: 14) {
                    Text("\(surah.rawValue)").font(.system(size: surah.rawValue > 99 ? 11 : 12.5, weight: .medium)).monospacedDigit()
                        .frame(width: 36, height: 36)
                        .background { Star().stroke(theme.leaf.color, style: StrokeStyle(lineWidth: 1.1, lineJoin: .round)) }
                    VStack(alignment: .leading, spacing: 3) {
                        Text(surah.info.name).font(.title(17, relativeTo: .headline))
                        Text(detail(surah, state)).font(.footnote).foregroundStyle(theme.soft.color)
                    }
                    Spacer(minLength: 8)
                    InkText(words: surah.info.arabic.split(separator: " ").map { InkFont.quran.word(String($0)) }, size: nameSize, theme: theme, tone: theme.isDark ? theme.leaf : theme.lapis)
                        .accessibilityHidden(true)
                }
                .foregroundStyle(theme.ink.color)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(isCurrent ? .isSelected : [])
            DownloadButton(surah: surah, downloads: downloads)
        }
        .frame(minHeight: 50)
        .listRowInsets(EdgeInsets(top: 5, leading: 22, bottom: 5, trailing: 22))
        .listRowSeparatorTint(theme.ink.color.opacity(0.09))
        .listRowBackground(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(theme.leaf.color.opacity(isCurrent ? theme.isDark ? 0.16 : 0.2 : 0)).padding(.horizontal, 10).padding(.vertical, 2))
        .id(surah.id)
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            if state == .ready, surah != player.selection.surah || !player.isPlaying, !isBundled(surah) {
                Button("Remove", role: .destructive) { downloads.remove(surah) }
            }
        }
    }

    private func isBundled(_ surah: Surah) -> Bool {
        surah.recordings.allSatisfy { downloads.library.bundled($0) != nil }
    }

    private func detail(_ surah: Surah, _ state: SurahDownloads.State) -> String {
        let ayahs = "\(surah.info.count) ayahs"
        switch state {
        case .ready: return ayahs
        case .absent: return "\(ayahs) \u{00B7} \(surah.megabytes) MB"
        case .waiting: return "\(ayahs) \u{00B7} waiting"
        case .loading(let part): return "\(ayahs) \u{00B7} \(Int(part * 100))%"
        case .failed(let problem): return problem
        }
    }
}

/// Starts or stops the download of one surah. Shows nothing once the surah is on the phone.
struct DownloadButton: View {
    let surah: Surah
    @ObservedObject var downloads: SurahDownloads

    var body: some View {
        switch downloads.state(surah) {
        case .ready:
            Image(systemName: "checkmark").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary).frame(width: 44, height: 44).accessibilityLabel("On this iPhone")
        case .absent, .failed:
            Button { downloads.download([surah]) } label: {
                Image(systemName: "arrow.down.circle").font(.title3).frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Download \(surah.info.name)")
        case .waiting, .loading:
            Button { downloads.cancel(surah) } label: {
                Image(systemName: "stop.circle").font(.title3).frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Stop downloading \(surah.info.name)")
        }
    }
}

struct AyahPicker: View {
    @ObservedObject var player: RecitationPlayer
    let surah: Surah
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let selection = player.selection, theme = Theme(scheme), count = surah.info.count, isOwn = selection.surah == surah
        VStack(spacing: 0) {
            Text(surah.info.name).font(.title(19, relativeTo: .headline)).foregroundStyle(theme.ink.color)
                .padding(.top, 26).padding(.bottom, 10).accessibilityAddTraits(.isHeader)
            ScrollViewReader { scroll in
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 56), spacing: 10)], spacing: 10) {
                        ForEach(1...count, id: \.self) { number in
                            let isCurrent = isOwn && number == selection.ayah
                            Button {
                                let choice = Selection(surah: surah, ayah: number, mode: selection.mode)
                                Task { await player.select(choice, play: isOwn && player.isPlaying) }
                                dismiss()
                            } label: {
                                Text("\(number)")
                                    .font(.body.monospacedDigit().weight(isCurrent ? .semibold : .regular))
                                    .foregroundStyle(isCurrent ? theme.paper.color : theme.ink.color)
                                    .frame(maxWidth: .infinity, minHeight: 56)
                                    .background(theme.ink.color.opacity(isCurrent ? 1 : 0.055), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(Press())
                            .accessibilityLabel("Ayah \(number)")
                            .accessibilityAddTraits(isCurrent ? .isSelected : [])
                        }
                    }
                    .padding(.horizontal, 22)
                    .padding(.vertical, 8)
                }
                .onAppear { if isOwn { scroll.scrollTo(selection.ayah, anchor: .center) } }
            }
        }
        // A short surah needs only a low sheet.
        .presentationDetents(count <= 10 ? [.height(count <= 5 ? 190 : 256)] : [.medium, .large])
        .presentationDragIndicator(.visible)
    }
}

private struct Star: Shape {
    func path(in box: CGRect) -> Path { Ornament.eightPointStar(center: CGPoint(x: box.midX, y: box.midY), radius: min(box.width, box.height) / 2) }
}
