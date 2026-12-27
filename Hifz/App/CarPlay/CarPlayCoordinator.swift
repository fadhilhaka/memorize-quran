import CarPlay
import Combine
import QuranCore
import UIKit

/// Builds the car screens from Apple's audio templates: a tab bar with Today,
/// Surahs and Reciters, and the shared now-playing screen. Ayah text never
/// appears here; Apple bars lyrics-style text in CarPlay.
@MainActor
final class CarPlayCoordinator {
    private let ic: CPInterfaceController
    private let services: AppServices
    private var cancellables = Set<AnyCancellable>()

    private let todayTemplate = CPListTemplate(title: "Today", sections: [])
    private let surahsTemplate = CPListTemplate(title: "Surahs", sections: [])
    private let recitersTemplate = CPListTemplate(title: "Reciters", sections: [])

    init(interfaceController: CPInterfaceController, services: AppServices) {
        self.ic = interfaceController
        self.services = services
    }

    private var maxItems: Int { max(1, CPListTemplate.maximumItemCount) }

    func start() {
        todayTemplate.tabImage = UIImage(systemName: "sun.horizon")
        surahsTemplate.tabImage = UIImage(systemName: "book.closed")
        recitersTemplate.tabImage = UIImage(systemName: "person.wave.2")
        todayTemplate.emptyViewTitleVariants = ["Nothing due today"]
        todayTemplate.emptyViewSubtitleVariants = ["Pick a surah to listen"]

        configureNowPlaying()
        reloadToday()
        reloadSurahs()
        reloadReciters()

        let tabs = CPTabBarTemplate(templates: [todayTemplate, surahsTemplate, recitersTemplate])
        ic.setRootTemplate(tabs, animated: false, completion: nil)

        // @Published fires before the value changes, so read it on the next main-queue turn.
        services.hifz.$progress
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.reloadToday() }
            .store(in: &cancellables)
        services.repository.$reciters
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.reloadReciters() }
            .store(in: &cancellables)
        services.settings.$reciterID
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.reloadReciters() }
            .store(in: &cancellables)

        Task { await services.repository.loadReciters() }
    }

    // MARK: Today

    private func reloadToday() {
        let plan = services.hifz.todayPlan()
        var budget = maxItems
        var sections: [CPListSection] = []

        if let lesson = plan.newLesson, budget > 0 {
            let item = CPListItem(text: "New: \(Self.label(lesson))", detailText: "\(lesson.count) ayahs, with repeats")
            item.setImage(UIImage(systemName: "sparkles"))
            item.handler = { [weak self] _, completion in
                MainActor.assumeIsolated {
                    self?.services.startNewLesson(lesson)
                    self?.showNowPlaying()
                }
                completion()
            }
            sections.append(CPListSection(items: [item], header: "New lesson", sectionIndexTitle: nil))
            budget -= 1
        }

        for (title, passages) in [("Recent review", plan.recentReview), ("Older review", plan.oldReview)] {
            let items = passages.prefix(max(0, budget)).map { passage -> CPListItem in
                let item = CPListItem(text: Self.label(passage.range), detailText: "\(passage.range.count) ayahs, once through")
                item.setImage(UIImage(systemName: "arrow.triangle.2.circlepath"))
                item.handler = { [weak self] _, completion in
                    MainActor.assumeIsolated {
                        self?.services.startReview(passage)
                        self?.showNowPlaying()
                    }
                    completion()
                }
                return item
            }
            budget -= items.count
            if !items.isEmpty {
                sections.append(CPListSection(items: Array(items), header: title, sectionIndexTitle: nil))
            }
        }
        todayTemplate.updateSections(sections)
    }

    // MARK: Surahs

    private func reloadSurahs() {
        let groups = CarPlayLayout.buckets(count: 114, maxItems: maxItems)
        let items: [CPListItem]
        if groups.allSatisfy({ $0.count == 1 }) {
            items = (1...114).compactMap { SurahCatalog.surah($0) }.map(surahItem)
        } else {
            items = groups.map { group in
                let first = SurahCatalog.surah(group.lowerBound)?.transliteration ?? ""
                let last = SurahCatalog.surah(group.upperBound)?.transliteration ?? ""
                let item = CPListItem(text: "Surah \(group.lowerBound)–\(group.upperBound)", detailText: "\(first) to \(last)")
                item.accessoryType = .disclosureIndicator
                item.handler = { [weak self] _, completion in
                    MainActor.assumeIsolated { self?.pushSurahGroup(group) }
                    completion()
                }
                return item
            }
        }
        surahsTemplate.updateSections([CPListSection(items: items)])
    }

    private func pushSurahGroup(_ group: ClosedRange<Int>) {
        let items = group.compactMap { SurahCatalog.surah($0) }.map(surahItem)
        let template = CPListTemplate(title: "Surah \(group.lowerBound)–\(group.upperBound)", sections: [CPListSection(items: items)])
        ic.pushTemplate(template, animated: true, completion: nil)
    }

    private func surahItem(_ surah: Surah) -> CPListItem {
        let juz = SurahCatalog.juz(of: VerseKey(surah: surah.id, ayah: 1))
        let item = CPListItem(
            text: "\(surah.id). \(surah.transliteration)",
            detailText: "\(surah.arabicName) · \(surah.ayahCount) ayahs · Juz \(juz)")
        item.handler = { [weak self] _, completion in
            MainActor.assumeIsolated {
                self?.services.engine.listen(surah: surah.id)
                self?.showNowPlaying()
            }
            completion()
        }
        return item
    }

    // MARK: Reciters

    private func reloadReciters() {
        let reciters = services.repository.reciters
        let selected = services.settings.reciterID
        var items: [CPListItem] = []
        if reciters.isEmpty {
            items = [CPListItem(text: services.settings.reciterName, detailText: "Selected")]
        } else {
            let shown = Array(reciters.prefix(maxItems))
            items = shown.map { reciter in
                let item = CPListItem(text: reciter.name, detailText: reciter.id == selected ? "Selected" : nil)
                item.handler = { [weak self] _, completion in
                    MainActor.assumeIsolated { self?.choose(reciter) }
                    completion()
                }
                return item
            }
        }
        recitersTemplate.updateSections([CPListSection(items: items)])
    }

    private func choose(_ reciter: Reciter) {
        services.settings.reciterID = reciter.id
        services.settings.reciterName = reciter.name
        services.repository.clearMemory()
    }

    // MARK: Now playing

    private func configureNowPlaying() {
        let np = CPNowPlayingTemplate.shared
        np.isUpNextButtonEnabled = false
        np.isAlbumArtistButtonEnabled = false

        let rate = CPNowPlayingPlaybackRateButton { [weak self] _ in
            MainActor.assumeIsolated { self?.services.engine.cycleRate() }
        }
        var buttons: [CPNowPlayingButton] = [rate]
        if let image = UIImage(systemName: "arrow.counterclockwise") {
            let again = CPNowPlayingImageButton(image: image) { [weak self] _ in
                MainActor.assumeIsolated { self?.services.engine.replayCurrent() }
            }
            buttons.append(again)
        }
        np.updateNowPlayingButtons(buttons)
    }

    private func showNowPlaying() {
        guard ic.topTemplate !== CPNowPlayingTemplate.shared else { return }
        ic.pushTemplate(CPNowPlayingTemplate.shared, animated: true, completion: nil)
    }

    private static func label(_ range: AyahRange) -> String {
        let name = SurahCatalog.surah(range.surah)?.transliteration ?? "Surah \(range.surah)"
        return range.isSingleAyah ? "\(name) \(range.start)" : "\(name) \(range.start)–\(range.end)"
    }
}
