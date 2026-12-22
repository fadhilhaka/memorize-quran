import CarPlay
import Combine
import UIKit

@MainActor
final class CarPlaySceneDelegate: UIResponder, CPTemplateApplicationSceneDelegate, CPNowPlayingTemplateObserver {
    private let player = RecitationPlayer.shared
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
            .sink { [weak self] _ in self?.showProblem() }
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

    private func surahs(_ mode: Mode) -> CPListTemplate {
        let items = Surah.allCases.map { surah in
            row(surah.info.name, "\(surah.info.count) ayahs", "play.fill") { scene in
                if await scene.player.select(Selection(surah: surah, mode: mode), play: true) {
                    await scene.push(CPNowPlayingTemplate.shared)
                }
            }
        }
        return CPListTemplate(title: mode.rawValue, sections: [CPListSection(items: items)])
    }

    private func ayahSection() -> CPListSection {
        let selection = player.selection
        let items = (1...selection.surah.info.count).map { number in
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
        current.setDetailText("\(selection.mode.rawValue) \u{00B7} Ayah \(selection.ayah) of \(selection.surah.info.count)")
        current.isPlaying = player.isPlaying
        queue?.updateSections([ayahSection()])
    }

    private func showProblem() {
        guard let interface, interface.presentedTemplate == nil else { return }
        let action = CPAlertAction(title: "OK", style: .cancel) { [weak self] _ in
            self?.interface?.dismissTemplate(animated: true, completion: nil)
        }
        let alert = CPAlertTemplate(titleVariants: ["Audio unavailable"], actions: [action])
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
