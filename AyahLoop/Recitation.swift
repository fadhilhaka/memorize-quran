import AVFoundation

struct Recitation {
    let asset: AVMutableComposition
    let duration: Double
    enum Failure: Error { case unavailable, notDownloaded }

    static func make(_ selection: Selection, from library: RecordingLibrary = .shared) async throws -> Recitation {
        guard selection.valid else { throw Failure.unavailable }
        // A surah plays only when every one of its ayahs is here, so a gap can never pass unnoticed.
        guard library.isComplete(selection.surah) else { throw Failure.notDownloaded }
        guard let url = library.file(selection.recording) else { throw Failure.unavailable }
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
