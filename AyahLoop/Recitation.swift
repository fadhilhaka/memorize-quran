import AVFoundation

struct Recitation {
    let asset: AVMutableComposition
    let timeline: Timeline
    enum Failure: Error { case unavailable, notDownloaded }

    static func make(_ selection: Selection, pace: Double = TurnTime.longer.pace, from library: RecordingLibrary = .shared) async throws -> Recitation {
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
        // The silences, your turn among them, live on the media timeline, so they pause and resume with the recording.
        let timeline = Timeline(mode: selection.mode, clip: d.seconds, pace: pace)
        for start in timeline.voices { try track.insertTimeRange(range, of: source, at: CMTime(seconds: start, preferredTimescale: d.timescale)) }
        return Recitation(asset: result, timeline: timeline)
    }
}
