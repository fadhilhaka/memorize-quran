import SwiftUI

struct SurahPicker: View {
    @ObservedObject var player: RecitationPlayer
    @ObservedObject var downloads: SurahDownloads
    @State private var query = ""
    @State private var asksForAll = false
    @Environment(\.dismiss) private var dismiss
    private var left: [Surah] { Surah.allCases.filter { !downloads.ready.contains($0) } }

    var body: some View {
        let search = SurahSearch(query)
        NavigationStack {
            ScrollViewReader { scroll in
                List {
                    if let surah = search.surahs.first, let ayah = search.ayah {
                        Button { open(surah, ayah) } label: {
                            Label("Go to \(surah.info.name), ayah \(ayah)", systemImage: "arrow.right.circle.fill").font(.headline)
                        }
                    }
                    Section {
                        ForEach(search.surahs) { surah in row(surah) }
                    } footer: {
                        Text("Surahs play offline once they're on your iPhone. Swipe a surah to remove its recordings.")
                    }
                }
                .overlay {
                    if search.surahs.isEmpty { ContentUnavailableView.search(text: query) }
                }
                .onAppear { scroll.scrollTo(player.selection.surah.id, anchor: .center) }
            }
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Name, number or 2:255")
            .autocorrectionDisabled()
            .navigationTitle("Surahs")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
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
        return HStack(spacing: 12) {
            Button { open(surah) } label: {
                HStack(spacing: 12) {
                    Text("\(surah.rawValue)").font(.subheadline.monospacedDigit()).foregroundStyle(Color.playerSecondary)
                        .frame(minWidth: 30, alignment: .trailing)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(surah.info.name).font(.headline)
                        Text(detail(surah, state)).font(.subheadline).foregroundStyle(Color.playerSecondary)
                    }
                    Spacer(minLength: 8)
                    Text(surah.info.arabic).foregroundStyle(Color.playerSecondary)
                    if surah == player.selection.surah { Image(systemName: "checkmark").accessibilityLabel("Selected") }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            DownloadButton(surah: surah, downloads: downloads)
        }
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
        case .absent: return "\(ayahs) \u{00B7} \(Self.size(surah.megabytes))"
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
            EmptyView()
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
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let selection = player.selection
        NavigationStack {
            ScrollViewReader { scroll in
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 56), spacing: 10)], spacing: 10) {
                        ForEach(1...selection.surah.info.count, id: \.self) { number in
                            let isCurrent = number == selection.ayah
                            Button {
                                let choice = Selection(surah: selection.surah, ayah: number, mode: selection.mode)
                                Task { await player.select(choice, play: player.isPlaying) }
                                dismiss()
                            } label: {
                                Text("\(number)")
                                    .font(.body.monospacedDigit().weight(isCurrent ? .bold : .regular))
                                    .frame(maxWidth: .infinity, minHeight: 48)
                                    .background(Color.accentColor.opacity(isCurrent ? 0.28 : 0.10), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Ayah \(number)")
                            .accessibilityAddTraits(isCurrent ? .isSelected : [])
                        }
                    }
                    .padding()
                }
                .onAppear { scroll.scrollTo(selection.ayah, anchor: .center) }
            }
            .navigationTitle(selection.surah.info.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
