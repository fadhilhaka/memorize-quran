import Foundation
import QuranCore

/// Words for the spoken prompts. Short on purpose: they play between recitations.
enum CueText {
    enum Language {
        case english, indonesian

        var voiceCode: String {
            switch self {
            case .english: return "en-US"
            case .indonesian: return "id-ID"
            }
        }
    }

    static func text(for cue: SessionCue, language: Language) -> String {
        switch (cue, language) {
        case let (.ayah(n, times), .english):
            return times > 1 ? "Ayah \(n), \(times) times." : "Ayah \(n)."
        case let (.ayah(n, times), .indonesian):
            return times > 1 ? "Ayat \(n), \(times) kali." : "Ayat \(n)."
        case let (.link(range, _), .english):
            return "Now join ayahs \(range.start) to \(range.end)."
        case let (.link(range, _), .indonesian):
            return "Sekarang sambung ayat \(range.start) sampai \(range.end)."
        case let (.wholeRange(_, times), .english):
            return times > 1 ? "The whole passage, \(times) times." : "The whole passage."
        case let (.wholeRange(_, times), .indonesian):
            return times > 1 ? "Seluruh bagian, \(times) kali." : "Seluruh bagian."
        case (.sessionComplete, .english):
            return "Session complete. Rate it on your phone once you've stopped."
        case (.sessionComplete, .indonesian):
            return "Sesi selesai. Beri nilai di ponsel setelah berhenti."
        }
    }
}
