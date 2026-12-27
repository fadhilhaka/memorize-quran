import CarPlay
import Combine
import UIKit

@MainActor
final class CarPlaySceneDelegate: UIResponder, CPTemplateApplicationSceneDelegate, CPNowPlayingTemplateObserver {
    private let player = RecitationPlayer.shared
    private let downloads = SurahDownloads.shared
    private var interface: CPInterfaceController?
    private weak var queue: CPListTemplate?
    private var tokens = Set<AnyCancellable>()
    private lazy var current = row("Play", "", "play.fill") { scene in
        if await scene.player.play() { await scene.push(CPNowPlayingTemplate.shared) }
    }

    func templateApplicationScene(_ templateApplicationScene: CPTemplateApplicationScene, didConnect interfaceController: CPInterfaceController) {
        interface = interfaceController
        let now = CPNowPlayingTemplate.shared
        now.isUpNextButtonEnabled = true
        now.upNextTitle = "Ayahs"
        now.add(self)
        if let image = UIImage(systemName: "arrow.counterclockwise") {
            image.accessibilityLabel = "Replay ayah"
            now.updateNowPlayingButtons([CPNowPlayingImageButton(image: image) { [weak self] _ in
                Task { @MainActor in
                    guard let self else { return }
                    await self.player.select(self.player.selection, play: true)
                }
            }])
        }
        let modes = Mode.allCases.map { mode in
            row(mode.rawValue, mode.detail, mode == .practice ? "book" : "ear", disclosure: true) { scene in
                await scene.push(scene.surahs(mode))
            }
        }
        refresh()
        let home = CPListTemplate(title: "Ayah Loop", sections: [CPListSection(items: [current] + modes)])
        interfaceController.setRootTemplate(home, animated: false) { _, error in
            if let error { NSLog("CarPlay: %@", error.localizedDescription) }
        }
        player.$selection.combineLatest(player.$isPlaying)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.refresh() }
            .store(in: &tokens)
        player.$problem.dropFirst().compactMap { $0 }
            .receive(on: DispatchQueue.main)
            .sink { [weak self] problem in self?.show(problem) }
            .store(in: &tokens)
        downloads.$ready.dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.refresh() }
            .store(in: &tokens)
    }

    func templateApplicationScene(_ templateApplicationScene: CPTemplateApplicationScene, didDisconnectInterfaceController interfaceController: CPInterfaceController) {
        CPNowPlayingTemplate.shared.remove(self)
        tokens.removeAll()
        interface = nil
        queue = nil
    }

    private func row(_ text: String, _ detail: String, _ symbol: String, disclosure: Bool = false,
                     action: @escaping @MainActor (CarPlaySceneDelegate) async -> Void) -> CPListItem {
        let item = CPListItem(text: text, detailText: detail, image: UIImage(systemName: symbol))
        if disclosure { item.accessoryType = .disclosureIndicator }
        item.handler = { [weak self] _, done in
            Task { @MainActor in
                defer { done() }
                if let self { await action(self) }
            }
        }
        return item
    }

    private func push(_ template: CPTemplate) async {
        guard let interface, interface.topTemplate !== template else { return }
        do {
            try await interface.pushTemplate(template, animated: true)
        } catch {
            NSLog("CarPlay: %@", error.localizedDescription)
        }
    }

    /// Only surahs that are on the phone, so that every row plays, also without a connection.
    private func surahs(_ mode: Mode) -> CPListTemplate {
        let ready = Surah.allCases.filter { downloads.ready.contains($0) }
        let groups = CarList.groups(count: ready.count, limit: CPListTemplate.maximumItemCount).map { Array(ready[$0]) }
        let items = groups.map { group in
            group.count == 1 ? row(for: group[0], mode) : row("\(group[0].info.name) to \(group[group.count - 1].info.name)", "\(group.count) surahs", "list.bullet", disclosure: true) { scene in
                let rows = group.map { scene.row(for: $0, mode) }
                await scene.push(CPListTemplate(title: mode.rawValue, sections: [CPListSection(items: rows)]))
            }
        }
        let header = ready.count < Surah.allCases.count ? "\(ready.count) of \(Surah.allCases.count) surahs are on your iPhone" : nil
        return CPListTemplate(title: mode.rawValue, sections: [CPListSection(items: items, header: header, sectionIndexTitle: nil)])
    }

    private func row(for surah: Surah, _ mode: Mode) -> CPListItem {
        row(surah.info.name, "\(surah.info.count) ayahs", "play.fill") { scene in
            if await scene.player.select(Selection(surah: surah, mode: mode), play: true) {
                await scene.push(CPNowPlayingTemplate.shared)
            }
        }
    }

    private func ayahSection() -> CPListSection {
        let selection = player.selection
        let ayahs = CarList.window(around: selection.ayah, count: selection.surah.info.count, limit: CPListTemplate.maximumItemCount)
        let items = ayahs.map { number in
            let isCurrent = number == selection.ayah
            let item = row("Ayah \(number)", selection.surah.info.name, isCurrent ? "checkmark" : "play.fill") { scene in
                var choice = scene.player.selection
                choice.ayah = number
                if await scene.player.select(choice, play: true),
                   let interface = scene.interface, interface.topTemplate === scene.queue {
                    do {
                        try await interface.popTemplate(animated: true)
                    } catch {
                        NSLog("CarPlay: %@", error.localizedDescription)
                    }
                }
            }
            item.isPlaying = isCurrent && player.isPlaying
            return item
        }
        return CPListSection(items: items)
    }

    private func refresh() {
        let selection = player.selection
        let name = selection.surah.info.name
        let label = player.isPlaying ? name : player.progress > 0 ? "Resume \(name)" : "Play \(name)"
        current.setText(label)
        current.setDetailText(downloads.ready.contains(selection.surah)
            ? "\(selection.mode.rawValue) \u{00B7} Ayah \(selection.ayah) of \(selection.surah.info.count)"
            : "Download it on your iPhone first")
        current.isPlaying = player.isPlaying
        queue?.updateSections([ayahSection()])
    }

    private func show(_ problem: String) {
        guard let interface, interface.presentedTemplate == nil else { return }
        let action = CPAlertAction(title: "OK", style: .cancel) { [weak self] _ in
            self?.interface?.dismissTemplate(animated: true, completion: nil)
        }
        let alert = CPAlertTemplate(titleVariants: [problem, "Audio unavailable"], actions: [action])
        interface.presentTemplate(alert, animated: true) { _, error in
            if let error { NSLog("CarPlay: %@", error.localizedDescription) }
        }
    }

    nonisolated func nowPlayingTemplateUpNextButtonTapped(_ nowPlayingTemplate: CPNowPlayingTemplate) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            let list = CPListTemplate(title: "Ayahs", sections: [self.ayahSection()])
            self.queue = list
            await self.push(list)
        }
    }
}
