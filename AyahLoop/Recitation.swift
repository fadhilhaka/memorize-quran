import AVFoundation

enum Surah: Int, CaseIterable, Codable, Identifiable {
    case fatihah = 1, ikhlas = 112, falaq = 113, nas = 114
    var id: Int { rawValue }
    var info: (name: String, arabic: String, first: Int, count: Int) {
        switch self {
        case .fatihah: return ("Al-Fatihah", "الفاتحة", 1, 7)
        case .ikhlas: return ("Al-Ikhlas", "الإخلاص", 6222, 4)
        case .falaq: return ("Al-Falaq", "الفلق", 6226, 5)
        case .nas: return ("An-Nas", "الناس", 6231, 6)
        }
    }
}

enum Mode: String, CaseIterable, Codable {
    case practice = "Practice", listen = "Listen"
    var detail: String { self == .practice ? "Hear each ayah twice with a pause" : "Play each ayah once" }
}

struct Selection: Codable, Equatable {
    static let reciter = "Mishary Rashid Alafasy"
    var surah: Surah = .ikhlas
    var ayah = 1
    var mode: Mode = .practice
    var valid: Bool { (1...surah.info.count).contains(ayah) }
    var title: String { "\(surah.info.name) \u{00B7} Ayah \(ayah)" }

    func moved(by step: Int) -> Selection? {
        var target = self
        target.ayah += step
        return target.valid ? target : nil
    }

    static func restore(_ data: Data?) -> Selection {
        guard let data, let result = try? JSONDecoder().decode(Selection.self, from: data), result.valid else { return Selection() }
        return result
    }
}

struct Recitation {
    let asset: AVMutableComposition
    let duration: Double
    enum Failure: Error { case unavailable }

    static func make(_ selection: Selection) async throws -> Recitation {
        let id = selection.surah.info.first + selection.ayah - 1
        guard selection.valid, let url = Bundle.main.url(forResource: String(id), withExtension: "mp3") else { throw Failure.unavailable }
        let file = AVURLAsset(url: url, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
        let result = AVMutableComposition()
        guard let source = try await file.loadTracks(withMediaType: .audio).first,
              let track = result.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) else { throw Failure.unavailable }
        let range = try await source.load(.timeRange)
        let d = range.duration
        guard d.isNumeric, d.seconds > 0 else { throw Failure.unavailable }
        try track.insertTimeRange(range, of: source, at: .zero)
        if selection.mode == .practice {
            // The recall interval lives on the media timeline so it pauses and resumes with the recording.
            track.insertEmptyTimeRange(CMTimeRange(start: d, duration: d))
            try track.insertTimeRange(range, of: source, at: d + d)
        }
        return Recitation(asset: result, duration: d.seconds * (selection.mode == .practice ? 3 : 1))
    }
}
