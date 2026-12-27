import Foundation
import QuranCore

/// User choices, kept in UserDefaults.
@MainActor
final class AppSettings: ObservableObject {
    private let defaults: UserDefaults

    /// Your proxy in front of the Quran Foundation Content API (see backend/README).
    @Published var apiBaseURL: String { didSet { defaults.set(apiBaseURL, forKey: Keys.apiBaseURL) } }
    @Published var reciterID: Int { didSet { defaults.set(reciterID, forKey: Keys.reciterID) } }
    @Published var reciterName: String { didSet { defaults.set(reciterName, forKey: Keys.reciterName) } }
    /// 0 means no translation.
    @Published var translationID: Int { didSet { defaults.set(translationID, forKey: Keys.translationID) } }
    @Published var memorization: MemorizationSettings { didSet { save(memorization, Keys.memorization) } }
    @Published var showTranslation: Bool { didSet { defaults.set(showTranslation, forKey: Keys.showTranslation) } }
    @Published var onboardingDone: Bool { didSet { defaults.set(onboardingDone, forKey: Keys.onboardingDone) } }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        apiBaseURL = defaults.string(forKey: Keys.apiBaseURL) ?? ""
        let savedReciter = defaults.integer(forKey: Keys.reciterID)
        reciterID = savedReciter == 0 ? AppSettings.defaultReciterID : savedReciter
        reciterName = defaults.string(forKey: Keys.reciterName) ?? "Mishari Rashid al-Afasy"
        translationID = defaults.object(forKey: Keys.translationID) as? Int ?? AppSettings.indonesianTranslationID
        showTranslation = defaults.object(forKey: Keys.showTranslation) as? Bool ?? true
        onboardingDone = defaults.bool(forKey: Keys.onboardingDone)
        if let data = defaults.data(forKey: Keys.memorization),
           let saved = try? JSONDecoder().decode(MemorizationSettings.self, from: data) {
            memorization = saved
        } else {
            memorization = MemorizationSettings()
        }
    }

    var apiClient: QuranAPIClient? {
        let trimmed = apiBaseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed), url.scheme == "https" else { return nil }
        return QuranAPIClient(baseURL: url)
    }

    // IDs from Quran Foundation's resource lists. Check them against
    // /resources/chapter_reciters and /resources/translations before release.
    static let defaultReciterID = 7
    static let indonesianTranslationID = 33
    static let englishSaheehTranslationID = 20

    static let translationChoices: [(id: Int, name: String)] = [
        (indonesianTranslationID, "Bahasa Indonesia (Kemenag)"),
        (englishSaheehTranslationID, "English (Saheeh International)"),
        (0, "None"),
    ]

    private func save<T: Encodable>(_ value: T, _ key: String) {
        if let data = try? JSONEncoder().encode(value) { defaults.set(data, forKey: key) }
    }

    private enum Keys {
        static let apiBaseURL = "apiBaseURL"
        static let reciterID = "reciterID"
        static let reciterName = "reciterName"
        static let translationID = "translationID"
        static let memorization = "memorization"
        static let showTranslation = "showTranslation"
        static let onboardingDone = "onboardingDone"
    }
}
